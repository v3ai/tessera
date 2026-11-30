// Badge - count capsule (or a plain dot with `dot: true`). Hidden at 0 unless showZero.
//   Badge { count: 12 }   Badge { dot: true }
import QtQuick

Item {
    id: root
    property int count: 0
    property bool dot: false
    property bool showZero: false
    property color tint: KitTheme.red
    readonly property string label: count > 99 ? "99+" : String(count)
    visible: dot || count > 0 || showZero
    implicitWidth: dot ? 10 : Math.max(18, text.implicitWidth + 12)
    implicitHeight: dot ? 10 : 18

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.tint
    }
    KitText {
        id: text
        anchors.centerIn: parent
        visible: !root.dot
        text: root.label
        color: "#FFFFFF"
        font.family: KitTheme.fontFamily
        font.pixelSize: 12
        font.weight: Font.DemiBold
    }
}
