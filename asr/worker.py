#!/usr/bin/env python3
"""Speech-recognition worker of the Pötty Vellum plugin.

A long-lived process that keeps Qwen3-ASR loaded on the GPU. The plugin talks
to it over newline-delimited JSON:

stdin  (one command per line, a bare word or {"cmd": ...}):
    listen   start recording from the default PipeWire source
    stop     stop recording and transcribe what was heard
    cancel   stop recording and drop the audio
    quit     exit (frees the VRAM)

stdout (one event per line, always {"event": ...}):
    loading / downloading / ready {device, model}
    listening, level {value 0..1}, transcribing
    transcript {text, language}, empty {reason}, error {message}

Recording runs through `pw-record`, so the shell's microphone privacy
indicator sees it. A simple energy VAD ends the utterance after a pause.
"""

import argparse
import json
import math
import os
import queue
import shutil
import subprocess
import sys
import threading
import time

RATE = 16000
CHUNK = 480  # 30 ms
_out_lock = threading.Lock()


def emit(event, **fields):
    fields["event"] = event
    line = json.dumps(fields, ensure_ascii=False)
    with _out_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()


def log(message):
    sys.stderr.write("[voice-asr] " + message + "\n")
    sys.stderr.flush()


class Model:
    """Loads Qwen3-ASR in the background so recording can start meanwhile."""

    def __init__(self, name, device, language):
        self.name = name
        self.device = device
        self.language = language
        self.model = None
        self.error = None
        self.loaded = threading.Event()
        threading.Thread(target=self._load, daemon=True).start()

    def _resolve(self):
        from huggingface_hub import snapshot_download

        try:
            return snapshot_download(self.name, local_files_only=True)
        except Exception:
            emit("downloading", model=self.name)
            return snapshot_download(self.name)

    def _load(self):
        emit("loading", model=self.name)
        try:
            import numpy as np
            import torch
            from qwen_asr import Qwen3ASRModel

            device = self.device
            if device.startswith("cuda") and not torch.cuda.is_available():
                log("GPU not available, falling back to CPU")
                device = "cpu"
            dtype = torch.bfloat16 if device.startswith("cuda") else torch.float32
            path = self._resolve()
            self.model = Qwen3ASRModel.from_pretrained(
                path,
                dtype=dtype,
                device_map=device,
                max_inference_batch_size=1,
                max_new_tokens=448,
            )
            # The first call compiles the GPU kernels; do it before the user
            # waits for a real transcript.
            self.model.transcribe(audio=(np.zeros(RATE // 2, dtype=np.float32), RATE),
                                  language=self.language)
            name = torch.cuda.get_device_name(0) if device.startswith("cuda") else "CPU"
            emit("ready", device=name, model=self.name)
        except Exception as error:  # noqa: BLE001 - reported to the UI
            self.error = "{}: {}".format(type(error).__name__, error)
            emit("error", message="Model failed to load: " + self.error, fatal=True)
        finally:
            self.loaded.set()

    def transcribe(self, samples):
        import numpy as np

        self.loaded.wait()
        if self.model is None:
            raise RuntimeError(self.error or "model not loaded")
        audio = np.frombuffer(samples, dtype=np.int16).astype(np.float32) / 32768.0
        result = self.model.transcribe(audio=(audio, RATE), language=self.language)[0]
        return (result.text or "").strip(), getattr(result, "language", "") or ""


class Recorder:
    """One utterance: pw-record raw PCM plus an energy-based end-of-speech."""

    def __init__(self, args, on_done):
        self.args = args
        self.on_done = on_done
        self.stop_reason = None
        self.audio = bytearray()
        self.proc = None
        self.thread = threading.Thread(target=self._run, daemon=True)

    def start(self):
        command = ["pw-record", "--rate", str(RATE), "--channels", "1", "--format", "s16",
                   "--raw", "-P", '{"node.name":"vellum-voice-assistant","media.name":"Pötty"}']
        if self.args.source:
            command += ["--target", self.args.source]
        command.append("-")
        self.proc = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.thread.start()

    def request_stop(self, reason):
        if self.stop_reason is None:
            self.stop_reason = reason

    def _run(self):
        import numpy as np

        emit("listening")
        floor = None
        speech_ms = 0
        silence_ms = 0
        heard = False
        elapsed_ms = 0
        smoothed = 0.0
        step = 0
        stream = self.proc.stdout
        while self.stop_reason is None:
            data = stream.read(CHUNK * 2)
            if not data:
                self.request_stop("source-closed")
                break
            self.audio.extend(data)
            chunk = np.frombuffer(data[:len(data) // 2 * 2], dtype=np.int16).astype(np.float32)
            rms = float(np.sqrt(np.mean(chunk * chunk))) / 32768.0 if chunk.size else 0.0
            elapsed_ms += 30
            # Noise floor: follows quiet stretches quickly, loud ones slowly.
            if floor is None:
                floor = rms
            elif rms < floor:
                floor = floor * 0.7 + rms * 0.3
            else:
                floor = floor * 0.995 + rms * 0.005
            threshold = max(floor * 2.8, 0.008)
            loud = rms > threshold
            if loud:
                speech_ms += 30
                silence_ms = 0
                if speech_ms >= 150:
                    heard = True
            else:
                speech_ms = max(0, speech_ms - 30)
                silence_ms += 30
            db = 20 * math.log10(max(rms, 1e-5))
            level = min(1.0, max(0.0, (db + 55) / 40))
            smoothed = max(level, smoothed * 0.75)
            step += 1
            if step % 2 == 0:
                emit("level", value=round(smoothed, 3))
            if self.args.autostop:
                if heard and silence_ms >= self.args.silence_ms:
                    self.request_stop("pause")
                elif not heard and elapsed_ms >= self.args.no_speech_ms:
                    self.request_stop("no-speech")
            if elapsed_ms >= self.args.max_seconds * 1000:
                self.request_stop("max-length")
        self._close()
        self.on_done(self, heard)

    def _close(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.proc.kill()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default="Qwen/Qwen3-ASR-1.7B")
    parser.add_argument("--device", default="cuda:0")
    parser.add_argument("--language", default="Hungarian", help="'auto' detects the language")
    parser.add_argument("--source", default="", help="PipeWire source node (default: system default)")
    parser.add_argument("--silence-ms", type=int, default=1200)
    parser.add_argument("--no-speech-ms", type=int, default=7000)
    parser.add_argument("--max-seconds", type=int, default=90)
    parser.add_argument("--no-autostop", dest="autostop", action="store_false")
    args = parser.parse_args()

    if shutil.which("pw-record") is None:
        emit("error", message="pw-record is missing (pipewire-utils).", fatal=True)
        return 1

    language = None if args.language in ("", "auto") else args.language
    model = Model(args.model, args.device, language)
    jobs = queue.Queue()
    state = {"recorder": None}

    def finished(recorder, heard):
        if state["recorder"] is recorder:
            state["recorder"] = None
        if recorder.stop_reason == "cancel":
            emit("empty", reason="cancelled")
        elif not heard and recorder.stop_reason in ("no-speech", "pause", "stop", "source-closed"):
            # A manual stop still transcribes: VAD can miss very quiet speech.
            if recorder.stop_reason == "stop" and len(recorder.audio) > RATE:
                jobs.put(bytes(recorder.audio))
            else:
                emit("empty", reason="no-speech")
        else:
            jobs.put(bytes(recorder.audio))

    def transcriber():
        while True:
            samples = jobs.get()
            if samples is None:
                return
            emit("transcribing", ready=model.loaded.is_set())
            try:
                started = time.monotonic()
                text, language_name = model.transcribe(samples)
                took = round(time.monotonic() - started, 2)
                if text:
                    emit("transcript", text=text, language=language_name, seconds=took)
                else:
                    emit("empty", reason="no-text")
            except Exception as error:  # noqa: BLE001
                emit("error", message="Transcription failed: {}".format(error))

    threading.Thread(target=transcriber, daemon=True).start()

    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        try:
            command = json.loads(raw).get("cmd", "") if raw.startswith("{") else raw
        except ValueError:
            command = raw
        recorder = state["recorder"]
        if command == "listen":
            if recorder is None:
                recorder = Recorder(args, finished)
                state["recorder"] = recorder
                recorder.start()
        elif command in ("stop", "cancel"):
            if recorder is not None:
                recorder.request_stop(command)
        elif command == "quit":
            break
        else:
            emit("error", message="Unknown command: " + command)

    if state["recorder"] is not None:
        state["recorder"].request_stop("cancel")
    jobs.put(None)
    return 0


if __name__ == "__main__":
    sys.exit(main())
