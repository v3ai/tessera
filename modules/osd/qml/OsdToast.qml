// OsdToast — small capsule with optional icon and one line of text.
import QtQuick
import Tessera.Core

Item {
    id: root
    property string text: ""
    property string iconName: ""

    implicitHeight: 40
    implicitWidth: row.implicitWidth + Theme.spacing.xl * 2
    width: implicitWidth
    height: implicitHeight

    Material {
        anchors.fill: parent
        kind: "thick"
        radius: root.height / 2
    }
    Rectangle {
        anchors.fill: parent
        radius: root.height / 2
        color: "transparent"
        border.width: 0.5
        border.color: ShellState.darkMode ? Qt.rgba(1, 1, 1, 0.14) : Theme.separator
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.spacing.s
        Icon {
            visible: root.iconName.length > 0
            name: root.iconName
            size: 18
            anchors.verticalCenter: parent.verticalCenter
        }
        ShellText {
            objectName: "osdToastText"
            text: root.text
            font: Theme.subheadline
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
