import QtQuick
import Tessera.Kit

// A list row with an optional coloured title (missed calls), a second line with a small glyph,
// a value and an info button. Follows the ListRow contract (isFirst / isLast / cornerRadius), so
// it works inside GroupedListView, ListSection and SwipeActions.
Item {
    id: row
    property string title
    property color titleColor: KitTheme.label
    property string subtitle
    property string subtitleGlyph            // SVG path drawn before the subtitle
    property string value
    property bool showInfo: false
    property bool selectable: true
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property real leadingWidth: 0            // space for `leading` content (avatar, ...)
    readonly property bool pressed: area.pressed && selectable
    default property alias leading: leadingSlot.data
    signal clicked()
    signal infoClicked()
    signal longPressed(real x, real y)

    implicitWidth: parent ? parent.width : 320
    implicitHeight: Math.max(KitTheme.rowHeight, textCol.implicitHeight + 2 * 10)
    width: parent ? parent.width : implicitWidth

    readonly property real textLeft: KitTheme.margin + (leadingWidth > 0 ? leadingWidth + KitTheme.spacing.m : 0)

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

    Item {
        id: leadingSlot
        x: KitTheme.margin
        width: row.leadingWidth
        height: parent.height
    }

    Column {
        id: textCol
        x: row.textLeft
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, trailingRow.x - x - KitTheme.spacing.s)
        spacing: 1
        KitText {
            objectName: "rowTitle"
            width: parent.width
            text: row.title
            color: row.titleColor
        }
        Row {
            visible: row.subtitle !== ""
            spacing: 4
            KitIcon {
                visible: row.subtitleGlyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                path: row.subtitleGlyph
                size: 13
                strokeWidth: 2.4
                color: KitTheme.secondaryLabel
            }
            KitText {
                objectName: "rowSubtitle"
                text: row.subtitle
                font: KitTheme.subheadline
                color: KitTheme.secondaryLabel
                width: Math.min(implicitWidth, textCol.width - (row.subtitleGlyph !== "" ? 17 : 0))
            }
        }
    }

    Row {
        id: trailingRow
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - (row.showInfo ? 0 : KitTheme.margin)
        spacing: 0
        KitText {
            objectName: "rowValue"
            visible: row.value !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            font: KitTheme.subheadline
            color: KitTheme.secondaryLabel
            width: Math.min(implicitWidth, row.width * 0.4)
        }
        Item {
            id: infoButton
            objectName: "infoButton"
            visible: row.showInfo
            width: row.showInfo ? 48 : 0
            height: 44
            anchors.verticalCenter: parent.verticalCenter
            KitIcon {
                anchors.centerIn: parent
                name: "info"
                size: 22
                color: KitTheme.accent
                opacity: infoArea.pressed ? 0.4 : 1
            }
            MouseArea {
                id: infoArea
                anchors.fill: parent
                onClicked: row.infoClicked()
                onDoubleClicked: row.infoClicked()
            }
        }
    }

    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: row.textLeft
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.rightMargin: row.showInfo ? 48 : 0
        enabled: row.selectable
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }
}
