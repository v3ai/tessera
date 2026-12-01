// FieldRow - text entry row for grouped lists (single line, or multi-line notes).
import QtQuick
import Tessera.Kit

Item {
    id: row
    readonly property color onAccent: Qt.rgba(1, 1, 1, 1) // no KitTheme token yet
    property alias text: edit.text
    property string placeholder
    property bool multiline: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    property alias input: edit
    signal accepted()

    implicitWidth: parent ? parent.width : 320
    width: implicitWidth
    implicitHeight: multiline ? Math.max(96, edit.contentHeight + 24) : KitTheme.rowHeight
    height: implicitHeight

    TextEdit {
        id: edit
        objectName: "fieldInput"
        x: KitTheme.margin
        y: row.multiline ? 12 : (row.height - height) / 2
        width: row.width - 2 * KitTheme.margin
        height: row.multiline ? Math.max(72, contentHeight) : contentHeight
        color: KitTheme.label
        selectionColor: KitTheme.accent
        selectedTextColor: onAccent
        font: KitTheme.body
        wrapMode: row.multiline ? TextEdit.Wrap : TextEdit.NoWrap
        clip: true
        inputMethodHints: row.multiline ? Qt.ImhNone : Qt.ImhNoPredictiveText
        Keys.onReturnPressed: (e) => {
            if (row.multiline)
                e.accepted = false
            else {
                row.accepted()
                focus = false
            }
        }
    }
    KitText {
        x: edit.x
        y: edit.y
        visible: edit.text === "" && !edit.preeditText
        text: row.placeholder
        color: KitTheme.tertiaryLabel
    }
    Rectangle {
        visible: row.showSeparator
        x: KitTheme.margin
        width: parent.width - x
        y: parent.height - height
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
