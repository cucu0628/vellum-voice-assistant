.pragma library

// The AI agents Pötty can hand a request to. Each one is a CLI run once per
// request in the workspace (~/.local/share/vellum-assistant/workspace), which
// holds the persona (AGENTS.md / GEMINI.md) and the vellum-shell skill.
//
// command(agent, o) builds the argv; parse(agent, line) turns one line of the
// CLI's JSON output into normalised events for Main.qml:
//   { kind: "session", id }      conversation id to resume next time
//   { kind: "reset" }            a new assistant message starts (drop the draft)
//   { kind: "delta", text }      streamed text to append
//   { kind: "text", text }       a complete text block (replaces the draft)
//   { kind: "tool", label }      the agent runs a tool
//   { kind: "done", text }       final answer ("" = keep the draft)
//   { kind: "error", message }
//   { kind: "notice", text }     a plain-text line (e.g. a permission refusal)

var list = [
    { "id": "claude", "label": "Claude Code" },
    { "id": "codex", "label": "Codex" },
    { "id": "opencode", "label": "OpenCode" },
    { "id": "antigravity", "label": "Antigravity" }
];

// Where the installers put each CLI; the shell's PATH often lacks these.
var binaries = {
    "claude": ["$HOME/.local/bin/claude", "claude"],
    "codex": ["$HOME/.local/bin/codex", "codex"],
    "opencode": ["$HOME/.opencode/bin/opencode", "opencode"],
    "antigravity": ["$HOME/.local/bin/agy", "agy"]
};

// Fast defaults: a voice assistant should answer in seconds.
var defaultModels = {
    "claude": "sonnet",
    "codex": "gpt-6-luna",
    "opencode": "default",
    "antigravity": "gemini-4-hydrogen-low"
};

// Shown until the CLI's own list has been read.
var fallbackModels = {
    "claude": ["haiku", "sonnet", "opus"],
    "codex": ["gpt-6-luna", "gpt-5.6-luna"],
    "opencode": [],
    "antigravity": ["gemini-4-hydrogen-low", "gemini-4-hydrogen-medium", "gemini-4-hydrogen-high"]
};

// Command prefixes the "Desktop control" level allows without asking.
var desktopCommands = [
    "hyprctl", "playerctl", "wpctl", "pactl", "notify-send", "xdg-open", "gtk-launch",
    "quickshell ipc", "systemd-run --user", "vellum", "timeout 3 vellum",
    "date", "ls", "cat", "head", "uptime", "free", "df", "sensors", "nmcli", "bluetoothctl",
    // Read-only helpers agents like to check things with first. Antigravity
    // ends the whole turn when one command is refused, so keep these open.
    "xdg-settings get", "xdg-mime query", "which", "echo", "printenv", "whoami", "id",
    "uname", "hostname", "pgrep", "ps", "grep", "jq", "wc", "sort", "tail", "cut", "tr", "sleep",
    // Which media players exist (read-only), then Hibiki over MPRIS: only
    // its own bus name, never the whole session bus.
    "busctl --user list",
    "busctl --user call org.mpris.MediaPlayer2.hibiki",
    "busctl --user get-property org.mpris.MediaPlayer2.hibiki",
    "busctl --user set-property org.mpris.MediaPlayer2.hibiki",
    "busctl --user --json=short get-property org.mpris.MediaPlayer2.hibiki"
];

function label(agent) {
    for (var i = 0; i < list.length; i++) {
        if (list[i].id === agent)
            return list[i].label;
    }
    return agent;
}

// The CLI that lists the models, or null when the list is fixed.
function modelListCommand(agent, bin) {
    switch (agent) {
    case "codex": return [bin, "debug", "models"];
    case "opencode": return [bin, "models"];
    case "antigravity": return [bin, "models"];
    }
    return null;
}

function parseModels(agent, text) {
    var out = [];
    var lines = String(text || "").split("\n");
    if (agent === "codex") {
        try {
            var models = JSON.parse(text).models || [];
            for (var i = 0; i < models.length; i++) {
                if (models[i].visibility === "list")
                    out.push(models[i].slug);
            }
        } catch (e) {}
    } else if (agent === "opencode") {
        for (var j = 0; j < lines.length; j++) {
            var line = lines[j].trim();
            if (/^[\w.-]+\/[\w.:#@-]+$/.test(line))
                out.push(line);
        }
    } else if (agent === "antigravity") {
        for (var k = 0; k < lines.length; k++) {
            var parts = lines[k].split("\t");
            if (parts.length >= 2 && parts[0].trim() !== "")
                out.push(parts[0].trim());
        }
    }
    return out;
}

function claudeTools() {
    var tools = ["Skill", "Read", "Glob", "Grep", "WebSearch", "WebFetch",
                 "Edit(~/.config/quickshell/vellum_shell/settings.json)"];
    for (var i = 0; i < desktopCommands.length; i++) {
        tools.push("Bash(" + desktopCommands[i] + ")");
        tools.push("Bash(" + desktopCommands[i] + " *)");
    }
    return tools;
}

function opencodePermissions(access, settingsPath) {
    if (access === "chat")
        return { "permission": { "edit": "deny", "shell": "deny", "bash": "deny", "webfetch": "allow" } };
    var shell = { "*": "deny" };
    for (var i = 0; i < desktopCommands.length; i++) {
        shell[desktopCommands[i]] = "allow";
        shell[desktopCommands[i] + " *"] = "allow";
    }
    // Older releases call the tool "bash", newer ones "shell".
    return { "permission": { "edit": "deny", "shell": shell, "bash": shell, "webfetch": "allow" } };
}

function antigravitySettings(access, settingsPath) {
    if (access === "chat") {
        return {
            "permissions": { "allow": ["read_file(*)", "read_url(*)"], "deny": ["command(*)", "write_file(*)"] }
        };
    }
    var allow = ["read_file(*)", "read_url(*)", "write_file(" + settingsPath + ")"];
    for (var i = 0; i < desktopCommands.length; i++)
        allow.push("command(" + desktopCommands[i] + ")");
    return {
        "enableTerminalSandbox": false,
        "permissions": { "allow": allow, "deny": ["command(sudo)", "command(rm)"] }
    };
}

// o: { bin, text, model, session, access, home, systemPrompt, settingsPath }
function command(agent, o) {
    var path = "PATH=" + o.home + "/.local/bin:" + o.home + "/.opencode/bin:/usr/local/bin:/usr/bin:/bin";
    var useModel = o.model && o.model !== "default";
    var cmd;
    switch (agent) {
    case "codex":
        cmd = ["/usr/bin/env", path, o.bin, "exec"];
        if (o.session)
            cmd.push("resume");
        cmd.push("--json", "--skip-git-repo-check",
                 "-c", "approval_policy=\"never\"",
                 "-c", "model_reasoning_effort=\"low\"");
        if (useModel)
            cmd.push("-m", o.model);
        if (o.access === "full") {
            cmd.push("--dangerously-bypass-approvals-and-sandbox");
        } else if (o.access === "chat") {
            cmd.push("-c", "sandbox_mode=\"read-only\"");
        } else {
            // Writes stay in the workspace; sockets (Hyprland, D-Bus, the
            // shell's IPC, the vellum daemon) need the network switch.
            cmd.push("-c", "sandbox_mode=\"workspace-write\"",
                     "-c", "sandbox_workspace_write.network_access=true");
        }
        if (o.session)
            cmd.push(o.session);
        cmd.push(o.text);
        return cmd;
    case "opencode":
        cmd = ["/usr/bin/env", path];
        // A private server: the background service would ignore this config.
        if (o.access !== "full")
            cmd.push("OPENCODE_CONFIG_CONTENT=" + JSON.stringify(opencodePermissions(o.access, o.settingsPath)));
        cmd.push(o.bin, "run", "--standalone", "--format", "json");
        if (useModel)
            cmd.push("-m", o.model);
        if (o.session)
            cmd.push("-s", o.session);
        if (o.access === "full")
            cmd.push("--auto");
        cmd.push(o.text);
        return cmd;
    case "antigravity":
        cmd = ["/usr/bin/env", path, o.bin, "-p", o.text, "--output-format", "stream-json"];
        if (useModel)
            cmd.push("--model", o.model);
        if (o.session)
            cmd.push("--conversation", o.session);
        // Print mode defaults to "auto", whose terminal sandbox hides ~/.config
        // and $XDG_RUNTIME_DIR (no hyprctl, no shell IPC). accept-edits runs
        // commands for real, but only those the allow rules name.
        if (o.access === "full")
            cmd.push("--dangerously-skip-permissions");
        else
            cmd.push("--mode", "accept-edits", "--settings", JSON.stringify(antigravitySettings(o.access, o.settingsPath)));
        return cmd;
    }
    // Claude Code. The prompt goes right after -p: the tool lists are variadic.
    cmd = ["/usr/bin/env", path, o.bin, "-p", o.text,
           "--output-format", "stream-json", "--verbose", "--include-partial-messages",
           "--strict-mcp-config", "--add-dir", o.home,
           "--append-system-prompt", o.systemPrompt];
    if (useModel)
        cmd.push("--model", o.model);
    if (o.session)
        cmd.push("--resume", o.session);
    if (o.access === "chat")
        cmd.push("--tools", "WebSearch", "WebFetch", "Skill", "--allowedTools", "WebSearch", "WebFetch", "Skill");
    else if (o.access === "full")
        cmd.push("--permission-mode", "bypassPermissions");
    else
        cmd = cmd.concat(["--allowedTools"], claudeTools());
    return cmd;
}

function shorten(name, detail) {
    detail = String(detail || "").split("\n")[0];
    if (detail.length > 60)
        detail = detail.slice(0, 57) + "…";
    return (name || "Tool") + (detail !== "" ? ": " + detail : "");
}

function inputDetail(input) {
    input = input || {};
    return input.command || input.CommandLine || input.description || input.url || input.query
        || input.pattern || input.file_path || input.filePath || input.path || "";
}

// Codex wraps API errors as JSON inside the message string.
function codexError(message) {
    try {
        var inner = JSON.parse(message);
        if (inner.error && inner.error.message)
            return inner.error.message;
    } catch (e) {}
    return String(message || "Codex failed.");
}

// Antigravity streams several agent_response steps; a new one replaces the draft.
var lastStep = -1;

function beginRun() {
    lastStep = -1;
}

function parse(agent, line) {
    var msg;
    try {
        msg = JSON.parse(line);
    } catch (e) {
        var text = String(line || "").trim();
        return text !== "" ? [{ "kind": "notice", "text": text }] : [];
    }
    var ev = [];
    if (agent === "codex") {
        var item = msg.item || {};
        if (msg.type === "thread.started" && msg.thread_id) {
            ev.push({ "kind": "session", "id": msg.thread_id });
        } else if (msg.type === "item.started" && item.type === "command_execution") {
            ev.push({ "kind": "tool", "label": shorten("Shell", item.command) });
        } else if (msg.type === "item.completed" && item.type === "agent_message") {
            ev.push({ "kind": "text", "text": item.text || "" });
        } else if (msg.type === "turn.completed") {
            ev.push({ "kind": "done", "text": "" });
        } else if (msg.type === "turn.failed") {
            ev.push({ "kind": "error", "message": codexError(msg.error ? msg.error.message : "") });
        } else if (msg.type === "error") {
            ev.push({ "kind": "error", "message": codexError(msg.message) });
        }
        return ev;
    }
    if (agent === "opencode") {
        var part = msg.part || {};
        if (msg.sessionID)
            ev.push({ "kind": "session", "id": msg.sessionID });
        if (msg.type === "text") {
            ev.push({ "kind": "text", "text": part.text || "" });
        } else if (msg.type === "tool_use") {
            var state = part.state || {};
            ev.push({ "kind": "tool", "label": shorten(part.tool, inputDetail(state.input)) });
        } else if (msg.type === "error") {
            var err = msg.error || {};
            ev.push({ "kind": "error", "message": (err.data && err.data.message) || err.message || err.name || "OpenCode failed." });
        }
        // OpenCode has no result event: the run ends when the process exits.
        return ev;
    }
    if (agent === "antigravity") {
        if (msg.event === "init" && msg.conversation_id) {
            ev.push({ "kind": "session", "id": msg.conversation_id });
        } else if (msg.event === "step_update") {
            var step = msg.step_update || {};
            if (step.step_type === "agent_response" && step.text_delta !== undefined) {
                if (step.step_index !== undefined && step.step_index !== lastStep) {
                    lastStep = step.step_index;
                    ev.push({ "kind": "reset" });
                }
                ev.push({ "kind": "delta", "text": step.text_delta });
            } else if (step.step_type === "tool" && step.state === "ACTIVE") {
                var info = step.tool_info || {};
                ev.push({ "kind": "tool", "label": shorten(step.tool_name, inputDetail(info.parameters)) });
            }
        } else if (msg.event === "result") {
            var result = msg.result || {};
            if (result.conversation_id)
                ev.push({ "kind": "session", "id": result.conversation_id });
            if (result.status === "SUCCESS")
                ev.push({ "kind": "done", "text": result.response || "" });
            else
                ev.push({ "kind": "error", "message": result.error || result.response || ("Antigravity: " + (result.status || "failed")) });
        }
        return ev;
    }
    // Claude Code stream-json.
    if (msg.type === "system" && msg.subtype === "init") {
        if (msg.session_id)
            ev.push({ "kind": "session", "id": msg.session_id });
    } else if (msg.type === "stream_event") {
        var se = msg.event || {};
        if (se.type === "message_start")
            ev.push({ "kind": "reset" });
        else if (se.type === "content_block_delta" && se.delta && se.delta.type === "text_delta")
            ev.push({ "kind": "delta", "text": se.delta.text });
    } else if (msg.type === "assistant" && msg.message) {
        var content = msg.message.content || [];
        for (var i = 0; i < content.length; i++) {
            if (content[i].type === "tool_use")
                ev.push({ "kind": "tool", "label": shorten(content[i].name, inputDetail(content[i].input)) });
        }
    } else if (msg.type === "result") {
        if (msg.session_id)
            ev.push({ "kind": "session", "id": msg.session_id });
        if (msg.is_error)
            ev.push({ "kind": "error", "message": String(msg.result || msg.subtype || "Claude returned an error.") });
        else
            ev.push({ "kind": "done", "text": String(msg.result || "") });
    }
    return ev;
}
