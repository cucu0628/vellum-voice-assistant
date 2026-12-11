pragma ComponentBehavior: Bound

import QtQuick

// Pötty, a little ghost-shaped blob. Built from plain Rectangles so every
// animation runs in the scene graph without repainting a Canvas.
//
// Idle is deliberately still between short "life" bursts (blink, glance, a
// wiggle) so the bar window does not redraw every frame while nothing happens.
// Continuous loops only run in the active moods.
//
// mood: sleep | idle | listening | transcribing | thinking | speaking | happy | error
Item {
    id: pet

    property var theme: null
    property string mood: "idle"
    // Microphone level 0..1 while listening.
    property real level: 0
    // Draws the decorations that only make sense at a larger size (Zz, rings).
    readonly property bool roomy: width >= 34

    readonly property color bodyColor: {
        var fg = theme ? theme.foreground : "#e8ddc7";
        var ac = theme ? theme.accent : "#d7472f";
        if (mood === "listening" || mood === "speaking")
            return Qt.tint(fg, Qt.rgba(Qt.color(ac).r, Qt.color(ac).g, Qt.color(ac).b, 0.55));
        if (mood === "error")
            return Qt.tint(fg, Qt.rgba(Qt.color(theme && theme.warning ? theme.warning : "#c9693f").r,
                                       Qt.color(theme && theme.warning ? theme.warning : "#c9693f").g,
                                       Qt.color(theme && theme.warning ? theme.warning : "#c9693f").b, 0.5));
        return fg;
    }
    readonly property color faceColor: theme ? theme.background : "#11130f"
    readonly property color accentColor: theme ? theme.accent : "#d7472f"

    readonly property bool active: mood === "listening" || mood === "transcribing"
        || mood === "thinking" || mood === "speaking"

    // Size of the body inside the item; the rest is room for hops and rings.
    readonly property real s: Math.min(width, height) * 0.78

    // Look direction of the eyes, -1..1.
    property real lookX: 0
    property real lookY: 0
    property real blink: 0          // 0 open .. 1 closed
    property real hop: 0            // px upwards
    property real squash: 0         // -1 tall .. 1 wide
    property real tilt: 0           // degrees
    property real wave: 0           // phase of the skirt scallops, 0..1

    implicitWidth: 22
    implicitHeight: 22

    // ---- behaviour -------------------------------------------------------

    function randomBetween(a, b) {
        return a + Math.random() * (b - a);
    }

    function lifeBurst() {
        if (mood !== "idle")
            return;
        var roll = Math.random();
        if (roll < 0.5) {
            blinkAnim.restart();
        } else if (roll < 0.75) {
            glanceAnim.dx = Math.random() < 0.5 ? -1 : 1;
            glanceAnim.restart();
        } else if (roll < 0.9) {
            wiggleAnim.restart();
        } else {
            hopAnim.restart();
        }
    }

    function greet() {
        if (!wiggleAnim.running && !hopAnim.running)
            wiggleAnim.restart();
    }

    onMoodChanged: {
        lookX = 0;
        lookY = 0;
        if (mood === "happy")
            hopAnim.restart();
        if (mood === "listening")
            squashPop.restart();
    }

    Timer {
        id: lifeTimer

        running: pet.visible && (pet.mood === "idle" || pet.mood === "happy")
        repeat: true
        interval: 4200
        onTriggered: {
            interval = pet.randomBetween(2600, 6800);
            pet.lifeBurst();
        }
    }

    SequentialAnimation {
        id: blinkAnim

        NumberAnimation { target: pet; property: "blink"; to: 1; duration: 70; easing.type: Easing.InQuad }
        PauseAnimation { duration: 40 }
        NumberAnimation { target: pet; property: "blink"; to: 0; duration: 110; easing.type: Easing.OutQuad }
    }

    SequentialAnimation {
        id: glanceAnim

        property real dx: 1

        NumberAnimation { target: pet; property: "lookX"; to: glanceAnim.dx; duration: 180; easing.type: Easing.OutCubic }
        PauseAnimation { duration: 700 }
        ScriptAction { script: if (Math.random() < 0.5) blinkAnim.restart() }
        NumberAnimation { target: pet; property: "lookX"; to: 0; duration: 260; easing.type: Easing.InOutCubic }
    }

    SequentialAnimation {
        id: wiggleAnim

        NumberAnimation { target: pet; property: "tilt"; to: -9; duration: 120; easing.type: Easing.OutQuad }
        NumberAnimation { target: pet; property: "tilt"; to: 7; duration: 160; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pet; property: "tilt"; to: -4; duration: 140; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pet; property: "tilt"; to: 0; duration: 160; easing.type: Easing.OutBack }
    }

    SequentialAnimation {
        id: hopAnim

        NumberAnimation { target: pet; property: "squash"; to: 0.35; duration: 90; easing.type: Easing.OutQuad }
        ParallelAnimation {
            NumberAnimation { target: pet; property: "squash"; to: -0.25; duration: 140; easing.type: Easing.OutQuad }
            NumberAnimation { target: pet; property: "hop"; to: pet.s * 0.22; duration: 200; easing.type: Easing.OutQuad }
        }
        ParallelAnimation {
            NumberAnimation { target: pet; property: "hop"; to: 0; duration: 220; easing.type: Easing.InQuad }
            NumberAnimation { target: pet; property: "squash"; to: 0; duration: 220 }
        }
        NumberAnimation { target: pet; property: "squash"; to: 0.25; duration: 70; easing.type: Easing.OutQuad }
        NumberAnimation { target: pet; property: "squash"; to: 0; duration: 220; easing.type: Easing.OutBack }
    }

    SequentialAnimation {
        id: squashPop

        NumberAnimation { target: pet; property: "squash"; to: -0.3; duration: 110; easing.type: Easing.OutQuad }
        NumberAnimation { target: pet; property: "squash"; to: 0; duration: 320; easing.type: Easing.OutElastic }
    }

    // Skirt wave: only while active, otherwise the scallops stay put.
    NumberAnimation {
        target: pet
        property: "wave"
        from: 0
        to: 1
        duration: pet.mood === "thinking" ? 700 : 1100
        loops: Animation.Infinite
        running: pet.visible && pet.active
        onRunningChanged: if (!running) pet.wave = 0
    }

    // Breathing while listening follows the voice; otherwise a slow bob in
    // the active moods.
    property real breath: 0
    SequentialAnimation on breath {
        running: pet.visible && pet.active && pet.mood !== "listening"
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0; duration: 900; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) pet.breath = 0
    }

    // Transcribing: eyes read left to right.
    SequentialAnimation {
        running: pet.visible && pet.mood === "transcribing"
        loops: Animation.Infinite
        NumberAnimation { target: pet; property: "lookX"; from: -0.9; to: 0.9; duration: 520; easing.type: Easing.InOutSine }
        PauseAnimation { duration: 80 }
        NumberAnimation { target: pet; property: "lookX"; to: -0.9; duration: 160; easing.type: Easing.InQuad }
    }

    // Thinking: eyes drift up and around.
    SequentialAnimation {
        running: pet.visible && pet.mood === "thinking"
        loops: Animation.Infinite
        ParallelAnimation {
            NumberAnimation { target: pet; property: "lookY"; to: -0.9; duration: 300; easing.type: Easing.OutCubic }
            NumberAnimation { target: pet; property: "lookX"; to: 0.7; duration: 300; easing.type: Easing.OutCubic }
        }
        PauseAnimation { duration: 900 }
        NumberAnimation { target: pet; property: "lookX"; to: -0.7; duration: 500; easing.type: Easing.InOutSine }
        PauseAnimation { duration: 700 }
        ScriptAction { script: blinkAnim.restart() }
        NumberAnimation { target: pet; property: "lookX"; to: 0.7; duration: 500; easing.type: Easing.InOutSine }
    }

    // Speaking: the mouth chatters.
    property real talk: 0
    SequentialAnimation on talk {
        running: pet.visible && pet.mood === "speaking"
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: 90 }
        NumberAnimation { to: 0.3; duration: 110 }
        NumberAnimation { to: 0.8; duration: 80 }
        NumberAnimation { to: 0; duration: 140 }
        PauseAnimation { duration: 60 }
        onRunningChanged: if (!running) pet.talk = 0
    }

    // Sleeping: very slow breathing, only when there is room for the Zz.
    property real snore: 0
    SequentialAnimation on snore {
        running: pet.visible && pet.mood === "sleep" && pet.roomy
        loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: 2600; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) pet.snore = 0
    }

    // Smoothed microphone level for the body pulse.
    property real voice: mood === "listening" ? level : 0
    Behavior on voice { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }

    // ---- drawing ---------------------------------------------------------

    // Sound rings while listening.
    Repeater {
        model: pet.roomy ? 2 : 0

        Rectangle {
            id: ring

            required property int index
            property real t: 0

            anchors.centerIn: body
            width: pet.s * (1.0 + t * 0.7)
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 1.5
            border.color: pet.accentColor
            opacity: pet.mood === "listening" ? (1 - t) * (0.25 + pet.voice * 0.6) : 0
            visible: opacity > 0.01

            NumberAnimation on t {
                from: 0
                to: 1
                duration: 1400
                loops: Animation.Infinite
                running: pet.visible && pet.mood === "listening"
            }
            Component.onCompleted: t = ring.index * 0.5
        }
    }

    Item {
        id: body

        width: pet.s
        height: pet.s
        x: (pet.width - width) / 2
        y: (pet.height - height) / 2 + pet.s * 0.04 - pet.hop - pet.breath * pet.s * 0.05
        rotation: pet.tilt + (pet.mood === "thinking" ? Math.sin(pet.wave * Math.PI * 2) * 3 : 0)
        transformOrigin: Item.Bottom

        transform: Scale {
            origin.x: body.width / 2
            origin.y: body.height
            xScale: 1 + pet.squash * 0.18 + pet.voice * 0.12
            yScale: 1 - pet.squash * 0.16 + pet.voice * 0.16 + pet.snore * 0.03
        }

        // Head: a full circle on top.
        Rectangle {
            id: head

            width: parent.width
            height: parent.width
            radius: width / 2
            color: pet.bodyColor
            Behavior on color { ColorAnimation { duration: 240 } }
        }

        // Lower body down to the skirt.
        Rectangle {
            id: torso

            y: parent.width / 2
            width: parent.width
            height: parent.height * 0.36
            color: pet.bodyColor
        }

        // Skirt: three scallops that ripple while active.
        Repeater {
            model: 3

            Rectangle {
                required property int index
                readonly property real d: body.width / 3

                x: index * d
                y: torso.y + torso.height - d / 2
                   + Math.sin((pet.wave + index / 3) * Math.PI * 2) * d * 0.12
                width: d
                height: d
                radius: d / 2
                color: pet.bodyColor
            }
        }

        // Cheeks: happy and speaking.
        Repeater {
            model: 2

            Rectangle {
                required property int index

                width: body.width * 0.16
                height: width * 0.6
                radius: height / 2
                x: index === 0 ? body.width * 0.12 : body.width * 0.72
                y: body.width * 0.56
                color: pet.accentColor
                opacity: pet.mood === "happy" || pet.mood === "speaking" ? 0.55 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }
        }

        // Eyes.
        Repeater {
            model: 2

            Item {
                id: eye

                required property int index
                property real w: body.width * (pet.mood === "listening" ? 0.15 : 0.13)
                property real h: body.width * (pet.mood === "listening" ? 0.27 : 0.23)
                readonly property real cx: body.width * (index === 0 ? 0.33 : 0.67)
                    + pet.lookX * body.width * 0.07
                readonly property real cy: body.width * 0.44 + pet.lookY * body.width * 0.06
                readonly property bool closed: pet.mood === "sleep"
                readonly property bool smiling: pet.mood === "happy"
                readonly property bool crossed: pet.mood === "error"

                Behavior on w { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                Behavior on h { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }

                // Open eye: a rounded pill that squashes to a line when blinking.
                Rectangle {
                    visible: !eye.closed && !eye.smiling && !eye.crossed
                    width: eye.w
                    height: Math.max(body.width * 0.035, eye.h * (1 - pet.blink * 0.92))
                    radius: width / 2
                    x: eye.cx - width / 2
                    y: eye.cy - height / 2
                    color: pet.faceColor

                    // Catchlight.
                    Rectangle {
                        visible: pet.roomy && pet.blink < 0.5
                        width: parent.width * 0.38
                        height: width
                        radius: width / 2
                        x: parent.width * 0.5
                        y: parent.height * 0.14
                        color: pet.bodyColor
                        opacity: 0.85
                    }
                }

                // Closed (sleeping): a flat line.
                Rectangle {
                    visible: eye.closed
                    width: eye.w * 1.4
                    height: Math.max(1, body.width * 0.04)
                    radius: height / 2
                    x: eye.cx - width / 2
                    y: eye.cy + eye.h * 0.15
                    color: pet.faceColor
                }

                // Happy: an upside-down U arc (^).
                Item {
                    visible: eye.smiling
                    width: eye.w * 1.7
                    height: width / 2
                    x: eye.cx - width / 2
                    y: eye.cy - height * 0.6
                    clip: true

                    Rectangle {
                        width: parent.width
                        height: parent.width
                        radius: width / 2
                        color: "transparent"
                        border.width: Math.max(1.2, body.width * 0.05)
                        border.color: pet.faceColor
                    }
                }

                // Error: a little x.
                Repeater {
                    model: eye.crossed ? 2 : 0

                    Rectangle {
                        required property int index

                        width: eye.w * 1.6
                        height: Math.max(1.2, body.width * 0.045)
                        radius: height / 2
                        x: eye.cx - width / 2
                        y: eye.cy - height / 2
                        rotation: index === 0 ? 45 : -45
                        color: pet.faceColor
                    }
                }
            }
        }

        // Mouth: hidden at rest, an "o" while listening or thinking, chatters
        // while speaking, a wobbly line on error.
        Rectangle {
            readonly property real baseW: body.width * 0.14
            readonly property real openH: pet.mood === "speaking" ? body.width * (0.04 + pet.talk * 0.12)
                : pet.mood === "listening" ? body.width * (0.06 + pet.voice * 0.08)
                : pet.mood === "thinking" ? body.width * 0.05
                : pet.mood === "happy" ? body.width * 0.07
                : pet.mood === "error" ? body.width * 0.035
                : 0

            visible: openH > 0.5
            width: pet.mood === "thinking" ? baseW * 0.6 : pet.mood === "error" ? baseW * 1.3 : baseW
            height: openH
            radius: Math.min(width, height) / 2
            x: body.width / 2 - width / 2 + (pet.mood === "thinking" ? body.width * 0.08 : 0)
            y: body.width * 0.66
            color: pet.faceColor
        }
    }

    // Thinking: a dot orbiting the head.
    Rectangle {
        readonly property real angle: pet.wave * Math.PI * 2

        visible: pet.mood === "thinking"
        width: Math.max(3, pet.s * 0.16)
        height: width
        radius: width / 2
        color: pet.accentColor
        x: body.x + body.width / 2 + Math.cos(angle) * pet.s * 0.62 - width / 2
        y: body.y + body.width * 0.45 + Math.sin(angle) * pet.s * 0.22 - height / 2
        z: Math.sin(angle) > 0 ? 1 : -1
    }

    // Sleeping: a floating z.
    Text {
        visible: pet.mood === "sleep" && pet.roomy
        text: "z"
        textFormat: Text.PlainText
        font.family: "OpenMono Kinky"
        font.pixelSize: Math.max(10, pet.s * 0.3)
        font.weight: Font.DemiBold
        color: pet.theme ? pet.theme.muted : "#958b7a"
        x: body.x + body.width * 0.85 + pet.snore * pet.s * 0.15
        y: body.y - pet.snore * pet.s * 0.35
        opacity: pet.snore < 0.8 ? 0.9 : (1 - pet.snore) * 4.5
    }
}
