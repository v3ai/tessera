// Toggle - on/off switch (51 x 31). Tap or drag the knob.
//   Toggle { checked: true; onToggled: console.log(checked) }
import QtQuick

Item {
    id: root
    property bool checked: false
    property bool enabled: true
    readonly property bool pressed: mouse.pressed
    signal toggled()

    implicitWidth: 51
    implicitHeight: 31
    opacity: enabled ? 1 : 0.4

    // Knob position while dragging (-1 = not dragging).
    property real _drag: -1
    readonly property real _min: 2
    readonly property real _max: width - knob.width - 2

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.checked ? KitTheme.switchOn : KitTheme.fill
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }
    }
    Rectangle {
        id: knob
        objectName: "toggleKnob"
        width: root.pressed ? 33 : 27
        height: 27
        radius: height / 2
        y: 2
        color: "#FFFFFF"
        border.width: KitTheme.hairline
        border.color: Qt.rgba(0, 0, 0, 0.06)
        x: root._drag >= 0 ? root._drag : (root.checked ? root._max : root._min)
        Behavior on x { enabled: root._drag < 0; KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on width { KitSpringBehavior { preset: KitMotion.snappy } }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        property real startX
        property bool moved
        onPressed: (m) => { startX = m.x; moved = false }
        onPositionChanged: (m) => {
            if (Math.abs(m.x - startX) > 4)
                moved = true
            if (moved)
                root._drag = KitMotion.clamp(m.x - knob.width / 2, root._min, root._max)
        }
        onReleased: {
            const want = moved ? (root._drag + knob.width / 2 > root.width / 2) : !root.checked
            root._drag = -1
            if (want !== root.checked) {
                root.checked = want
                KitHaptics.selection()
                root.toggled()
            }
        }
        onCanceled: root._drag = -1
    }
}
