import QtQuick
import Tessera.Kit

// A labelled value of the contact card (spec 4.3): lower-case label line over the value.
// Phone numbers and emails are `actionable` (accent); other values use the label colour.
Item {
    id: row
    property string label
    property string value
    property string placeholder            // shown (tertiary) when value is empty; "" hides the row
    property bool actionable: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    width: parent ? parent.width : 320
    implicitHeight: Math.max(ContactsTokens.valueRowMinHeight, col.implicitHeight + 2 * ContactsTokens.valueRowPadding)
    height: implicitHeight
    Accessible.role: actionable ? Accessible.Button : Accessible.StaticText
    Accessible.name: label + ", " + (value !== "" ? value : placeholder)

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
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
            font: KitTheme.subheadline
            color: KitTheme.label
        }
        KitText {
            objectName: "detailValue"
            width: parent.width
            text: row.value !== "" ? row.value : row.placeholder
            color: row.value === "" ? KitTheme.tertiaryLabel : (row.actionable ? KitTheme.accent : KitTheme.label)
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
