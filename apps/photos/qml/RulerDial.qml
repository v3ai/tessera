// RulerDial - the editor's value ruler: ticks every 5 units (long every 25) under a fixed centre
// needle. Drag horizontally: the ruler follows the finger 1:1 (1 unit per `ptPerUnit` pt, dragging
// left raises the value); a fast release keeps gliding and settles with a spring. Haptic when
// passing 0 and at the ends.
//   RulerDial { from: -100; to: 100; value: 0; onMoved: (v) => ... }
import QtQuick
import Tessera.Kit

Item {
    id: root
    property real from: -100
    property real to: 100
    property real value: 0
    property real ptPerUnit: 2.4
    readonly property bool dragging: drag.active || glide.running
    signal moved(real value)
    signal released()

    implicitHeight: 36
    clip: true

    function _set(v, fromGlide) {
        const c = Math.round(KitMotion.clamp(v, from, to))
        if (c === Math.round(value))
            return
        const before = Math.round(value)
        // haptics: crossing (or landing on) 0, reaching an end
        if ((before < 0 && c >= 0) || (before > 0 && c <= 0) || c === from || c === to)
            KitHaptics.selection()
        moved(c)
        if (fromGlide && (c === from || c === to))
            glide.stop()
    }

    // Ruler strip: x of the value `v` is width / 2 + (v - value) * ptPerUnit.
    Repeater {
        model: Math.floor((root.to - root.from) / 5) + 1
        delegate: Rectangle {
            required property int index
            readonly property real v: root.from + index * 5
            readonly property bool major: Math.round(v) % 25 === 0
            x: root.width / 2 + (v - root.value) * root.ptPerUnit - width / 2
            y: (root.height - height) / 2
            width: major ? 1.5 : 1
            height: major ? 20 : 11
            radius: width / 2
            color: v === 0 ? "white" : Qt.rgba(1, 1, 1, major ? 0.6 : 0.35)
            visible: x > -4 && x < root.width + 4
        }
    }
    // edge fades
    Rectangle {
        width: 48
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "black" }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        x: parent.width - width
        width: 48
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: "black" }
        }
    }
    // needle
    Rectangle {
        objectName: "dialNeedle"
        x: (root.width - width) / 2
        width: 2
        height: root.height
        radius: 1
        color: KitTheme.yellow
    }

    KitSpring {
        id: glide
        preset: KitMotion.smooth
        epsilon: 0.05
        onValueChanged: if (running) root._set(value, true)
    }
    DragHandler {
        id: drag
        objectName: "dialDrag"
        target: null
        yAxis.enabled: false
        property real start: 0
        // Velocity from wall-clock samples (event timestamps of synthetic input are unreliable).
        property real lastX: 0
        property real lastT: 0
        property real vx: 0
        onActiveChanged: {
            if (active) {
                glide.stop()
                start = root.value
                lastX = 0
                lastT = Date.now()
                vx = 0
                return
            }
            // A slow release (or one that rested) stays where it is; a flick glides on.
            const v = Date.now() - lastT > 100 ? 0 : vx
            if (Math.abs(v) > 300) {
                const extra = KitMotion.project(0, v, 0.996)
                glide.snapTo(root.value)
                glide.animateTo(KitMotion.clamp(Math.round(root.value - extra / root.ptPerUnit), root.from, root.to),
                                -v / root.ptPerUnit)
            }
            root.released()
        }
        onTranslationChanged: {
            if (!active)
                return
            const now = Date.now(), dt = now - lastT
            if (dt > 0) {
                vx = vx * 0.4 + 0.6 * (translation.x - lastX) / dt * 1000
                lastX = translation.x
                lastT = now
            }
            root._set(start - translation.x / root.ptPerUnit, false)
        }
    }
}
