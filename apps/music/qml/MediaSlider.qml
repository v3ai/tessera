import QtQuick
import Tessera.Kit

// Knob-less media slider (scrubber and volume on the dark Now Playing card): a 7 pt white track that
// grows to 12 pt under the finger. Dragging is relative: touching does not jump to the touch point,
// the value moves by dx / trackWidth x range from where the finger landed. A tap does nothing.
// Haptic tick when the value hits either end.
//   MediaSlider { value: Player.volume; onMoved: (v) => Player.volume = v }
Item {
    id: root
    // Spoken as an adjustable value; increase / decrease step 5 percent and report like a finger.
    Accessible.role: Accessible.Slider
    Accessible.name: accessibleName
    Accessible.description: Math.round(KitMotion.clamp(value, 0, 1) * 100) + "%"
    Accessible.onIncreaseAction: { const v = KitMotion.clamp(value + 0.05, 0, 1); moved(v); released(v) }
    Accessible.onDecreaseAction: { const v = KitMotion.clamp(value - 0.05, 0, 1); moved(v); released(v) }
    property real value: 0                  // 0..1 shown at rest
    property string accessibleName: qsTr("Slider")
    readonly property real shownValue: dragging ? _drag : KitMotion.clamp(value, 0, 1)
    readonly property bool dragging: _active
    readonly property alias track: track
    signal moved(real value)                // while dragging
    signal released(real value)             // the finger let go after a drag

    implicitWidth: 320
    implicitHeight: 44

    property bool _active: false
    property real _drag: 0
    property real _start: 0
    property real _pressX: 0
    property int _end: 0                    // -1 / +1 while resting on an end (haptic once)

    property real _thick: _active ? 12 : 7
    Behavior on _thick { KitSpringBehavior { preset: KitMotion.snappy } }

    Rectangle {
        id: track
        objectName: "sliderTrack"
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root._thick
        radius: height / 2
        color: Qt.rgba(1, 1, 1, root._active ? 0.30 : 0.25)
        Rectangle {
            objectName: "sliderFill"
            width: Math.max(height, track.width * root.shownValue)
            visible: root.shownValue > 0.001
            height: parent.height
            radius: track.radius
            color: "white"
        }
    }

    MouseArea {
        id: area
        objectName: "sliderArea"
        anchors.fill: parent
        preventStealing: true               // the card's dismiss drag never starts on a slider
        onPressed: (m) => {
            root._pressX = m.x
            root._start = KitMotion.clamp(root.value, 0, 1)
            root._drag = root._start
        }
        onPositionChanged: (m) => {
            if (!pressed)
                return
            const dx = m.x - root._pressX
            if (!root._active) {
                if (Math.abs(dx) < 4)
                    return
                root._active = true
            }
            const v = KitMotion.clamp(root._start + dx / Math.max(1, track.width), 0, 1)
            const end = v <= 0 ? -1 : (v >= 1 ? 1 : 0)
            if (end !== 0 && end !== root._end)
                KitHaptics.selection()
            root._end = end
            root._drag = v
            root.moved(v)
        }
        onReleased: {
            if (root._active)
                root.released(root._drag)
            root._active = false
            root._end = 0
        }
        onCanceled: {
            root._active = false
            root._end = 0
        }
    }
}
