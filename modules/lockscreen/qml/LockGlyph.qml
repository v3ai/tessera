// LockGlyph - the padlock above the date while face unlock is on (biometrics spec 7.2).
// Original drawing: a 16 x 12 pt rounded body and an inverted-U shackle (10 pt wide,
// 8 pt tall, 2.2 pt stroke) whose legs enter the body. `open` lifts the shackle 3 pt and
// swings it -28 degrees about the foot of its right leg on a spring with a small overshoot,
// with a 1.0 -> 1.12 -> 1.0 bump of the glyph; `scanning` shows a rotating 90-degree arc
// (r 17) once a scan has run 500 ms; `shake()` is the failure nudge. Reduce Motion: a
// crossfade instead of the swing, an opacity pulse instead of the arc, two 4 pt nudges.
import QtQuick
import Tessera.Core

Item {
    id: root

    property bool open: false
    property bool scanning: false
    property color color: Theme.onWallpaper
    // The arc is up (scan ran >= 500 ms without a result).
    readonly property bool arcShown: arc.opacity > 0.01
    readonly property real shakeOffset: shakeX.value
    readonly property real openAmount: openSpring.value

    signal tapped()

    implicitWidth: 22
    implicitHeight: 22

    function shake(): void {
        if (ShellState.reduceMotion) {
            shakeX.snapTo(4)
            nudge.restart()
        } else {
            shakeX.snapTo(8)
            shakeX.animateTo(0, -900)
        }
    }
    Timer { id: nudge; interval: 90; onTriggered: root._nudgeStep() }
    function _nudgeStep(): void {
        if (shakeX.value > 0) {
            shakeX.snapTo(-4)
            nudge.restart()
        } else {
            shakeX.snapTo(0)
        }
    }

    // Closing happens while dark: no animation. Opening springs (or crossfades).
    onOpenChanged: {
        if (!open) {
            openSpring.snapTo(0)
            crossfade.value = 0
            bump.snapTo(1)
            return
        }
        if (ShellState.reduceMotion) {
            openSpring.snapTo(1)
            crossfade.value = 1
        } else {
            openSpring.animateTo(1)
            bump.animateTo(1.12)
            bumpBack.restart()
        }
    }
    Component.onCompleted: if (open) { openSpring.snapTo(1); crossfade.value = 1 }
    SpringValue { id: openSpring; response: 0.40; dampingFraction: 0.62 }
    SpringValue { id: bump; preset: Motion.bouncy; value: 1 }
    Timer { id: bumpBack; interval: 110; onTriggered: bump.animateTo(1) }
    SpringValue { id: shakeX; response: 0.22; dampingFraction: 0.32; epsilon: 0.05 }
    // Reduce Motion: closed -> open glyph crossfade over Motion.fast.
    QtObject {
        id: crossfade
        property real value: 0
        Behavior on value { enabled: ShellState.reduceMotion; NumberAnimation { duration: Motion.fast } }
    }

    // Scan arc: fades in only after 500 ms without a result, out on any result.
    property bool _arcWanted: false
    onScanningChanged: {
        if (scanning) {
            arcDelay.restart()
        } else {
            arcDelay.stop()
            _arcWanted = false
        }
    }
    Timer { id: arcDelay; interval: 500; onTriggered: root._arcWanted = root.scanning }

    Item {
        id: glyph
        width: 22
        height: 22
        x: root.shakeOffset
        scale: bump.value
        // Reduce Motion: the arc becomes a 0.6 <-> 1.0 pulse of the glyph (1.2 s period).
        opacity: 1
        SequentialAnimation on opacity {
            running: ShellState.reduceMotion && root._arcWanted
            loops: Animation.Infinite
            onRunningChanged: if (!running) glyph.opacity = 1
            NumberAnimation { to: 0.6; duration: 600 }
            NumberAnimation { to: 1.0; duration: 600 }
        }

        component Shackle: Canvas {
            property color tint: root.color
            width: 10
            height: 12
            renderTarget: Canvas.Image
            onTintChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const lw = 2.2, r = (width - lw) / 2
                ctx.strokeStyle = tint
                ctx.lineWidth = lw
                ctx.beginPath()
                ctx.moveTo(lw / 2, height)
                ctx.lineTo(lw / 2, r + lw / 2)
                ctx.arc(width / 2, r + lw / 2, r, Math.PI, 0, false)
                ctx.lineTo(width - lw / 2, height)
                ctx.stroke()
            }
        }

        // Closed shackle (only drawn for the Reduce Motion crossfade).
        Shackle {
            x: 6
            y: 2
            opacity: ShellState.reduceMotion ? 1 - crossfade.value : 0
            visible: opacity > 0.01
        }
        // The moving shackle: 3 pt up and -28 degrees about the foot of the right leg.
        Shackle {
            objectName: "lockGlyphShackle"
            x: 6
            y: 2 - 3 * (ShellState.reduceMotion ? 1 : root.openAmount)
            opacity: ShellState.reduceMotion ? crossfade.value : 1
            visible: opacity > 0.01
            transform: Rotation {
                origin.x: 10 - 1.1
                origin.y: 12
                angle: -28 * (ShellState.reduceMotion ? 1 : root.openAmount)
            }
        }
        Rectangle {
            x: 3
            y: 10
            width: 16
            height: 12
            radius: 3
            color: root.color
        }
    }

    Canvas {
        id: arc
        objectName: "lockScanArc"
        width: 2 * 17 + 4
        height: width
        anchors.centerIn: glyph
        renderTarget: Canvas.Image
        opacity: root._arcWanted && !ShellState.reduceMotion ? 0.7 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = root.color
            ctx.lineWidth = 1.5
            ctx.lineCap = "round"
            ctx.beginPath()
            ctx.arc(width / 2, height / 2, 17, -Math.PI / 2, 0, false)
            ctx.stroke()
        }
        // A continuous rotation (300 deg/s), not a movement of position: no spring.
        RotationAnimator on rotation {
            running: arc.visible
            from: 0
            to: 360
            duration: 1200
            loops: Animation.Infinite
        }
    }

    TapHandler {
        objectName: "lockGlyphTap"
        // 44 x 44 pt hit area around the 22 pt glyph.
        margin: 11
        onTapped: root.tapped()
    }
}
