import QtQuick
import Tessera.Kit

// A ListRow look-alike whose colour tile carries one of the app glyphs (ListRow only takes Kit icon
// names): "Playlists", "Artists", ... on the Library page.
Item {
    id: row
    property string title
    property string value
    property string glyph
    property color tint: KitTheme.pink
    property bool isFirst: false
    property bool isLast: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property bool pressed: area.pressed
    signal clicked()

    implicitWidth: parent ? parent.width : 320
    implicitHeight: KitTheme.rowHeight + 2
    width: parent ? parent.width : implicitWidth

    readonly property real textLeft: KitTheme.margin + KitTheme.iconTile + KitTheme.spacing.m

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
    Rectangle {
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: KitTheme.iconTile
        height: KitTheme.iconTile
        radius: 7
        color: row.tint
        Glyph {
            anchors.centerIn: parent
            glyph: row.glyph
            size: 18
            color: "#FFFFFF"
        }
    }
    KitText {
        objectName: "rowTitle"
        x: row.textLeft
        anchors.verticalCenter: parent.verticalCenter
        width: trailingRow.x - x - KitTheme.spacing.s
        text: row.title
    }
    Row {
        id: trailingRow
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - KitTheme.margin
        spacing: KitTheme.spacing.s
        KitText {
            visible: row.value !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            color: KitTheme.secondaryLabel
        }
        KitIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 16
            strokeWidth: 2.6
            color: KitTheme.tertiaryLabel
        }
    }
    Rectangle {
        visible: row.showSeparator
        anchors.bottom: parent.bottom
        x: row.textLeft
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
    }
}
