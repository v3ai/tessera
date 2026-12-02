// ShutterButton - big ring + inner disc. The disc shrinks under the finger (spring); in video it is
// red and morphs into a rounded square while recording. With `holdEnabled`, a press held for
// `holdMs` starts a hold (holdStarted, then holdMoved(dx) while the finger moves and holdReleased);
// a shorter press is a click, fired on release.
import QtQuick
import Tessera.Kit

Item {
    id: root
    Accessible.role: Accessible.Button
    Accessible.name: counting ? qsTr("Cancel timer") : (recording ? qsTr("Stop recording") : (video ? qsTr("Record video") : qsTr("Take photo")))
    Accessible.onPressAction: root.clicked()

    property bool video: false
    property bool recording: false
    property bool counting: false          // timer countdown running: tap cancels
    property bool holdEnabled: false       // Photo mode: a long press records
    property bool holding: false           // set by the owner while a hold records (red 54 pt disc)
    property int holdMs: 350
    readonly property bool pressed: touch.pressed
    signal clicked()
    signal holdStarted()
    signal holdMoved(real dx)
    signal holdReleased()

    implicitWidth: 76
    implicitHeight: 76
    opacity: enabled ? 1 : 0.4
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    Rectangle {
        id: ring
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 4
        border.color: "white"
    }

    Rectangle {
        id: disc
        objectName: "shutterDisc"
        anchors.centerIn: parent
        readonly property real full: root.width - 14
        readonly property real small: 30
        width: root.recording ? small : (root.holding ? 54 : full)
        height: width
        radius: root.recording ? 8 : width / 2
        color: root.video || root.counting || root.holding ? KitTheme.red : "white"
        scale: touch.pressed && !root.holding ? 0.86 : 1.0
        Behavior on width { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on radius { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }
    }

    // The ring breathes with the press as well.
    scale: touch.pressed ? 0.96 : 1.0
    Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

    MouseArea {
        id: touch
        objectName: "shutterTouch"
        anchors.fill: parent
        anchors.margins: -8
        enabled: root.enabled
        // While a hold records, the finger may slide to the lock target: keep the grab.
        preventStealing: true
        property bool held: false
        property real startX: 0
        onPressed: (m) => {
            held = false
            startX = mapToItem(root, m.x, m.y).x
            if (root.holdEnabled)
                holdTimer.restart()
        }
        onPositionChanged: (m) => {
            if (held)
                root.holdMoved(mapToItem(root, m.x, m.y).x - startX)
        }
        onReleased: {
            holdTimer.stop()
            if (held) {
                held = false
                root.holdReleased()
            } else {
                root.clicked()
            }
        }
        onCanceled: {
            holdTimer.stop()
            if (held) {
                held = false
                root.holdReleased()
            }
        }
        Timer {
            id: holdTimer
            interval: root.holdMs
            onTriggered: {
                if (!touch.pressed || !root.holdEnabled)
                    return
                touch.held = true
                root.holdStarted()
            }
        }
    }
}
