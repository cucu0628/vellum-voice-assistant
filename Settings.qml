import QtQuick
import "../../ui" as SharedUi
import "Agents.js" as Agents

// Pötty's settings under its row in Settings > Plugins.
Column {
    id: root

    property var api: null

    readonly property var theme: api ? api.theme : null
    readonly property var main: api ? api.main : null
    readonly property string agent: main ? main.agent : "claude"

    onAgentChanged: if (main) main.refreshModels(agent)
    Component.onCompleted: if (main) main.refreshModels(agent)
    Connections {
        target: root.main
        ignoreUnknownSignals: true
        function onBinsChanged() { root.main.refreshModels(root.agent); }
    }

    width: parent ? parent.width : 0

    function workerDetail() {
        if (!main)
            return "";
        switch (main.workerState) {
        case "missing": return main.setupRunning ? main.setupLine : "Not installed";
        case "ready": return "Loaded on " + (main.deviceName || "GPU");
        case "loading": return "Loading…";
        case "downloading": return "Downloading…";
        case "failed": return "Failed to load";
        }
        return "Not loaded (VRAM free)";
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Speech model"
        description: "Qwen3-ASR runs locally on the GPU through ROCm in a private Python environment (~/.local/share/vellum-assistant). The 1.7B model needs about 4 GB of VRAM, the 0.6B about 2 GB."
        detail: root.workerDetail()
        controlWidth: 200

        SharedUi.SettingSelect {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 200
            theme: root.theme
            model: [
                { "label": "Qwen3-ASR 1.7B", "value": "Qwen/Qwen3-ASR-1.7B" },
                { "label": "Qwen3-ASR 0.6B", "value": "Qwen/Qwen3-ASR-0.6B" }
            ]
            value: root.api ? root.api.setting("asrModel", "Qwen/Qwen3-ASR-1.7B") : ""
            onActivated: value => root.api.setSetting("asrModel", value)
        }
    }

    SharedUi.SettingRow {
        visible: root.main !== null && root.main.workerState === "missing"
        theme: root.theme
        label: "Install"
        description: "Downloads uv, Python 3.12, PyTorch for ROCm and qwen-asr, then the model. About 20 GB in total; nothing is installed system wide."
        controlWidth: 160

        SharedUi.ActionButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            theme: root.theme
            primary: true
            enabled: root.main !== null && !root.main.setupRunning
            label: root.main && root.main.setupRunning ? "Installing…" : "Install"
            onClicked: root.main.runSetup()
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Language"
        description: "Forcing your language is more accurate than detection, especially for Hungarian."
        controlWidth: 200

        SharedUi.SettingSelect {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 200
            theme: root.theme
            model: [
                { "label": "Hungarian", "value": "Hungarian" },
                { "label": "English", "value": "English" },
                { "label": "German", "value": "German" },
                { "label": "Detect", "value": "auto" }
            ]
            value: root.api ? root.api.setting("language", "Hungarian") : ""
            onActivated: value => root.api.setSetting("language", value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Stop on pause"
        description: "Ends the recording on its own after you stop talking. Turn it off to stop with a second click or the stop hotkey (push to talk)."
        controlWidth: 48

        SharedUi.SettingToggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            theme: root.theme
            checked: root.api ? root.api.setting("autoStop", true) : true
            onToggled: value => root.api.setSetting("autoStop", value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Pause length"
        description: "How long a silence ends the recording."
        controlWidth: 220

        SharedUi.SettingSlider {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 220
            theme: root.theme
            from: 600
            to: 3000
            stepSize: 100
            suffix: " ms"
            value: root.api ? root.api.setting("silenceMs", 1200) : 1200
            onCommitted: value => root.api.setSetting("silenceMs", Math.round(value))
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Keep model loaded"
        description: "Minutes without use before the speech model leaves the GPU. 0 keeps it loaded until the shell stops. Waking takes a few seconds; you can start talking meanwhile."
        controlWidth: 220

        SharedUi.SettingSlider {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 220
            theme: root.theme
            from: 0
            to: 60
            stepSize: 5
            suffix: " min"
            value: root.api ? root.api.setting("unloadMinutes", 10) : 10
            onCommitted: value => root.api.setSetting("unloadMinutes", Math.round(value))
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Load at startup"
        description: "Loads the speech model as soon as the shell starts, so the first request is fast."
        controlWidth: 48

        SharedUi.SettingToggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            theme: root.theme
            checked: root.api ? root.api.setting("preload", false) : false
            onToggled: value => root.api.setSetting("preload", value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "AI agent"
        description: "The CLI that answers and carries out your requests. Each runs with its own account and login; Pötty only starts it. A new conversation starts when you switch."
        detail: root.main && root.main.bins[root.agent] === undefined ? "Not installed" : ""
        controlWidth: 200

        SharedUi.SettingSelect {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 200
            theme: root.theme
            model: {
                var out = [];
                var list = Agents.list;
                for (var i = 0; i < list.length; i++) {
                    var installed = root.main && root.main.bins[list[i].id] !== undefined;
                    out.push({ "label": list[i].label + (installed ? "" : " (missing)"), "value": list[i].id });
                }
                return out;
            }
            value: root.agent
            onActivated: value => root.api.setSetting("agent", value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Model"
        description: "The faster the model, the sooner Pötty answers. The list comes from the agent's own CLI; Default uses that CLI's configuration."
        controlWidth: 240

        SharedUi.SettingSelect {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 240
            theme: root.theme
            searchable: true
            model: {
                var out = [{ "label": "Default", "value": "default" }];
                var ids = root.main ? root.main.modelsFor(root.agent) : [];
                for (var i = 0; i < ids.length; i++)
                    out.push({ "label": ids[i], "value": ids[i] });
                var current = root.main ? root.main.modelFor(root.agent) : "default";
                if (current !== "default" && ids.indexOf(current) < 0)
                    out.push({ "label": current, "value": current });
                return out;
            }
            value: root.main ? root.main.modelFor(root.agent) : "default"
            onActivated: value => root.main.setModelFor(root.agent, value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Permissions"
        description: "Chat only: answers and web search. Desktop: also hyprctl, playerctl, wpctl, notify-send, timers, the shell's IPC, the vellum daemon and reading files (Claude and Antigravity may also edit settings.json; Codex runs in its sandbox with writes limited to its workspace). Full access: the agent may run any command and edit files without asking."
        controlWidth: 200

        SharedUi.SettingSelect {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 200
            theme: root.theme
            model: [
                { "label": "Chat only", "value": "chat" },
                { "label": "Desktop control", "value": "desktop" },
                { "label": "Full access", "value": "full" }
            ]
            value: root.api ? root.api.setting("access", "desktop") : ""
            onActivated: value => root.api.setSetting("access", value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Conversation memory"
        description: "Requests within this many minutes of the last answer continue the same agent conversation."
        controlWidth: 220

        SharedUi.SettingSlider {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 220
            theme: root.theme
            from: 0
            to: 60
            stepSize: 5
            suffix: " min"
            value: root.api ? root.api.setting("conversationMinutes", 10) : 10
            onCommitted: value => root.api.setSetting("conversationMinutes", Math.round(value))
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Close after answer"
        description: "Hides the panel a few seconds after the answer, unless the pointer is on it. Esc or a click outside always hides it."
        controlWidth: 48

        SharedUi.SettingToggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            theme: root.theme
            checked: root.api ? root.api.setting("autoClose", true) : true
            onToggled: value => root.api.setSetting("autoClose", value)
        }
    }

    SharedUi.SettingRow {
        theme: root.theme
        label: "Hotkey"
        description: "Bound in ~/.config/hypr/vellum-binds.lua to: quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call voiceAssistant toggle. For push to talk, call start on press and stop on release, and turn off Stop on pause. While game mode is on, the hotkey does nothing and the speech model is unloaded."
        detail: root.api && root.api.gameModeActive === true ? "Off during game mode" : "Super + C"
        controlWidth: 0
    }
}
