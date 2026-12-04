// PerfOverlay - a small translucent pill under the status bar with the last second of frame
// statistics: fps, frame time median / worst (ms), dropped frames (interval > 1.5 x vsync) and the
// GPU's load and clock ("n/a" where the kernel does not offer them). Developer aid: Settings >
// Developer > Performance Overlay (developer.perfOverlay); shell/Main.qml loads it only while on.
//
// It never takes touches (no handlers, not even hover), and never asks for frames itself: PerfStats
// samples only while the shell renders, twice a second, and shows "idle" when nothing animates. The
// last ten seconds also go to ~/.local/state/tessera/perf.log (see PerfStats).
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "perfOverlay"
    // Measure while on screen; tests and tools may drive `stats` directly instead.
    property bool measuring: visible
    readonly property alias stats: stats
    readonly property string text: format(stats)
    readonly property real pillY: Theme.statusBarHeight + Theme.spacing.xs

    enabled: false          // belt and braces: no input events reach this item or its children
    width: parent ? parent.width : Theme.screenWidth
    height: parent ? parent.height : Theme.screenHeight

    function ms(v: var): var { return v > 0 ? v.toFixed(1) : "-" }
    function format(s: var): var {
        const gpu = (s.gpuLoad >= 0 ? s.gpuLoad + "%" : "n/a") + (s.gpuMHz >= 0 ? " " + s.gpuMHz + " MHz" : "")
        if (s.idle)
            return "idle  ·  GPU " + gpu
        return s.fps + " fps  ·  " + ms(s.medianMs) + " / " + ms(s.worstMs) + " ms  ·  drop " + s.dropped
               + "  ·  GPU " + gpu
    }

    PerfStats {
        id: stats
        window: root.Window.window
        active: root.measuring
    }

    Rectangle {
        id: pill
        objectName: "perfOverlayPill"
        x: (root.width - width) / 2
        y: root.pillY
        width: label.implicitWidth + Theme.spacing.m * 2
        height: label.implicitHeight + Theme.spacing.xs * 2
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.62)
        border.width: 0.5
        border.color: Qt.rgba(1, 1, 1, 0.18)

        Text {
            id: label
            objectName: "perfOverlayText"
            anchors.centerIn: parent
            text: root.text
            color: stats.dropped > 0 && !stats.idle ? Theme.orange : Qt.rgba(1, 1, 1, 1)
            readonly property var style: Theme.textStyle("caption2", { emphasized: true, capped: true }).font
            font.family: style.family
            font.pixelSize: style.pixelSize
            font.weight: style.weight
            font.features: Theme.tabularFeatures
        }
    }
}
