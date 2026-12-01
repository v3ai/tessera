import QtQuick
import Tessera.Kit

// A ListSection row that hosts arbitrary content (text fields, pickers). The content
// sets its own height; `inset` is the side padding.
Item {
    id: row
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property real inset: KitTheme.margin
    property bool showSeparator: !isLast
    default property alias content: holder.data

    width: parent ? parent.width : 320
    height: holder.childrenRect.height + holder.childrenRect.y

    Item {
        id: holder
        x: row.inset
        width: parent.width - 2 * row.inset
    }
    Rectangle {
        visible: row.showSeparator
        anchors.bottom: parent.bottom
        x: row.inset
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
