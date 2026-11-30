import QtQuick
import Tessera.Kit

// Multi-line notes editor that grows with its text.
Item {
    id: root
    property alias text: edit.text
    property string placeholder
    property real minHeight: 84
    signal edited()

    implicitWidth: 240
    implicitHeight: Math.max(minHeight, edit.contentHeight + 24)

    TextEdit {
        id: edit
        objectName: "input"
        x: 0
        y: 12
        width: parent.width
        height: parent.height - 24
        color: KitTheme.label
        font: KitTheme.body
        wrapMode: TextEdit.Wrap
        selectionColor: KitTheme.accent
        onTextChanged: root.edited()
    }
    KitText {
        y: 12
        visible: edit.text === "" && edit.preeditText === ""
        text: root.placeholder
        color: KitTheme.tertiaryLabel
    }
}
