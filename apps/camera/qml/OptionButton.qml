// OptionButton - a 44 x 44 icon button of the top bar; yellow while its option is on.
import QtQuick
import Tessera.Kit

Item {
    id: root
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName !== "" ? accessibleName : label
    Accessible.checked: active
    Accessible.onPressAction: root.clicked()

    property string iconName
    property string iconPath
    property string label                  // small caption next to the glyph ("3s", "A")
    property string accessibleName         // what a screen reader says ("Flash", "Timer")
    property bool active: false
    readonly property bool pressed: touch.pressed
    signal clicked()

    implicitWidth: label !== "" ? 44 + labelText.implicitWidth - 2 : 44
    implicitHeight: 44
    opacity: enabled ? 1 : 0.35
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
    scale: touch.pressed ? 0.88 : 1
    Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

    Row {
        anchors.centerIn: parent
        spacing: 3
        KitIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: root.iconName
            path: root.iconPath
            size: 24
            strokeWidth: 2
            color: root.active ? KitTheme.yellow : "white"
        }
        Text {
            id: labelText
            visible: root.label !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.footnote.pixelSize
            font.weight: Font.DemiBold
            color: root.active ? KitTheme.yellow : "white"
        }
    }

    MouseArea {
        id: touch
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()
    }
}
