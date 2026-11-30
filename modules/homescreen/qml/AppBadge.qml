// AppBadge - the red notification count on a home screen icon.
import QtQuick
import Tessera.Core

Rectangle {
    id: root
    property int count: 0
    readonly property string label: count > 99 ? "99+" : String(count)

    objectName: "appBadge"
    visible: count > 0
    height: 22
    width: Math.max(height, text.implicitWidth + 12)
    radius: height / 2
    color: Theme.red
    border.width: 1.5
    border.color: Qt.rgba(0, 0, 0, 0.12)

    ShellText {
        id: text
        anchors.centerIn: parent
        text: root.label
        color: "#FFFFFF"
        font: Qt.font({ family: Theme.fontFamily, pixelSize: 13, weight: Font.DemiBold })
        elide: Text.ElideNone
    }
}
