pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

// Pötty, a little white sumi-e cat: a dome-shaped body with pointed ears, a
// curled tail, content ^^ eyes, pink cheeks and an ω mouth. The body, face and
// cheeks are plain Rectangles; only the ears and the tail are Shapes, and those
// move by rotation, so no path is re-tessellated while animating.
//
// Idle is deliberately still between short "life" bursts (a peek with open
// eyes, an ear twitch, a tail swish, a hop) so the window does not redraw every
// frame while nothing happens. Continuous loops only run in the active moods.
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

    // A character palette: a white cat with dark features and pink cheeks,
    // nudged towards the theme accent so it still belongs to the theme.
    readonly property color accentColor: theme ? theme.accent : "#d7472f"
    readonly property color warningColor: theme && theme.warning ? theme.warning : "#c9693f"
    function mix(base, over, amount) {
        var c = Qt.color(over);
        return Qt.tint(base, Qt.rgba(c.r, c.g, c.b, amount));
    }
    readonly property color bodyColor: mood === "listening" || mood === "speaking" ? mix("#f7f5f2", accentColor, 0.28)
        : mood === "error" ? mix("#f7f5f2", warningColor, 0.38)
        : mix("#f7f5f2", accentColor, 0.05)
    readonly property color faceColor: mix("#26232b", accentColor, 0.08)
    readonly property color cheekColor: "#f3a3b8"

    readonly property bool active: mood === "listening" || mood === "transcribing"
        || mood === "thinking" || mood === "speaking"

    // Body width; the body is a little taller than wide. The rest of the item
    // is room for the ears, the tail, the shadow and hops.
    readonly property real s: Math.min(width / 1.6, height / 1.46)
    readonly property real bodyH: s * 1.1

    // Look direction of the open eyes, -1..1.
    property real lookX: 0
    property real lookY: 0
    property real blink: 0          // 0 open .. 1 closed
    property real hop: 0            // px upwards
    property real squash: 0         // -1 tall .. 1 wide
    property real tilt: 0           // degrees
    property real wave: 0           // phase of the active loops, 0..1
    property real earL: 0           // ear rotation, degrees (outwards positive)
    property real earR: 0
    property real tailSwing: 0      // tail rotation, degrees
    property bool peeking: false    // idle: eyes open for a moment

    implicitWidth: 22
    implicitHeight: 22

    // ---- behaviour -------------------------------------------------------

    function randomBetween(a, b) {
        return a + Math.random() * (b - a);
    }

    function lifeBurst() {
        if (mood !== "idle" && mood !== "happy")
            return;
        var roll = Math.random();
        if (roll < 0.3) {
            peekAnim.dx = Math.random() < 0.5 ? -1 : 1;
            peekAnim.restart();
        } else if (roll < 0.55) {
            twitchAnim.leftEar = Math.random() < 0.5;
            twitchAnim.restart();
        } else if (roll < 0.82) {
            swishAnim.restart();
        } else if (roll < 0.93) {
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
        peeking = false;
        if (mood === "happy") {
            hopAnim.restart();
            swishAnim.restart();
        }
        if (mood === "listening")
            squashPop.restart();
    }

    Timer {
        id: lifeTimer

        running: pet.visible && (pet.mood === "idle" || pet.mood === "happy")
        repeat: true
        interval: 3800
        onTriggered: {
            interval = pet.randomBetween(2600, 6400);
            pet.lifeBurst();
        }
    }

    SequentialAnimation {
        id: blinkAnim

        NumberAnimation { target: pet; property: "blink"; to: 1; duration: 70; easing.type: Easing.InQuad }
        PauseAnimation { duration: 40 }
        NumberAnimation { target: pet; property: "blink"; to: 0; duration: 110; easing.type: Easing.OutQuad }
    }

    // Idle: open the eyes, look to one side, blink, close them again.
    SequentialAnimation {
        id: peekAnim

        property real dx: 1

        PropertyAction { target: pet; property: "peeking"; value: true }
        NumberAnimation { target: pet; property: "lookX"; to: peekAnim.dx; duration: 200; easing.type: Easing.OutCubic }
        PauseAnimation { duration: 650 }
        ScriptAction { script: blinkAnim.restart() }
        PauseAnimation { duration: 450 }
        NumberAnimation { target: pet; property: "lookX"; to: 0; duration: 240; easing.type: Easing.InOutCubic }
        PauseAnimation { duration: 250 }
        PropertyAction { target: pet; property: "peeking"; value: false }
    }

    SequentialAnimation {
        id: twitchAnim

        property bool leftEar: true

        NumberAnimation { target: pet; property: twitchAnim.leftEar ? "earL" : "earR"; to: 16; duration: 70; easing.type: Easing.OutQuad }
        NumberAnimation { target: pet; property: twitchAnim.leftEar ? "earL" : "earR"; to: -3; duration: 90; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pet; property: twitchAnim.leftEar ? "earL" : "earR"; to: 10; duration: 70; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pet; property: twitchAnim.leftEar ? "earL" : "earR"; to: 0; duration: 180; easing.type: Easing.OutBack }
    }

    SequentialAnimation {
        id: swishAnim

        NumberAnimation { target: pet; property: "tailSwing"; to: -18; duration: 220; easing.type: Easing.OutQuad }
        NumberAnimation { target: pet; property: "tailSwing"; to: 12; duration: 300; easing.type: Easing.InOutSine }
        NumberAnimation { target: pet; property: "tailSwing"; to: -6; duration: 260; easing.type: Easing.InOutSine }
        NumberAnimation { target: pet; property: "tailSwing"; to: 0; duration: 320; easing.type: Easing.OutBack }
    }

    SequentialAnimation {
        id: wiggleAnim

        NumberAnimation { target: pet; property: "tilt"; to: -8; duration: 120; easing.type: Easing.OutQuad }
        NumberAnimation { target: pet; property: "tilt"; to: 6; duration: 160; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pet; property: "tilt"; to: -3; duration: 140; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pet; property: "tilt"; to: 0; duration: 160; easing.type: Easing.OutBack }
    }

    SequentialAnimation {
        id: hopAnim

        NumberAnimation { target: pet; property: "squash"; to: 0.35; duration: 90; easing.type: Easing.OutQuad }
        ParallelAnimation {
            NumberAnimation { target: pet; property: "squash"; to: -0.25; duration: 140; easing.type: Easing.OutQuad }
            NumberAnimation { target: pet; property: "hop"; to: pet.s * 0.2; duration: 200; easing.type: Easing.OutQuad }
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

    // Phase of the active loops (tail sway, thinking dot): only while active.
    NumberAnimation {
        target: pet
        property: "wave"
        from: 0
        to: 1
        duration: pet.mood === "thinking" ? 1400 : pet.mood === "listening" ? 1600 : 1100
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

    // Ears: perked while listening, laid back on error, otherwise the twitch.
    readonly property real earPose: mood === "listening" ? -6 : mood === "error" ? 26 : mood === "sleep" ? 10 : 0
    property real earBase: earPose
    Behavior on earBase { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }

    // Tail: sways while active, droops on error, otherwise the swish.
    readonly property real tailPose: mood === "error" ? 16 : mood === "sleep" ? 10 : 0
    property real tailBase: tailPose
    Behavior on tailBase { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    readonly property real tailSway: !active ? 0
        : Math.sin(wave * Math.PI * 2) * (mood === "speaking" ? 12 : mood === "listening" ? 6 + voice * 10 : 8)

    // ---- drawing ---------------------------------------------------------

    // An arc of a ring: the top half (∩) or the bottom half (∪).
    component ArcLine: Item {
        id: arc

        property bool up: true
        property real thickness: 2
        property color color: "black"

        height: width / 2
        clip: true

        Rectangle {
            y: arc.up ? 0 : -arc.height
            width: arc.width
            height: arc.width
            radius: width / 2
            color: "transparent"
            border.width: arc.thickness
            border.color: arc.color
        }
    }

    // Shadow on the floor; it shrinks while the cat is in the air.
    // A circle squashed into an ellipse (a pill would read as a bar).
    Rectangle {
        id: shadow

        readonly property real lift: Math.min(1, pet.hop / Math.max(1, pet.s * 0.2))

        width: pet.s * (1.12 - lift * 0.3)
        height: width
        radius: width / 2
        x: body.x + pet.s / 2 - width / 2 + pet.s * 0.04
        y: pet.height - pet.s * 0.1 - height / 2
        color: "black"
        opacity: 0.38 - lift * 0.14
        transform: Scale { origin.y: shadow.height / 2; yScale: 0.11 }
    }

    // Sound rings while listening.
    Repeater {
        model: pet.roomy ? 2 : 0

        Rectangle {
            id: ring

            required property int index
            property real t: 0

            x: body.x + pet.s / 2 - width / 2
            y: body.y + pet.bodyH * 0.45 - height / 2
            width: pet.s * (1.1 + t * 0.7)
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

        readonly property real w: pet.s
        readonly property real h: pet.bodyH

        width: w
        height: h
        // The tail sticks out to the right, so the body sits left of centre.
        x: (pet.width - w * 1.5) / 2
        y: pet.height - pet.s * 0.12 - h - pet.hop - pet.breath * pet.s * 0.04
        rotation: pet.tilt + (pet.mood === "thinking" ? Math.sin(pet.wave * Math.PI * 2) * 3 : 0)
        transformOrigin: Item.Bottom

        transform: Scale {
            origin.x: body.w / 2
            origin.y: body.h
            xScale: 1 + pet.squash * 0.18 + pet.voice * 0.1
            yScale: 1 - pet.squash * 0.16 + pet.voice * 0.14 + pet.snore * 0.03
        }

        // Tail: from inside the body out to the right, up, and curled
        // outwards at the tip. It swings around its root.
        Shape {
            id: tail

            readonly property real rootX: body.w * 0.82
            readonly property real rootY: body.h * 0.93

            width: body.w * 1.6
            height: body.h
            preferredRendererType: Shape.CurveRenderer
            transform: Rotation {
                origin.x: tail.rootX
                origin.y: tail.rootY
                angle: pet.tailBase + pet.tailSwing + pet.tailSway
            }

            ShapePath {
                strokeColor: pet.bodyColor
                strokeWidth: body.w * 0.09
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin

                startX: tail.rootX
                startY: tail.rootY
                PathCubic {
                    control1X: body.w * 1.08; control1Y: body.h * 0.99
                    control2X: body.w * 1.28; control2Y: body.h * 0.9
                    x: body.w * 1.3; y: body.h * 0.64
                }
                PathCubic {
                    control1X: body.w * 1.31; control1Y: body.h * 0.5
                    control2X: body.w * 1.36; control2Y: body.h * 0.42
                    x: body.w * 1.45; y: body.h * 0.44
                }
            }
        }

        // Ears: pointed triangles at the shoulders whose base hides inside
        // the head. Each one turns around the middle of its base.
        Repeater {
            model: 2

            Shape {
                id: ear

                required property int index
                readonly property bool isLeft: index === 0
                // Mirrors an x coordinate for the right ear.
                function ex(x) { return (isLeft ? x : 1 - x) * body.w; }

                width: body.w
                height: body.h
                preferredRendererType: Shape.CurveRenderer
                transform: Rotation {
                    origin.x: ear.ex(0.3)
                    origin.y: body.h * 0.16
                    angle: (ear.isLeft ? -1 : 1) * (pet.earBase + (ear.isLeft ? pet.earL : pet.earR))
                }

                ShapePath {
                    strokeColor: pet.bodyColor
                    strokeWidth: body.w * 0.05
                    fillColor: pet.bodyColor
                    joinStyle: ShapePath.RoundJoin

                    startX: ear.ex(0.17)
                    startY: body.h * 0.26
                    PathLine { x: ear.ex(0.15); y: -body.w * 0.15 }
                    PathLine { x: ear.ex(0.45); y: body.h * 0.08 }
                    PathLine { x: ear.ex(0.32); y: body.h * 0.28 }
                    PathLine { x: ear.ex(0.17); y: body.h * 0.26 }
                }
            }
        }

        // The body: a bell with a round head, sides that widen towards the
        // floor and a flat bottom with soft corners.
        Shape {
            width: body.w
            height: body.h
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: "transparent"
                strokeWidth: 0
                fillColor: pet.bodyColor
                Behavior on fillColor { ColorAnimation { duration: 240 } }

                startX: body.w * 0.13
                startY: body.h
                PathLine { x: body.w * 0.87; y: body.h }
                PathQuad { controlX: body.w; controlY: body.h; x: body.w; y: body.h - body.w * 0.13 }
                PathCubic {
                    control1X: body.w * 0.99; control1Y: body.h * 0.55
                    control2X: body.w * 0.93; control2Y: body.h * 0.28
                    x: body.w * 0.82; y: body.h * 0.12
                }
                PathCubic {
                    control1X: body.w * 0.72; control1Y: -body.h * 0.02
                    control2X: body.w * 0.28; control2Y: -body.h * 0.02
                    x: body.w * 0.18; y: body.h * 0.12
                }
                PathCubic {
                    control1X: body.w * 0.07; control1Y: body.h * 0.28
                    control2X: body.w * 0.01; control2Y: body.h * 0.55
                    x: 0; y: body.h - body.w * 0.13
                }
                PathQuad { controlX: 0; controlY: body.h; x: body.w * 0.13; y: body.h }
            }
        }

        // Cheeks: always a little pink, rosier when happy or talking.
        Repeater {
            model: 2

            Rectangle {
                required property int index

                width: body.w * 0.19
                height: width * 0.66
                radius: height / 2
                x: (index === 0 ? body.w * 0.16 : body.w * 0.84) - width / 2
                y: body.w * 0.66
                color: pet.cheekColor
                opacity: pet.mood === "happy" || pet.mood === "speaking" ? 1
                    : pet.mood === "error" ? 0.35 : 0.8
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }
        }

        // Eyes.
        Repeater {
            model: 2

            Item {
                id: eye

                required property int index
                property real w: body.w * (pet.mood === "listening" ? 0.13 : 0.115)
                property real h: body.w * (pet.mood === "listening" ? 0.2 : 0.17)
                readonly property real cx: body.w * (index === 0 ? 0.33 : 0.67)
                    + (open ? pet.lookX * body.w * 0.06 : 0)
                readonly property real cy: body.w * 0.54 + (open ? pet.lookY * body.w * 0.05 : 0)
                readonly property bool closed: pet.mood === "sleep"
                readonly property bool crossed: pet.mood === "error"
                // Content ^^ at rest, as on the picture; open when busy or peeking.
                readonly property bool content: pet.mood === "happy" || (pet.mood === "idle" && !pet.peeking)
                readonly property bool open: !closed && !crossed && !content

                Behavior on w { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                Behavior on h { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }

                // Open: a rounded oval that squashes to a line when blinking.
                Rectangle {
                    visible: eye.open
                    width: eye.w
                    height: Math.max(body.w * 0.035, eye.h * (1 - pet.blink * 0.92))
                    radius: width / 2
                    x: eye.cx - width / 2
                    y: eye.cy - height / 2
                    color: pet.faceColor

                    // Catchlight.
                    Rectangle {
                        visible: pet.roomy && pet.blink < 0.5
                        width: parent.width * 0.4
                        height: width
                        radius: width / 2
                        x: parent.width * 0.48
                        y: parent.height * 0.14
                        color: "white"
                        opacity: 0.9
                    }
                }

                // Content: ^ arcs.
                ArcLine {
                    visible: eye.content
                    up: true
                    width: body.w * 0.19
                    thickness: Math.max(1.2, body.w * 0.048)
                    color: pet.faceColor
                    x: eye.cx - width / 2
                    y: eye.cy - height * 0.55
                }

                // Sleeping: drooping ∪ arcs, lower on the face.
                ArcLine {
                    visible: eye.closed
                    up: false
                    width: body.w * 0.16
                    thickness: Math.max(1.2, body.w * 0.04)
                    color: pet.faceColor
                    x: eye.cx - width / 2
                    y: eye.cy - height * 0.2
                }

                // Error: a little x.
                Repeater {
                    model: eye.crossed ? 2 : 0

                    Rectangle {
                        required property int index

                        width: eye.w * 1.5
                        height: Math.max(1.2, body.w * 0.042)
                        radius: height / 2
                        x: eye.cx - width / 2
                        y: eye.cy - height / 2
                        rotation: index === 0 ? 45 : -45
                        color: pet.faceColor
                    }
                }
            }
        }

        // Mouth: a small ω, opening to an "o" while listening and chattering
        // under the ω while speaking; a flat line on error.
        Item {
            id: mouth

            readonly property real cx: body.w * 0.5 + (pet.mood === "thinking" ? body.w * 0.05 : 0)
            readonly property real cy: body.w * 0.66
            readonly property real lobe: body.w * 0.095
            readonly property real line: Math.max(1.1, body.w * 0.035)

            anchors.fill: parent

            Repeater {
                model: pet.mood === "listening" || pet.mood === "error" ? 0 : 2

                ArcLine {
                    required property int index

                    up: false
                    width: mouth.lobe
                    thickness: mouth.line
                    color: pet.faceColor
                    x: mouth.cx - (index === 0 ? width : 0) + (index === 0 ? 1 : -1) * mouth.line * 0.5
                    y: mouth.cy - mouth.line
                }
            }

            // Open mouth: listening ("o" with the voice), speaking (chatter).
            Rectangle {
                readonly property real openH: pet.mood === "speaking" ? body.w * (0.025 + pet.talk * 0.09)
                    : pet.mood === "listening" ? body.w * (0.06 + pet.voice * 0.07)
                    : 0

                visible: openH > 0.5
                width: body.w * (pet.mood === "listening" ? 0.09 : 0.1)
                height: openH
                radius: Math.min(width, height) / 2
                x: mouth.cx - width / 2
                y: pet.mood === "listening" ? mouth.cy - body.w * 0.02 : mouth.cy + mouth.lobe * 0.45
                color: pet.faceColor
            }

            // Error: a short flat line.
            Rectangle {
                visible: pet.mood === "error"
                width: body.w * 0.14
                height: mouth.line
                radius: height / 2
                x: mouth.cx - width / 2
                y: mouth.cy + mouth.lobe * 0.2
                color: pet.faceColor
            }
        }
    }

    // Thinking: a dot orbiting the head.
    Rectangle {
        readonly property real angle: pet.wave * Math.PI * 2

        visible: pet.mood === "thinking"
        width: Math.max(3, pet.s * 0.15)
        height: width
        radius: width / 2
        color: pet.accentColor
        x: body.x + pet.s / 2 + Math.cos(angle) * pet.s * 0.66 - width / 2
        y: body.y + pet.s * 0.2 + Math.sin(angle) * pet.s * 0.2 - height / 2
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
        x: body.x + body.w * 0.95 + pet.snore * pet.s * 0.15
        y: body.y - body.w * 0.2 - pet.snore * pet.s * 0.35
        opacity: pet.snore < 0.8 ? 0.9 : (1 - pet.snore) * 4.5
    }
}
