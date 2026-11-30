// PillLabel - the centred "lock + domain" (or placeholder) content of the address pill.
// Used for the current tab and for the neighbours that peek in while swiping.
import QtQuick
import Tessera.Kit

Item {
    id: root
    property string host
    property bool secure: false
    property string placeholder: "Search or enter website"
    property string iconName: ""            // overrides the lock (e.g. "plus" for "New Tab")
    property real collapse: 0
    property bool onDark: false
    property color textColor: onDark ? "#FFFFFF" : KitTheme.label

    implicitHeight: 24
    implicitWidth: row.implicitWidth

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5
        KitIcon {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.iconName !== "" || (root.host !== "" && root.secure) || root.host === ""
            name: root.iconName !== "" ? root.iconName : (root.host === "" ? "search" : "lock")
            size: root.host === "" ? 15 : 12 - root.collapse * 2
            strokeWidth: 2.4
            color: root.onDark ? Qt.rgba(1, 1, 1, 0.65) : KitTheme.secondaryLabel
        }
        KitText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width - 80)
            text: root.host !== "" ? root.host : root.placeholder
            font.family: KitTheme.fontFamily
            font.pixelSize: 16 - root.collapse * 3
            font.weight: root.host !== "" ? Font.Medium : Font.Normal
            color: root.host !== "" ? root.textColor : (root.onDark ? Qt.rgba(1, 1, 1, 0.65) : KitTheme.secondaryLabel)
            elide: Text.ElideMiddle
        }
    }
}
