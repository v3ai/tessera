import QtQuick
import Tessera.Kit

// A value on the contact card (spec 4.3): a lower-case label line ("mobile", "home") above the
// value; numbers and e-mails in the accent colour. Follows the ListRow contract (isFirst /
// isLast / cornerRadius) so it sits in a ListSection. A plain action row when `label` is empty.
Item {
    id: row
    property string label
    property string value
    property bool accent: false
    property color valueColor: accent ? KitTheme.accent : KitTheme.label
    property bool placeholder: false          // value drawn in tertiaryLabel (empty notes)
    property bool isFirst: false
    property bool isLast: false
    property real cornerRadius: 0
    signal clicked()
    signal longPressed(real x, real y)

    width: parent ? parent.width : KitTheme.screenWidth
    implicitHeight: label === "" ? KitTheme.rowHeight : Math.max(PhoneTokens.fieldMinHeight, col.implicitHeight + 22)
    height: implicitHeight
    Accessible.role: Accessible.Button
    Accessible.name: (label !== "" ? label + ", " : "") + value

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: area.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: area.pressed ? 0 : KitMotion.slow } }
    }
    Column {
        id: col
        x: KitTheme.margin
        width: parent.width - 2 * KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        KitText {
            objectName: "fieldLabel"
            visible: row.label !== ""
            width: parent.width
            text: row.label
            font: KitTheme.subheadline
            color: KitTheme.label
        }
        KitText {
            objectName: "fieldValue"
            width: parent.width
            text: row.value
            font: KitTheme.body
            color: row.placeholder ? KitTheme.tertiaryLabel : row.valueColor
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            maximumLineCount: 12
        }
    }
    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: KitTheme.margin
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    MouseArea {
        id: area
        anchors.fill: parent
        pressAndHoldInterval: 500
        onClicked: row.clicked()
        onPressAndHold: (m) => row.longPressed(m.x, m.y)
    }
}
