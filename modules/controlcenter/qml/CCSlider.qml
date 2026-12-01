// CCSlider — tall vertical slider (brightness, volume). Drag anywhere on it:
// the fill follows the finger 1:1 relative to where the touch began, grows
// from the bottom, ticks a haptic when it reaches either end.
import QtQuick
import Tessera.Core

Item {
    id: root

    property real value: 0              // 0..1, bound by the owner
    property string icon
    property real glyphSize: Theme.iconSize.tileGlyph
    readonly property bool pressed: drag.active
    readonly property real _h: Math.max(1, height)
    readonly property real _r: Theme.radius.xlarge

    signal moved(real value)

    // Press-to-expand: the whole slider grows and a level readout appears.
    scale: drag.active ? 1.06 : 1
    Behavior on scale { SpringBehavior { preset: Motion.snappy } }

    Rectangle {
        id: track
        objectName: "sliderTrack"
        anchors.fill: parent
        radius: root._r
        color: Theme.tileOff
        border.width: 0.5
        border.color: Qt.rgba(1, 1, 1, 0.14)
    }

    // Fill: flat top, rounded bottom; the top corners round off as it nears full.
    Rectangle {
        id: fill
        objectName: "sliderFill"
        anchors.bottom: parent.bottom
        width: parent.width
        height: root.value * root._h
        color: Theme.tileOn
        bottomLeftRadius: Math.min(root._r, height / 2)
        bottomRightRadius: bottomLeftRadius
        topLeftRadius: Math.max(0, Math.min(root._r, height - (root._h - root._r)))
        topRightRadius: topLeftRadius
    }

    CCGlyph {
        objectName: "sliderIcon"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.spacing.l
        name: root.icon
        size: root.glyphSize
        color: fill.height > Theme.spacing.l + root.glyphSize / 2 ? Qt.rgba(0.3, 0.3, 0.33, 1) : Theme.tileGlyphOff
    }

    ShellText {
        objectName: "sliderReadout"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.spacing.l
        text: Math.round(root.value * 100) + "%"
        font: Theme.caption1
        color: fill.height > root._h - Theme.spacing.xxxl ? Qt.rgba(0.3, 0.3, 0.33, 1) : Theme.onWallpaper
        opacity: drag.active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    property real _start: 0
    property bool _atEnd: false
    property int _detent: 0

    DragHandler {
        id: drag
        target: null
        xAxis.enabled: false
        dragThreshold: 4
        // Nobody may steal a slider drag (the panel's swipe-up-to-close included).
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersAndItems
        onActiveChanged: {
            if (active) {
                root._start = root.value
                root._atEnd = root.value <= 0 || root.value >= 1
                root._detent = Math.round(root.value * 4)
            }
        }
        onActiveTranslationChanged: {
            var v = Motion.clamp(root._start - activeTranslation.y / root._h, 0, 1)
            var end = v <= 0 || v >= 1
            if (end && !root._atEnd)
                Haptics.impact(Haptics.Rigid)
            root._atEnd = end
            var d = Math.round(v * 4)
            if (d !== root._detent && !end)
                Haptics.impact(Haptics.Light)
            root._detent = d
            if (v !== root.value)
                root.moved(v)
        }
    }
}
