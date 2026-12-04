// VeraOrb: Vera's listening indicator. A soft core with three drifting colour lobes and a halo that
// swell with the microphone level (springs). Idle/thinking/reply shrink and change the pace of the
// drift. With Reduce Motion it is a still orb that only brightens with the state.
// Original artwork: circles and opacity layers only, no image assets.
import QtQuick
import Tessera.Core

Item {
    id: orb
    objectName: "veraOrb"

    // "listening" | "thinking" | "reply" | "error" | "idle"
    property string phase: "idle"
    property real level: 0               // 0..1 microphone level
    readonly property bool animated: !ShellState.reduceMotion && phase !== "idle"
    readonly property real coreSize: VeraTokens.orbCore
    // Spring-driven state, exposed for tests and screenshots.
    readonly property real swell: swellSpring.value
    readonly property real size: sizeSpring.value
    readonly property real drift: driftTime

    implicitWidth: VeraTokens.orbSize
    implicitHeight: VeraTokens.orbSize

    // Lobe colours: the accent first, then neighbours of it.
    readonly property color colorA: phase === "error" ? Theme.red : Theme.accent
    readonly property color colorB: phase === "error" ? Theme.orange : Theme.indigo
    readonly property color colorC: phase === "error" ? Theme.yellow : Theme.teal

    SpringValue { id: swellSpring; preset: Motion.snappy }
    SpringValue { id: sizeSpring; preset: Motion.bouncy; Component.onCompleted: snapTo(orb._sizeTarget) }
    readonly property real _sizeTarget: phase === "listening" ? 1.0 : phase === "thinking" ? 0.9 : phase === "idle" ? 0.0 : 0.62
    on_SizeTargetChanged: ShellState.reduceMotion ? sizeSpring.snapTo(_sizeTarget) : sizeSpring.animateTo(_sizeTarget)
    onLevelChanged: {
        const t = ShellState.reduceMotion ? 0 : Motion.clamp(level, 0, 1)
        swellSpring.animateTo(t)
    }

    // Slow continuous drift: a clock, not a transition, so a FrameAnimation is the right tool.
    property real driftTime: 0
    readonly property real _pace: phase === "thinking" ? 2.4 : phase === "listening" ? 1.0 : 0.5
    FrameAnimation {
        running: orb.animated && orb.visible
        onTriggered: orb.driftTime += frameTime * orb._pace
    }

    // halo: concentric rings fake a radial glow without shaders
    Repeater {
        model: 6
        Rectangle {
            required property int index
            readonly property real k: index / 5
            anchors.centerIn: parent
            width: orb.coreSize * orb.size * (1.5 + 1.1 * k * (1 + 0.55 * orb.swell))
            height: width
            radius: width / 2
            color: orb.colorA
            opacity: (0.10 - 0.012 * index) * (0.7 + 0.6 * orb.swell) * orb.size
            visible: opacity > 0.002
        }
    }

    // lobes
    Repeater {
        model: [{ c: orb.colorA, a: 0.0, r: 1.0, s: 1.00 }, { c: orb.colorB, a: 2.1, r: 0.85, s: -0.8 }, { c: orb.colorC, a: 4.2, r: 1.1, s: 0.6 }]
        Rectangle {
            required property var modelData
            readonly property real ang: modelData.a + orb.drift * modelData.s * 1.6
            readonly property real orbit: (5 + 13 * orb.swell) * modelData.r * orb.size
            width: orb.coreSize * 0.78 * orb.size
            height: width
            radius: width / 2
            color: modelData.c
            opacity: 0.55 + 0.25 * orb.swell
            x: orb.width / 2 - width / 2 + Math.cos(ang) * orbit
            y: orb.height / 2 - height / 2 + Math.sin(ang) * orbit
            visible: orb.size > 0.01
        }
    }

    // core
    Rectangle {
        anchors.centerIn: parent
        width: orb.coreSize * 0.62 * orb.size * (1 + 0.18 * orb.swell)
        height: width
        radius: width / 2
        color: Theme.onWallpaper
        opacity: 0.92
        visible: orb.size > 0.01
    }
}
