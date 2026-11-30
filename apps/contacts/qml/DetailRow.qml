import QtQuick
import Tessera.Kit

// A labelled value in the contact detail card: small label over the value.
Item {
    id: row
    property string label
    property string value
    property bool actionable: false         // value in the accent colour, taps do something
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    width: parent ? parent.width : 320
    implicitHeight: Math.max(KitTheme.rowHeight + 8, col.implicitHeight + 2 * KitTheme.spacing.m)
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row.pressed ? 0 : KitMotion.normal } }
    }
    Column {
        id: col
        x: KitTheme.margin
        width: parent.width - 2 * KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        KitText {
            objectName: "detailLabel"
            width: parent.width
            text: row.label
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
        KitText {
            objectName: "detailValue"
            width: parent.width
            text: row.value
            color: row.actionable ? KitTheme.accent : KitTheme.label
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }
    Rectangle {
        visible: row.showSeparator
        anchors.bottom: parent.bottom
        x: KitTheme.margin
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: row.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }
}
