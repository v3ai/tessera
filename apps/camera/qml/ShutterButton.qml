// ShutterButton - big ring + inner disc. The disc shrinks under the finger (spring); in video it is
// red and morphs into a rounded square while recording.
import QtQuick
import Tessera.Kit

Item {
    id: root

    property bool video: false
    property bool recording: false
    property bool counting: false          // timer countdown running: tap cancels
    property bool enabled: true
    readonly property bool pressed: touch.pressed
    signal clicked()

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
        width: root.recording ? small : full
        height: width
        radius: root.recording ? 8 : width / 2
        color: root.video || root.counting ? KitTheme.red : "white"
        scale: touch.pressed ? 0.86 : 1.0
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
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()
    }
}
