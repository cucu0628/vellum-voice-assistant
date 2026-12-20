pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "Agents.js" as Agents

// Shared state of Pötty: the speech-recognition worker (Qwen3-ASR on the GPU),
// the AI agent bridge (Claude Code, Codex, OpenCode or Antigravity, see
// Agents.js) and the drop-down panel. There is no bar item: the
// panel opens on the focused monitor from the hotkey (IPC `voiceAssistant`).
//
// Flow: listen() -> worker records until a pause -> transcript -> the agent's
// CLI (JSON events) -> answer in the panel. Follow-ups within the conversation
// window resume the same agent session.
Scope {
    id: root

    property var api: null

    // ---- settings ---------------------------------------------------------

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string dataDir: (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/vellum-assistant"
    readonly property string python: dataDir + "/venv/bin/python"
    readonly property string asrModel: setting("asrModel", "Qwen/Qwen3-ASR-1.7B")
    readonly property string language: setting("language", "Hungarian")
    readonly property string device: setting("device", "cuda:0")
    // PipeWire source node name; empty = the system default microphone.
    readonly property string source: setting("source", "")
    readonly property bool autoStop: setting("autoStop", true)
    readonly property int silenceMs: setting("silenceMs", 1200)
    readonly property bool preload: setting("preload", false)
    readonly property int unloadMinutes: setting("unloadMinutes", 10)
    readonly property string access: setting("access", "desktop")
    readonly property int conversationMinutes: setting("conversationMinutes", 10)
    readonly property bool autoClose: setting("autoClose", true)
    // Game mode: the speech model leaves the GPU and the hotkey does nothing
    // until it ends. `=== true` keeps older shells without the member working.
    readonly property bool gameMode: api ? api.gameModeActive === true : false

    function setting(key, fallback) {
        return api ? api.setting(key, fallback) : fallback;
    }

    // ---- public state -----------------------------------------------------

    // idle | listening | transcribing | thinking | answering | done | error
    property string phase: "idle"
    // stopped | loading | downloading | ready | failed | missing
    property string workerState: "stopped"
    property string deviceName: ""
    property real level: 0
    property string transcript: ""
    property string answer: ""
    property string activity: ""
    property string errorText: ""
    property bool setupRunning: false
    property string sessionId: ""
    property double lastExchange: 0

    property bool panelOpen: false
    // The ShellScreen the panel drops down on (the focused one when opened).
    property var panelScreen: null
    property bool panelHovered: false

    readonly property bool busy: phase === "listening" || phase === "transcribing"
        || phase === "thinking" || phase === "answering"
    readonly property string mood: {
        switch (phase) {
        case "listening": return "listening";
        case "transcribing": return "transcribing";
        case "thinking": return "thinking";
        case "answering": return "speaking";
        case "done": return happy ? "happy" : "idle";
        case "error": return "error";
        }
        return workerState === "ready" || workerState === "loading" ? "idle" : "sleep";
    }
    property bool happy: false

    readonly property string statusText: {
        switch (phase) {
        case "listening":
            return workerState === "loading" || workerState === "downloading"
                ? "Listening… (model still loading)" : "Listening…";
        case "transcribing": return workerState === "ready" ? "Transcribing…" : "Waiting for the model…";
        case "thinking": return activity !== "" ? activity : agentLabel + " is thinking…";
        case "answering": return "Answering…";
        case "error": return "Something went wrong";
        case "done": return "Answered";
        }
        if (workerState === "missing") return "Speech model not installed";
        if (workerState === "loading") return "Waking up…";
        if (workerState === "downloading") return "Downloading the speech model…";
        if (workerState === "ready") return "Ready";
        return "Asleep, wakes when you talk";
    }

    // ---- actions ----------------------------------------------------------

    function openPanel() {
        if (gameMode)
            return;
        if (!panelOpen) {
            var screen = api ? api.focusedScreen() : null;
            panelScreen = screen ? screen : (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null);
        }
        panelOpen = true;
        closeTimer.stop();
    }

    function closePanel() {
        panelOpen = false;
    }

    // Escape: drop whatever is in progress and hide.
    function dismiss() {
        cancel();
        closePanel();
    }

    function listen() {
        if (phase === "listening" || gameMode)
            return;
        if (phase === "thinking" || phase === "answering")
            cancelAgent();
        openPanel();
        if (workerState === "missing") {
            fail("The speech model is not installed yet. Run the setup from Settings > Plugins > Pötty.");
            return;
        }
        transcript = "";
        answer = "";
        activity = "";
        errorText = "";
        level = 0;
        dropTranscript = false;
        phase = "listening";
        sendWorker("listen");
    }

    function stopListening() {
        if (phase === "listening")
            sendWorker("stop");
    }

    function cancel() {
        if (phase === "transcribing") {
            dropTranscript = true;
            phase = "idle";
        } else if (phase === "listening") {
            sendWorker("cancel");
            phase = "idle";
        } else if (phase === "thinking" || phase === "answering") {
            cancelAgent();
            phase = "idle";
        }
    }

    // The hotkey: open and listen; again to stop early. While the agent works it
    // hides or shows the panel instead of interrupting.
    function toggle() {
        if (phase === "listening")
            stopListening();
        else if (busy)
            panelOpen ? closePanel() : openPanel();
        else
            listen();
    }

    function newConversation() {
        sessionId = "";
        transcript = "";
        answer = "";
        errorText = "";
        if (!busy)
            phase = "idle";
    }

    // Sends typed or recognised text to the selected agent.
    function ask(text) {
        text = String(text || "").replace(/^[\s\-]+/, "").trim();
        if (text === "" || gameMode)
            return;
        transcript = text;
        answer = "";
        activity = "";
        errorText = "";
        if (Date.now() - lastExchange > conversationMinutes * 60000)
            sessionId = "";
        startAgent(text);
    }

    function fail(message) {
        errorText = message;
        phase = "error";
        openPanel();
        if (api)
            api.warn(message);
    }

    function runSetup() {
        if (setupRunning)
            return;
        setupRunning = true;
        setupProc.running = true;
    }

    // ---- ASR worker -------------------------------------------------------

    property var pending: []

    function sendWorker(command) {
        unloadTimer.restart();
        if (workerState === "missing" || gameMode)
            return;
        if (!worker.running) {
            pending = pending.concat([command]);
            workerState = "loading";
            worker.running = true;
            return;
        }
        worker.write(command + "\n");
    }

    function workerCommand() {
        var cmd = ["/usr/bin/env", "MIOPEN_FIND_MODE=FAST", "TOKENIZERS_PARALLELISM=false",
                   python, "-I", "-u", root.api ? root.api.path("asr/worker.py") : "worker.py",
                   "--model", asrModel,
                   "--language", language,
                   "--device", device,
                   "--silence-ms", String(silenceMs)];
        if (source !== "")
            cmd.push("--source", source);
        if (!autoStop)
            cmd.push("--no-autostop");
        return cmd;
    }

    function handleWorkerLine(line) {
        var msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        switch (msg.event) {
        case "loading":
            workerState = "loading";
            break;
        case "downloading":
            workerState = "downloading";
            break;
        case "ready":
            workerState = "ready";
            deviceName = msg.device || "";
            if (api)
                api.log("speech model ready on " + deviceName);
            break;
        case "listening":
            if (phase !== "listening")
                phase = "listening";
            break;
        case "level":
            level = Number(msg.value) || 0;
            break;
        case "transcribing":
            level = 0;
            phase = "transcribing";
            break;
        case "transcript":
            unloadTimer.restart();
            if (dropTranscript) {
                dropTranscript = false;
                break;
            }
            ask(msg.text);
            break;
        case "empty":
            level = 0;
            if (phase === "listening" || phase === "transcribing") {
                if (msg.reason === "cancelled") {
                    phase = "idle";
                } else {
                    errorText = "I didn't catch that.";
                    phase = "error";
                }
            }
            break;
        case "error":
            if (msg.fatal)
                workerState = "failed";
            fail(msg.message || "Speech recognition failed.");
            break;
        }
    }

    property string workerLog: ""
    property bool dropTranscript: false

    property Process worker: Process {
        command: root.workerCommand()
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => root.handleWorkerLine(data)
        }
        stderr: SplitParser {
            onRead: data => {
                var lines = (root.workerLog + "\n" + data).split("\n");
                root.workerLog = lines.slice(-6).join("\n");
            }
        }
        onStarted: {
            var queued = root.pending;
            root.pending = [];
            for (var i = 0; i < queued.length; i++)
                write(queued[i] + "\n");
        }
        onExited: (code, status) => {
            var wasFailed = root.workerState === "failed";
            root.workerState = "stopped";
            root.pending = [];
            if (root.phase === "listening" || root.phase === "transcribing") {
                root.fail("The speech worker stopped (exit " + code + ").\n" + root.workerLog.trim());
            } else if (code !== 0 && !wasFailed && root.api) {
                root.api.warn("speech worker exited with " + code + ": " + root.workerLog.trim());
            }
        }
    }

    // Frees the VRAM after a quiet stretch.
    property Timer unloadTimer: Timer {
        interval: Math.max(1, root.unloadMinutes) * 60000
        onTriggered: {
            if (root.busy) {
                restart();
                return;
            }
            if (root.worker.running && root.unloadMinutes > 0)
                root.worker.write("quit\n");
        }
    }

    // Does the private Python environment exist?
    property Process probe: Process {
        command: [root.api ? root.api.path("setup-asr") : "true", "--check"]
        stdout: StdioCollector {
            onStreamFinished: {
                var ready = false;
                try {
                    ready = JSON.parse(text).ready === true;
                } catch (e) {}
                if (!ready) {
                    root.workerState = "missing";
                } else {
                    if (root.workerState === "missing")
                        root.workerState = "stopped";
                    if (root.preload && !root.gameMode && !root.worker.running) {
                        root.workerState = "loading";
                        root.worker.running = true;
                        root.unloadTimer.restart();
                    }
                }
            }
        }
    }

    property Process setupProc: Process {
        command: [root.api ? root.api.path("setup-asr") : "true"]
        stdout: SplitParser {
            onRead: data => root.setupLine = data
        }
        stderr: SplitParser {
            onRead: data => root.setupLine = data
        }
        onExited: code => {
            root.setupRunning = false;
            if (code !== 0)
                root.fail("Setup failed: " + root.setupLine);
            root.probe.running = true;
        }
    }
    property string setupLine: ""

    // ---- agent bridge -----------------------------------------------------

    readonly property string systemPrompt: [
        "You are Pötty, a tiny white cat-shaped voice assistant that drops down from the top bar of the user's desktop on a hotkey:",
        "Vellum Shell (Quickshell) on Hyprland with a Lua config.",
        "The user talks to you; their words reach you through speech recognition, so expect misheard words and infer the intent.",
        "Reply in the language the user speaks. The reply appears in a small bubble:",
        "one to three short sentences, plain text, no Markdown, no lists, no code blocks unless explicitly asked.",
        "Your first job is operating this computer; searching the web comes second.",
        "Read every request as an instruction to act on the machine (shell, Hyprland, apps, Hibiki, files) and do it with your local tools, then confirm in a few words; never explain how instead.",
        "Before any web search, check whether the local tools or the vellum-shell skill already cover it, and use those.",
        "Search the web only when the answer is not on this machine (news, facts, weather elsewhere) or the user asks you to look something up,",
        "and never just to prepare a local action: to open a site, open it directly (e.g. https://www.youtube.com/results?search_query=...) instead of searching first.",
        "Start GUI apps detached through the compositor, never directly from the shell (they would die with you):",
        "hyprctl dispatch 'hl.dsp.exec_cmd(\"firefox\")'.",
        "Music has no fixed player: follow the request. A named player or site wins; a particular song, artist, music video or stream opens in the browser (a YouTube search URL), because Hibiki cannot start a given track;",
        "the Hibiki player is for the user's own library and downloads, or plain \"play some music\" when nothing else was playing. Pause, next and \"what's playing\" go to whatever is playing now (the skill has the details).",
        "Volume: wpctl with @DEFAULT_AUDIO_SINK@. Notifications: notify-send.",
        "Timers and reminders: systemd-run --user --on-active=5m notify-send 'Pötty' 'text'.",
        "For anything about the desktop itself (shell panels, theme, wallpaper, bar, notifications, settings, network, plugins, Hyprland windows and workspaces)",
        "load the vellum-shell skill first and follow it.",
        "If a tool is not permitted, say briefly what you would need instead of retrying."
    ].join(" ")

    // The agents run here: persona files and the vellum-shell skill live in
    // it, outside the shell repository (see prepare-workspace).
    readonly property string workspaceDir: dataDir + "/workspace"
    readonly property string settingsPath: (api ? api.shellDir : home + "/.config/quickshell/vellum_shell") + "/settings.json"

    readonly property string agent: setting("agent", "claude")
    readonly property string agentLabel: Agents.label(agent)
    readonly property string agentModel: modelFor(agent)
    // agent id -> absolute path of its CLI ("" when not installed).
    property var bins: ({})
    // agent id -> [model ids] read from the CLI.
    property var models: ({})
    // The agent that owns sessionId: switching agents starts a new conversation.
    property string sessionAgent: ""

    function modelFor(id) {
        // Claude's key predates the other agents.
        var key = id === "claude" ? "claudeModel" : id + "Model";
        return setting(key, Agents.defaultModels[id] || "default");
    }

    function setModelFor(id, value) {
        if (api)
            api.setSetting(id === "claude" ? "claudeModel" : id + "Model", value);
    }

    function modelsFor(id) {
        var listed = models[id];
        return listed && listed.length > 0 ? listed : (Agents.fallbackModels[id] || []);
    }

    function refreshModels(id) {
        var bin = bins[id] || "";
        var cmd = Agents.modelListCommand(id, bin);
        if (!cmd || bin === "" || modelProbe.running)
            return;
        modelProbe.agentId = id;
        modelProbe.command = cmd;
        modelProbe.running = true;
    }

    property Process modelProbe: Process {
        property string agentId: ""

        stdout: StdioCollector {
            onStreamFinished: {
                var found = Agents.parseModels(root.modelProbe.agentId, text);
                if (found.length > 0) {
                    var next = Object.assign({}, root.models);
                    next[root.modelProbe.agentId] = found;
                    root.models = next;
                }
            }
        }
    }

    // Finds every agent CLI; prints "id<TAB>path" for the installed ones.
    property Process findAgents: Process {
        command: {
            var script = "";
            for (var id in Agents.binaries) {
                var c = Agents.binaries[id];
                script += "for c in \"" + c[0] + "\" \"$(command -v " + c[1] + ")\"; do "
                    + "[ -x \"$c\" ] && { printf '%s\\t%s\\n' " + id + " \"$c\"; break; }; done; ";
            }
            return ["/bin/sh", "-c", script];
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var found = {};
                var lines = text.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    var parts = lines[i].split("\t");
                    if (parts.length === 2)
                        found[parts[0]] = parts[1];
                }
                root.bins = found;
            }
        }
    }

    property Process prepare: Process {
        command: [root.api ? root.api.path("prepare-workspace") : "true",
                  root.workspaceDir, root.api ? root.api.path("skills") : "", root.systemPrompt]
        onExited: code => {
            if (code !== 0 && root.api)
                root.api.warn("could not prepare the agent workspace (exit " + code + ")");
        }
    }

    property string agentStderr: ""
    // The last plain-text line the CLI printed (permission refusals land here).
    property string agentNotice: ""
    property bool emptyPending: false
    property bool agentFinished: false
    property bool agentCancelled: false
    property string runningAgent: ""

    function startAgent(text) {
        var id = agent;
        var bin = bins[id] || "";
        if (bin === "") {
            fail(Agents.label(id) + " is not installed (or not found in ~/.local/bin).");
            return;
        }
        if (sessionAgent !== id)
            sessionId = "";
        agentStderr = "";
        agentNotice = "";
        emptyPending = false;
        agentFinished = false;
        runningAgent = id;
        Agents.beginRun();
        // stdin from /dev/null: Codex otherwise waits for the open pipe to close.
        var cmd = ["/bin/sh", "-c", "exec \"$@\" < /dev/null", "sh"].concat(Agents.command(id, {
            "bin": bin,
            "text": text,
            "model": modelFor(id),
            "session": sessionId,
            "access": access,
            "home": home,
            "systemPrompt": systemPrompt,
            "settingsPath": settingsPath
        }));
        phase = "thinking";
        if (agentProc.running) {
            // A new request replaces the one in flight; it starts once that exits.
            cancelAgent();
            pendingCommand = cmd;
            return;
        }
        agentProc.command = cmd;
        agentProc.running = true;
    }

    property var pendingCommand: null

    function cancelAgent() {
        pendingCommand = null;
        if (agentProc.running) {
            agentCancelled = true;
            agentProc.signal(15);
        }
    }

    function finishAnswer(text) {
        if (agentFinished)
            return;
        agentFinished = true;
        answer = String(text !== undefined && text !== "" ? text : answer).trim();
        if (answer === "") {
            // The CLI may print why only after its result: decide on exit.
            if (agentProc.running)
                emptyPending = true;
            else
                fail(emptyReason());
            return;
        }
        lastExchange = Date.now();
        happy = true;
        // Hidden while the agent worked: bring the answer back.
        openPanel();
        happyTimer.restart();
        phase = "done";
        if (autoClose)
            closeTimer.restart();
    }

    // Why a run ended without text. Antigravity, for one, stops the whole turn
    // when a command is not allowed in headless mode.
    function emptyReason() {
        var name = Agents.label(runningAgent);
        var refused = /permission|denied|not allowed/i.test(agentNotice + " " + agentStderr);
        if (refused && activity !== "")
            return name + " stopped: it is not allowed to run " + activity.replace(/^[^:]*:\s*/, "")
                + ". Ask differently, or allow more under Permissions.";
        if (refused)
            return name + " stopped at a step it has no permission for. Ask differently, or allow more under Permissions.";
        var detail = (agentNotice || agentStderr).trim().split("\n").pop();
        return name + " finished without an answer" + (detail !== "" ? ": " + detail : ".");
    }

    function handleAgentLine(line) {
        if (agentCancelled)
            return;
        var events = Agents.parse(runningAgent, line);
        if (agentFinished) {
            // Only late notices matter once the result is in.
            for (var n = 0; n < events.length; n++) {
                if (events[n].kind === "notice")
                    agentNotice = events[n].text;
            }
            return;
        }
        for (var i = 0; i < events.length; i++) {
            var ev = events[i];
            switch (ev.kind) {
            case "session":
                sessionId = ev.id;
                sessionAgent = runningAgent;
                break;
            case "reset":
                answer = "";
                break;
            case "delta":
                answer += ev.text;
                if (phase === "thinking")
                    phase = "answering";
                break;
            case "text":
                answer = ev.text;
                if (phase === "thinking")
                    phase = "answering";
                break;
            case "tool":
                activity = ev.label;
                phase = "thinking";
                break;
            case "done":
                finishAnswer(ev.text);
                break;
            case "error":
                agentFinished = true;
                fail(ev.message);
                break;
            case "notice":
                agentNotice = ev.text;
                break;
            }
        }
    }

    property Process agentProc: Process {
        workingDirectory: root.workspaceDir
        stdout: SplitParser {
            onRead: data => root.handleAgentLine(data)
        }
        stderr: SplitParser {
            onRead: data => root.agentStderr = (root.agentStderr + "\n" + data).slice(-600)
        }
        onExited: (code, status) => {
            if (root.agentCancelled) {
                root.agentCancelled = false;
                if (root.pendingCommand) {
                    command = root.pendingCommand;
                    root.pendingCommand = null;
                    running = true;
                }
                return;
            }
            if (root.emptyPending) {
                root.emptyPending = false;
                root.fail(root.emptyReason());
                return;
            }
            if (root.agentFinished)
                return;
            // OpenCode ends without a result event: a clean exit is the answer.
            if (code === 0 && root.answer.trim() !== "") {
                root.finishAnswer("");
                return;
            }
            root.agentFinished = true;
            var reason = root.agentStderr.trim();
            if (reason === "")
                reason = Agents.label(root.runningAgent) + " exited with code " + code + ".";
            root.fail(reason);
        }
    }

    property Timer happyTimer: Timer {
        interval: 2600
        onTriggered: root.happy = false
    }

    // Closes the panel a while after an answer, unless the pointer is on it.
    property Timer closeTimer: Timer {
        interval: Math.min(30000, 9000 + root.answer.length * 45)
        onTriggered: {
            if (root.panelHovered) {
                restart();
                return;
            }
            if (root.phase === "done" || root.phase === "idle")
                root.closePanel();
        }
    }

    // ---- IPC ----------------------------------------------------------------
    // Bind in Hyprland, e.g. toggle on a key, or push-to-talk with
    // `start` on press and `stop` on release. (`listen` is reserved by
    // `quickshell ipc` itself.)
    property IpcHandler ipc: IpcHandler {
        target: "voiceAssistant"

        function toggle(): void { root.toggle(); }
        function start(): void { root.listen(); }
        function stop(): void { root.stopListening(); }
        function cancel(): void { root.cancel(); }
        function open(): void { root.openPanel(); }
        function close(): void { root.closePanel(); }
        function ask(text: string): void { root.openPanel(); root.ask(text); }
        function reset(): void { root.newConversation(); }
        function status(): string { return root.phase + " " + root.workerState + (root.gameMode ? " gamemode" : ""); }
        function lastAnswer(): string { return root.answer; }
        // claude | codex | opencode | antigravity
        function setAgent(id: string): void { if (root.api) root.api.setSetting("agent", id); }
        function agent(): string { return root.agent + " " + root.agentModel; }
    }

    onAsrModelChanged: restartWorker()
    onLanguageChanged: restartWorker()
    onDeviceChanged: restartWorker()
    onSourceChanged: restartWorker()
    onSilenceMsChanged: restartWorker()
    onAutoStopChanged: restartWorker()

    onGameModeChanged: {
        if (gameMode) {
            cancel();
            closePanel();
            pending = [];
            if (worker.running)
                worker.write("quit\n");
            if (api)
                api.log("game mode: speech model unloaded, assistant paused");
        } else if (preload && workerState === "stopped" && !worker.running) {
            workerState = "loading";
            worker.running = true;
            unloadTimer.restart();
        }
    }

    function restartWorker() {
        if (worker.running && !busy)
            worker.write("quit\n");
    }

    // Keep the fullscreen PanelWindow and Mascot unloaded while the panel is
    // closed so the plugin does not hold an idle Wayland surface or GL context.
    property bool _panelKeepAlive: false

    onPanelOpenChanged: {
        if (panelOpen) {
            panelUnloadTimer.stop();
            _panelKeepAlive = true;
        } else if (_panelKeepAlive) {
            panelUnloadTimer.restart();
        }
    }

    property Timer panelUnloadTimer: Timer {
        interval: 450
        onTriggered: if (!root.panelOpen) root._panelKeepAlive = false
    }

    property Item panelHost: Item {
        width: 0
        height: 0
        visible: false

        Loader {
            active: root.panelOpen || root._panelKeepAlive
            sourceComponent: Component {
                AssistantPanel {
                    api: root.api
                    assistant: root
                    screen: root.panelScreen
                    opened: root.panelOpen
                }
            }
        }
    }

    Component.onCompleted: {
        probe.running = true;
        findAgents.running = true;
        prepare.running = true;
    }
    Component.onDestruction: {
        if (worker.running)
            worker.write("quit\n");
        cancelAgent();
    }
}
