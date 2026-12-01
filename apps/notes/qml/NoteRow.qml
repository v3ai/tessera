import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// One note in the list: title, then date and the first line of the body.
// Works inside SwipeRow / GroupedListView (isFirst, isLast, cornerRadius are set from outside).
Item {
    id: row
    property string title
    property string dateText
    property string snippet
    property bool pinned: false
    property string folderName
    property bool showFolder: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    implicitWidth: parent ? parent.width : 320
    width: parent ? parent.width : implicitWidth
    implicitHeight: 12 + titleText.height + 2 + detailRow.height + (showFolder ? folderRow.height + 2 : 0) + 12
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
        x: KitTheme.margin
        y: 12
        width: parent.width - 2 * KitTheme.margin
        spacing: 2
        KitText {
            id: titleText
            objectName: "noteTitle"
            width: parent.width - (row.pinned ? 20 : 0)
            text: row.title
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.headline.pixelSize
            font.weight: Font.DemiBold
            KitIcon {
                visible: row.pinned
                objectName: "pinGlyph"
                x: Math.min(parent.contentWidth, parent.width) + 6
                anchors.verticalCenter: parent.verticalCenter
                size: 14
                strokeWidth: 2.2
                color: NotesTheme.tint
                path: "M12 17v5 M8 3h8l-1 7 3 4H6l3-4z"
            }
        }
        Row {
            id: detailRow
            width: parent.width
            spacing: KitTheme.spacing.s
            KitText {
                id: dateLabel
                objectName: "noteDate"
                text: row.dateText
                font: KitTheme.subheadline
                elide: Text.ElideNone
            }
            KitText {
                objectName: "noteSnippet"
                width: parent.width - dateLabel.width - parent.spacing
                text: row.snippet !== "" ? row.snippet : "No additional text"
                font: KitTheme.subheadline
                color: KitTheme.secondaryLabel
            }
        }
        Row {
            id: folderRow
            visible: row.showFolder
            height: visible ? implicitHeight : 0
            spacing: 5
            KitIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: "folder"
                size: 13
                strokeWidth: 2
                color: KitTheme.secondaryLabel
            }
            KitText {
                text: row.folderName
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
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
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }
}
