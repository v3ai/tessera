// RoundButton - the large circular Start / Stop / Lap / Reset button: a filled disc inside a thin ring.
//   RoundButton { text: "Start"; tint: KitTheme.green; onClicked: ... }
import QtQuick
import Tessera.Kit

Item {
    id: root
    Accessible.role: Accessible.Button
    Accessible.name: root.text
    Accessible.onPressAction: root.clicked()
    property string text
    property color tint: KitTheme.green
    property color fillColor: Qt.rgba(tint.r, tint.g, tint.b, KitTheme.dark ? 0.26 : 0.18)
    property color textColor: tint
    readonly property bool pressed: area.pressed
    signal clicked()

    implicitWidth: 84
    implicitHeight: 84
    width: 84
    height: 84
    opacity: enabled ? 1 : 0.4

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 1.5
        border.color: Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.55)
    }
    Rectangle {
        anchors.centerIn: parent
        width: 74
        height: 74
        radius: 37
        color: root.fillColor
        scale: root.pressed ? 0.94 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: root.tint
            opacity: root.pressed ? 0.25 : 0
            Behavior on opacity { NumberAnimation { duration: root.pressed ? 0 : KitMotion.normal } }
        }
        KitText {
            anchors.centerIn: parent
            text: root.text
            font: KitTheme.headline
            color: root.textColor
            elide: Text.ElideNone
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: { KitHaptics.impact(KitHaptics.Light); root.clicked() }
    }
}
