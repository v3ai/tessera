// SlideToAnswer - a pill track with a knob the finger drags to the end to confirm.
//
//   SlideToAnswer { text: qsTr("slide to answer"); onCommitted: Telephony.accept() }
//
// * The knob follows the finger 1:1 (relative to where it was grabbed).
// * A haptic impact fires when the knob crosses `threshold` (and a light tick when
//   it is pulled back below it), so the commit point can be felt blind.
// * Release past the threshold (or a decisive flick towards the end) commits:
//   the knob springs to the end and `committed()` fires. Otherwise it springs back
//   with the finger's release velocity. Touching the knob mid-flight stops the
//   spring where it is (interruptible).
import QtQuick
import Tessera.Core

Item {
    id: root

    property string text: qsTr("slide to answer")
    property string icon: "call-start-symbolic"
    property color knobColor: Theme.green
    // Where the knob must be released, 0..1 of its travel.
    property real threshold: 0.8
    // 0..1 position of the knob, live.
    readonly property real progress: travel > 0 ? Motion.clamp(spring.value / travel, 0, 1) : 0
    readonly property bool dragging: drag.active
    readonly property bool committedState: _committed
    readonly property real travel: Math.max(0, width - knob.width - 2 * inset)

    property real inset: 4
    property bool _committed: false
    property bool _armed: false   // knob is beyond the threshold (haptic edge detection)
    property real _startValue: 0

    signal committed()
    signal cancelled()

    function _follow(): void {
        if (!drag.active)
            return
        const dx = drag.centroid.scenePosition.x - drag.centroid.scenePressPosition.x
        spring.snapTo(Motion.clamp(_startValue + dx, 0, travel))
    }

    // Put the knob back at the start (a new call starts ringing; the view is not
    // showing at that moment, so this is a jump, not an animation).
    function reset(): void {
        _committed = false
        _armed = false
        spring.snapTo(0)
    }

    // The answer did not go through: the knob returns by itself.
    function springBack(): void {
        _committed = false
        _armed = false
        spring.animateTo(0, 0)
    }

    implicitHeight: CallStyle.sliderHeight
    implicitWidth: 320
    opacity: enabled ? 1 : 0.4

    SpringValue { id: spring; preset: Motion.snappy }

    Rectangle {
        id: track
        objectName: "slideTrack"
        anchors.fill: parent
        radius: height / 2
        color: Theme.tileOff
    }

    ShellText {
        objectName: "slideLabel"
        anchors.centerIn: track
        anchors.horizontalCenterOffset: (knob.width + root.inset) / 2
        text: root.text
        font: Theme.title3
        color: Theme.onWallpaper
        // Fades as the knob covers it, like a hint that is being consumed.
        opacity: Motion.clamp(1 - root.progress * 2.2, 0, 1)
    }

    // Fill that trails the knob.
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: root.inset
        height: knob.height
        width: knob.x + knob.width - root.inset
        radius: height / 2
        color: root.knobColor
        opacity: 0.25 * root.progress
    }

    Rectangle {
        id: knob
        objectName: "slideKnob"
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
            size: Theme.iconSize.medium
            color: CallStyle.glyphOnTint
        }
    }

    // Touch-down alone already catches a knob that is still springing back.
    TapHandler {
        parent: knob
        margin: 8
        enabled: root.enabled && !root._committed
        gesturePolicy: TapHandler.WithinBounds
        onPressedChanged: {
            if (pressed)
                spring.stop()
            else if (!drag.active)
                spring.animateTo(0, 0)   // let go without dragging: carry on back
        }
    }

    DragHandler {
        id: drag
        target: null
        enabled: root.enabled && !root._committed
        // Grab only from the knob (with a thumb-sized margin), not the whole track.
        parent: knob
        margin: 8
        xAxis.enabled: true
        yAxis.enabled: false
        onActiveChanged: {
            if (active) {
                spring.stop()                    // interrupt a running snap-back
                root._startValue = spring.value
                root._follow()                   // the activating move counts too: 1:1
                return
            }
            // Released.
            const vx = centroid.velocity.x
            const flick = Motion.project(spring.value, vx, 0.998) >= root.travel * 1.1 && root.progress > 0.35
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
            Haptics.impact(Haptics.Medium)
        } else if (_armed && progress < threshold - 0.04) {
            _armed = false
            Haptics.selection()
        }
    }
}
