import QtQuick
import Tessera.Kit

// The name label of a cell or row turned into a text field. The base name is selected (not the
// extension); Return or tapping elsewhere commits, Escape reverts. A refused name shakes the field
// (3 oscillations, 0.3 s) and shows `error` underneath ("renameError").
//   InlineRename { name: "Report.txt"; onCommitted: (text) => ...; onCancelled: ... }
Item {
    id: root
    property string name
    property string error: ""
    property bool centered: false
    signal committed(string text)
    signal cancelled()
    signal edited()                         // the owner clears `error`

    function shake() { shaker.restart() }
    function focusField() {
        input.forceActiveFocus()
        const dot = root.name.lastIndexOf(".")
        input.select(0, dot > 0 ? dot : root.name.length)
    }
    property bool _done: false
    function _commit() {
        if (_done)
            return
        committed(input.text)
    }

    implicitHeight: field.height + (error !== "" ? caption.implicitHeight + 2 : 0)
    Component.onCompleted: Qt.callLater(focusField)

    Rectangle {
        id: field
        objectName: "renameField"
        width: parent.width
        height: input.implicitHeight + 8
        radius: 6
        color: KitTheme.groupedRowBackground
        border.width: 1.5
        border.color: root.error !== "" ? KitTheme.red : KitTheme.accent
        transform: Translate { id: offset }
        TextInput {
            id: input
            objectName: "renameInput"
            x: 6
            width: parent.width - 12
            anchors.verticalCenter: parent.verticalCenter
            text: root.name
            color: KitTheme.label
            font: root.centered ? KitTheme.caption1 : KitTheme.body
            horizontalAlignment: root.centered ? TextInput.AlignHCenter : TextInput.AlignLeft
            selectionColor: KitTheme.accent
            clip: true
            onTextEdited: root.edited()
            onAccepted: root._commit()
            // Tapping elsewhere commits (not when the field goes away with its row).
            onActiveFocusChanged: if (!activeFocus && root.visible && root.enabled) root._commit()
            Keys.onEscapePressed: { root._done = true; root.cancelled() }
        }
    }
    KitText {
        id: caption
        objectName: "renameError"
        visible: root.error !== ""
        y: field.height + 2
        width: parent.width
        text: root.error
        font: KitTheme.caption1
        color: KitTheme.red
        wrapMode: Text.Wrap
        horizontalAlignment: root.centered ? Text.AlignHCenter : Text.AlignLeft
    }
    // Shake: three damped oscillations over 0.3 s (a fixed feedback pattern, not a transition).
    SequentialAnimation {
        id: shaker
        NumberAnimation { target: offset; property: "x"; to: 8; duration: 38 }
        NumberAnimation { target: offset; property: "x"; to: -8; duration: 50 }
        NumberAnimation { target: offset; property: "x"; to: 6; duration: 50 }
        NumberAnimation { target: offset; property: "x"; to: -5; duration: 50 }
        NumberAnimation { target: offset; property: "x"; to: 3; duration: 50 }
        NumberAnimation { target: offset; property: "x"; to: 0; duration: 62 }
    }
}
