# Pötty: a voice assistant for Vellum Shell

Pötty is a small white cat that drops down from the top bar of
[Vellum Shell](https://github.com/cucu0628/vellum_shell) when you press a
hotkey. You talk, it turns your speech into text with
[Qwen3-ASR](https://huggingface.co/Qwen/Qwen3-ASR-1.7B) running locally on your
GPU, and hands the request to an AI coding agent that operates your desktop:
Claude Code, Codex, OpenCode or Antigravity. The answer appears in the panel in
a sentence or two.

![Pötty answering two spoken questions](docs/demo.gif)

*Two spoken requests: "Which theme am I using right now?" and "How much memory
is free?". Speech recognition runs on the GPU and Claude Code answers.*

## What it does

- **Hotkey only.** There is no bar icon and no chat window. Press the hotkey
  to talk, and press it again (or pause) to send. Esc cancels.
- **Speech recognition stays local.** Qwen3-ASR 1.7B or 0.6B runs on the GPU
  through PyTorch (ROCm by default). The model stays in memory for a set time
  after the last use, then unloads.
- **Acts first, searches second.** The persona tells the agent to treat every
  request as something to do on this machine: open apps and sites, control
  music and volume, change the theme or wallpaper, toggle shell panels, set
  timers. It searches the web only when the answer is not on the machine.
- **Knows the shell.** A bundled `vellum-shell` skill describes Vellum's IPC,
  the `vellum` daemon, `settings.json`, the bar, plugins, Hyprland's Lua
  dispatchers and the [Hibiki](https://github.com/cucu0628/Hibiki) music player.
- **Animated mascot.** A little sumi-e style cat: it smiles with ^^ eyes at
  rest, peeks around, twitches an ear and swishes its tail now and then. It
  perks its ears and swells with your voice while listening, reads while
  transcribing, looks around while thinking, chatters while answering and
  lays its ears back on errors.
- **Steps aside for games.** While Vellum's game mode is on, the speech model
  is unloaded from the GPU and the hotkey does nothing. It needs a shell whose
  plugin API has `gameModeActive`; on older shells this is skipped.
- **Short conversations.** Follow-up requests within a few minutes continue
  the same agent session.

## Requirements

- Vellum Shell with plugin support (plugin API 1) on Hyprland.
- PipeWire (`pw-record`) and a microphone.
- A GPU that PyTorch can use: AMD with ROCm by default, or NVIDIA (see below).
  The 1.7B model needs about 4 GiB of VRAM and the 0.6B model about 2 GiB.
- At least one agent CLI, installed and logged in:

  | Agent | Command it looks for |
  | --- | --- |
  | Claude Code | `claude` |
  | Codex | `codex` |
  | OpenCode | `opencode` (also `~/.opencode/bin/opencode`) |
  | Antigravity | `agy` (also `~/.local/bin/agy`) |

## Install

1. Clone the plugin into the shell's plugin folder:

   ```bash
   git clone https://github.com/cucu0628/vellum-voice-assistant \
       ~/.config/quickshell/vellum_shell/plugins/voice-assistant
   ```

2. Turn on **Pötty** in *Settings > Plugins*.
3. Install the speech worker, either with the **Install** button on the
   plugin's settings page or from a terminal:

   ```bash
   ~/.config/quickshell/vellum_shell/plugins/voice-assistant/setup-asr
   ```

   This puts uv, Python 3.12, PyTorch and `qwen-asr` into
   `~/.local/share/vellum-assistant/venv` and downloads the model. Nothing is
   installed system-wide. For an NVIDIA card, choose a CUDA wheel index first:

   ```bash
   ASR_TORCH_INDEX=https://download.pytorch.org/whl/cu128 ./setup-asr
   ```

4. Bind a hotkey. With Hyprland's Lua config:

   ```lua
   hl.bind("SUPER + C", hl.dsp.exec_cmd(
       [[quickshell ipc --path "$HOME/.config/quickshell/vellum_shell/shell.qml" call voiceAssistant toggle]]
   ), { description = "Pötty voice assistant" })
   ```

## Settings

All settings are on the plugin's page in *Settings > Plugins*.

| Setting | Default | Meaning |
| --- | --- | --- |
| Speech model | Qwen3-ASR 1.7B | 1.7B is more accurate; 0.6B is lighter |
| Language | Hungarian | The spoken language, or Detect |
| Stop on pause / Pause length | on / 1.2 s | Send automatically after you stop talking |
| Keep model loaded | 10 min | Unload the model from VRAM after this much idle time (0 = never) |
| Load at startup | off | Load the model when the shell starts |
| AI agent / Model | Claude Code / default | Which CLI answers, and its model |
| Permissions | Desktop | What the agent may run (see below) |
| Conversation memory | 10 min | Continue the same session within this time |
| Close after answer | on | Hide the panel a few seconds after the answer |

To record from a microphone other than the default, set `"source"` to a
PipeWire node name in the plugin's section of `settings.json`.

### Permissions

| Level | What the agent may do |
| --- | --- |
| Chat | Answer only. It runs no commands and edits no files. |
| Desktop | Run an allowlist of desktop commands: `hyprctl`, `quickshell ipc`, `vellum`, `wpctl`, `notify-send`, `xdg-open`, `systemd-run --user`, Hibiki over `busctl`, and read-only helpers such as `ls`, `cat` and `free`. It may also edit the shell's `settings.json`. `sudo` and `rm` are always refused. |
| Full | Everything the agent CLI allows on its own. |

If the agent stops because a command is not allowed, the panel says which
command it was.

## IPC

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call voiceAssistant <function>
```

| Function | Effect |
| --- | --- |
| `toggle` | Start listening, send, or show and hide a running answer |
| `start` / `stop` / `cancel` | Control listening directly |
| `open` / `close` | Show or hide the panel |
| `ask "<text>"` | Send a typed request without speaking |
| `reset` | Forget the conversation |
| `status`, `lastAnswer` | Read the state and the last answer |
| `setAgent <id>`, `agent` | Switch or read the agent (`claude`, `codex`, `opencode`, `antigravity`) |

## Privacy

Your voice never leaves the machine: recording and transcription happen
locally. The transcribed text goes to the agent you chose and that provider's
service, together with whatever its commands read on your computer.

## Files

| Path | Contents |
| --- | --- |
| `Main.qml`, `AssistantPanel.qml`, `Mascot.qml`, `Settings.qml` | The plugin's QML |
| `Agents.js` | Command lines, permissions and output parsing for each agent CLI |
| `asr/worker.py` | The speech worker: records, detects pauses and transcribes |
| `skills/vellum-shell/SKILL.md` | What the agent knows about the shell |
| `prepare-workspace` | Copies the skill and persona into the agents' working directory |
| `setup-asr` | Installs the speech worker |

Runtime data lives in `~/.local/share/vellum-assistant`.

## License

GPL-3.0-or-later, like Vellum Shell.
