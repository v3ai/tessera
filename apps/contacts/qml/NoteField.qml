import QtQuick
import Tessera.Kit

// Multi-line notes editor row of the edit form.
Item {
    id: root
    property string text
    property string placeholder: "Notes"
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: false
    signal edited(string text)

    width: parent ? parent.width : 320
    height: Math.max(KitTheme.rowHeight * 2.4, editor.contentHeight + 2 * KitTheme.spacing.m)

    TextEdit {
        id: editor
        objectName: "noteInput"
        x: KitTheme.margin
        y: KitTheme.spacing.m
        width: parent.width - 2 * KitTheme.margin
        color: KitTheme.label
        font: KitTheme.body
        wrapMode: TextEdit.Wrap
        activeFocusOnTab: true
        selectionColor: KitTheme.accent
        onTextChanged: if (activeFocus) { root.text = text; root.edited(text) }
        Binding { target: editor; property: "text"; value: root.text }
    }
    KitText {
        x: KitTheme.margin
        y: KitTheme.spacing.m
        visible: editor.text === ""
        text: root.placeholder
        color: KitTheme.tertiaryLabel
    }
    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: editor.forceActiveFocus()
    }
}
