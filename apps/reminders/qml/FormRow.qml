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
    property bool shown: true             // false: hidden and zero height
    property bool showSeparator: !isLast
    default property alias content: holder.data

    visible: shown
    width: parent ? parent.width : 320
    // A hidden row takes no space: ListSection sizes its card from the children's bounding
    // rect, which still counts invisible children.
    implicitHeight: holder.childrenRect.height + holder.childrenRect.y
    height: shown ? implicitHeight : 0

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
