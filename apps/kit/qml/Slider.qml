// Slider - continuous or stepped value picker.
//   Slider { from: 0; to: 100; stepSize: 5; value: 40; onMoved: console.log(value) }
import QtQuick

Item {
    id: root
    property real from: 0
    property real to: 1
    property real value: 0
    property real stepSize: 0            // 0 = continuous
    property color tint: KitTheme.accent
    property bool enabled: true
    readonly property bool pressed: mouse.pressed
    readonly property real position: to > from ? (value - from) / (to - from) : 0
    signal moved()

    implicitWidth: 240
    implicitHeight: 44
    opacity: enabled ? 1 : 0.4

    readonly property real _track: width - thumb.width
    function _snap(v) {
        v = KitMotion.clamp(v, from, to)
        return stepSize > 0 ? from + Math.round((v - from) / stepSize) * stepSize : v
    }

    Rectangle {
        id: groove
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 4
        radius: height / 2
        color: KitTheme.fill
        Rectangle {
            width: thumb.x + thumb.width / 2
            height: parent.height
            radius: height / 2
            color: root.tint
        }
    }
    Rectangle {
        id: thumb
        objectName: "sliderThumb"
        width: 28
        height: 28
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        x: root.position * root._track
        color: "#FFFFFF"
        border.width: KitTheme.hairline
        border.color: Qt.rgba(0, 0, 0, 0.12)
        scale: root.pressed ? 1.08 : 1.0
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        preventStealing: true
        function setFrom(mx) {
            const v = root._snap(root.from + (mx - thumb.width / 2) / Math.max(1, root._track) * (root.to - root.from))
            if (v !== root.value) {
                root.value = v
                if (root.stepSize > 0)
                    KitHaptics.selection()
                root.moved()
            }
        }
        onPressed: (m) => setFrom(m.x)
        onPositionChanged: (m) => { if (pressed) setFrom(m.x) }
    }
}
