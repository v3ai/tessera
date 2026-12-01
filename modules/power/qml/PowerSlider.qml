// PowerSlider - pill track with a knob the finger drags to the end to confirm.
//
// * The knob follows the finger 1:1, relative to where it was grabbed.
// * A selection tick fires when the knob crosses `threshold` (and when it is
//   pulled back below it), so the commit point can be felt blind.
// * Release past the threshold, or a flick that projects to the end, commits:
//   the knob springs to the end and committed() fires. Otherwise it springs back
//   with the release velocity. A touch-down mid-flight catches it.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string text
    property string icon: "system-shutdown-symbolic"
    property color knobColor: Theme.tileOn
    property color glyphColor: Theme.red
    // Where the knob must be released, 0..1 of its travel; disarms below threshold - 0.04.
    property real threshold: 0.9
    // A highlight band sweeps the label (the hint that it slides).
    property bool shimmer: true
    property bool enabled: true
    readonly property real progress: travel > 0 ? Motion.clamp(spring.value / travel, 0, 1) : 0
    readonly property bool dragging: drag.active
    readonly property bool committedState: _committed
    readonly property real travel: Math.max(0, width - knob.width - 2 * inset)
    readonly property alias knobItem: knob

    readonly property real inset: 4
    property bool _committed: false
    property bool _armed: false
    property real _startValue: 0

    signal committed()
    signal cancelled()

    // Jump back to the start (sheet re-opened); not animated.
    function reset() {
        _committed = false
        _armed = false
        spring.snapTo(0)
    }

    implicitHeight: 64
    implicitWidth: 320
    opacity: enabled ? 1 : 0.4

    function _follow() {
        if (!drag.active)
            return
        const dx = drag.centroid.scenePosition.x - drag.centroid.scenePressPosition.x
        spring.snapTo(Motion.clamp(_startValue + dx, 0, travel))
    }

    SpringValue { id: spring; preset: Motion.snappy }

    Rectangle {
        objectName: "sliderTrack"
        anchors.fill: parent
        radius: height / 2
        color: PowerStyle.glass
    }

    // Label centred in the track area right of the knob; fades as the knob moves.
    Item {
        id: labelBox
        objectName: "sliderLabelBox"
        x: root.inset + knob.width
        width: root.width - x - root.inset
        height: root.height
        opacity: Motion.clamp(1 - root.progress * 2.2, 0, 1)
        ShellText {
            id: label
            objectName: "sliderLabel"
            anchors.centerIn: parent
            text: root.text
            font: Theme.title3
            color: Theme.onWallpaper
            opacity: PowerStyle.labelBaseOpacity
        }
        // Shimmer: a bright copy of the label seen through a moving band.
        Item {
            id: band
            objectName: "sliderShimmer"
            visible: root.shimmer && root.visible
            readonly property real bandWidth: PowerStyle.shimmerWidth
            property real phase: 0
            x: label.x - bandWidth + phase * (label.width + bandWidth)
            y: label.y
            width: bandWidth
            height: label.height
            clip: true
            ShellText {
                x: label.x - band.x
                text: root.text
                font: Theme.title3
                color: Theme.onWallpaper
                // brightest in the middle of the band
                opacity: 1
            }
            NumberAnimation on phase {
                running: band.visible && !ShellState.reduceMotion && root.progress < 0.01
                loops: Animation.Infinite
                from: 0; to: 1
                duration: PowerStyle.shimmerPeriodMs
            }
        }
    }

    // White 25 % fill behind the knob as it moves.
    Rectangle {
        objectName: "sliderFill"
        anchors.verticalCenter: parent.verticalCenter
        x: root.inset
        height: knob.height
        width: knob.x + knob.width - root.inset
        radius: height / 2
        color: PowerStyle.fill
        opacity: root.progress > 0 ? 1 : 0
    }

    Rectangle {
        id: knob
        objectName: "sliderKnob"
        width: root.height - 2 * root.inset
        height: width
        radius: width / 2
        y: root.inset
        x: root.inset + spring.value
        color: root.knobColor
        scale: drag.active ? 1.05 : 1.0
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Icon {
            anchors.centerIn: parent
            name: root.icon
            size: PowerStyle.knobGlyph
            color: root.glyphColor
        }
    }

    TapHandler {
        parent: knob
        margin: 8
        enabled: root.enabled && !root._committed
        gesturePolicy: TapHandler.WithinBounds
        onPressedChanged: {
            if (pressed)
                spring.stop()
            else if (!drag.active)
                spring.animateTo(0, 0)
        }
    }

    DragHandler {
        id: drag
        target: null
        parent: knob
        margin: 8
        enabled: root.enabled && !root._committed
        xAxis.enabled: true
        yAxis.enabled: false
        onActiveChanged: {
            if (active) {
                spring.stop()
                root._startValue = spring.value
                root._follow()
                return
            }
            const vx = centroid.velocity.x
            const flick = Motion.project(spring.value, vx) >= root.travel * 1.1 && root.progress > 0.35
            if (root.progress >= root.threshold || flick) {
                root._committed = true
                spring.animateTo(root.travel, vx)
                root.committed()
            } else {
                spring.animateTo(0, vx)
                root._armed = false
                root.cancelled()
            }
        }
        onCentroidChanged: root._follow()
    }

    onProgressChanged: {
        if (!drag.active)
            return
        if (!_armed && progress >= threshold) {
            _armed = true
            Haptics.selection()
        } else if (_armed && progress < threshold - 0.04) {
            _armed = false
            Haptics.selection()
        }
    }
}
