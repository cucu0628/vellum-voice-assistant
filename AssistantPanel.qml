import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../ui" as SharedUi

// Pötty's drop-down: centred under the bar like the launcher, opened only by
// the hotkey. It shows the pet, what it heard and Claude's answer; there is no
// chat history. Esc or a click outside hides it.
PanelWindow {
    id: panel

    property var api: null
    property var assistant: null
    property bool opened: false

    readonly property var theme: api ? api.theme : null
    readonly property int barHeight: api ? api.barHeight : 26
    readonly property color fg: theme ? theme.foreground : "#e8ddc7"
    readonly property color mutedFg: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property color accent: theme ? theme.accent : "#d7472f"
    readonly property color warningFg: theme && theme.warning ? theme.warning : "#c9693f"

    readonly property string phase: assistant ? assistant.phase : "idle"
    readonly property bool missing: assistant !== null && assistant.workerState === "missing"
    readonly property string transcript: assistant ? assistant.transcript : ""
    readonly property string answerText: phase === "answering" || phase === "done" ? (assistant ? assistant.answer : "") : ""
    readonly property string hint: {
        switch (phase) {
        case "listening": return "Pause or press the hotkey to send · Esc cancels";
        case "transcribing":
        case "thinking":
        case "answering": return "Hotkey hides · Esc cancels";
        }
        return "Hotkey to talk · Esc closes";
    }

    visible: opened || sheet.reveal > 0
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.plugin.voice-assistant"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    onOpenedChanged: if (opened) keys.forceActiveFocus()

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: event => {
            if (panel.assistant) panel.assistant.dismiss();
            event.accepted = true;
        }
    }

    // A click outside hides the panel; the work in progress goes on.
    MouseArea {
        anchors.fill: parent
        enabled: panel.opened
        onClicked: if (panel.assistant) panel.assistant.closePanel()
    }

    Item {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        y: panel.barHeight
        width: Math.min(560, panel.width - 32)
        height: Math.min(panel.height - panel.barHeight - 12, column.implicitHeight + 28)
        clip: true

        Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        HoverHandler {
            onHoveredChanged: if (panel.assistant) panel.assistant.panelHovered = hovered
        }

        SharedUi.PopupFrame {
            id: sheet

            anchors.fill: parent
            theme: panel.theme
            shown: panel.opened

            MouseArea {
                anchors.fill: parent
                onClicked: mouse => mouse.accepted = true
            }

            Column {
                id: column

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                spacing: 12

                Item {
                    width: parent.width
                    height: Math.max(64, body.implicitHeight)

                    Mascot {
                        id: pet

                        width: 64
                        height: 64
                        theme: panel.theme
                        mood: panel.assistant ? panel.assistant.mood : "idle"
                        level: panel.assistant ? panel.assistant.level : 0
                    }

                    Column {
                        id: body

                        anchors.left: pet.right
                        anchors.leftMargin: 16
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: 6
                        spacing: 8

                        Text {
                            width: parent.width
                            text: panel.assistant ? panel.assistant.statusText : ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: panel.phase === "listening" ? panel.accent : panel.fg
                            font.family: "OpenMono Kinky"
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }

                        // Voice meter while listening.
                        Row {
                            visible: panel.phase === "listening"
                            height: 24
                            spacing: 4

                            Repeater {
                                model: 13

                                Rectangle {
                                    required property int index
                                    readonly property real shape: 1 - Math.abs(index - 6) / 7

                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 4
                                    radius: 2
                                    height: 4 + 20 * Math.min(1, (panel.assistant ? panel.assistant.level : 0)
                                        * (0.4 + shape * 0.8) * (0.75 + 0.25 * Math.sin(index * 1.7)))
                                    color: panel.accent
                                    Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            visible: text !== "" && panel.phase !== "listening"
                            text: panel.transcript !== "" ? "“" + panel.transcript + "”" : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            color: panel.mutedFg
                            font.family: "OpenMono Kinky"
                            font.pixelSize: 12
                        }

                        Text {
                            width: parent.width
                            visible: panel.answerText !== ""
                            text: panel.answerText
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 12
                            elide: Text.ElideRight
                            lineHeight: 1.15
                            color: panel.fg
                            font.family: "OpenMono Kinky"
                            font.pixelSize: 13
                        }

                        Text {
                            width: parent.width
                            visible: panel.phase === "error" || panel.missing
                            text: panel.phase === "error" && panel.assistant ? panel.assistant.errorText
                                : "The speech model is not installed yet (about 20 GB)."
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 6
                            elide: Text.ElideRight
                            color: panel.warningFg
                            font.family: "OpenMono Kinky"
                            font.pixelSize: 12
                        }

                        Row {
                            visible: panel.missing
                            spacing: 8

                            SharedUi.ActionButton {
                                theme: panel.theme
                                primary: true
                                enabled: panel.assistant !== null && !panel.assistant.setupRunning
                                label: panel.assistant && panel.assistant.setupRunning ? "Installing…" : "Install speech model"
                                onClicked: panel.assistant.runSetup()
                            }

                            Text {
                                width: Math.max(0, body.width - 200)
                                anchors.verticalCenter: parent.verticalCenter
                                visible: panel.assistant !== null && panel.assistant.setupRunning
                                text: panel.assistant ? panel.assistant.setupLine : ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: panel.mutedFg
                                font.family: "OpenMono Kinky"
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: panel.hint
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    color: panel.mutedFg
                    font.family: "OpenMono Kinky"
                    font.pixelSize: 10
                }
            }
        }
    }
}
