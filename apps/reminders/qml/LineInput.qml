import QtQuick
import Tessera.Kit

// Single-line text field in the Kit style (placeholder, no frame).
Item {
    id: root
    property alias text: input.text
    property string placeholder
    property alias input: input
    property color color: KitTheme.label
    property int enterKey: Qt.EnterKeyDone
    signal accepted()
    signal edited()
    function forceActive() { input.forceActiveFocus() }

    implicitWidth: 240
    implicitHeight: 44

    TextInput {
        id: input
        objectName: "input"
        anchors.fill: parent
        verticalAlignment: TextInput.AlignVCenter
        color: root.color
        font: KitTheme.body
        selectionColor: KitTheme.accent
        clip: true
        EnterKey.type: root.enterKey
        onAccepted: root.accepted()
        onTextEdited: root.edited()
    }
    KitText {
        anchors.fill: parent
        verticalAlignment: Text.AlignVCenter
        visible: input.text === "" && input.preeditText === ""
        text: root.placeholder
        color: KitTheme.tertiaryLabel
    }
}
