import QtQuick
import Tessera.Kit

// A text field laid out like a grouped-list row (label on the left, input on the right).
//   FieldRow { label: "Password"; password: true; onTextEdited: (t) => ... }
Item {
    id: row
    property string label
    property string placeholder
    property string text
    property bool password: false
    property bool digits: false
    property bool code: false            // an address or a name: no capitals, no word suggestions
    readonly property alias input: input
    property bool isLast: false          // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    signal textEdited(string text)
    signal accepted()

    width: parent ? parent.width : 320
    height: KitTheme.rowHeight

    function focusField() { input.forceActiveFocus() }

    KitText {
        id: lbl
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        text: row.label
        visible: row.label !== ""
        width: row.label !== "" ? Math.min(implicitWidth, row.width * 0.4) : 0
    }
    TextInput {
        id: input
        objectName: "fieldInput"
        x: lbl.x + lbl.width + (row.label !== "" ? KitTheme.spacing.m : 0)
        width: row.width - x - KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        color: KitTheme.label
        font: KitTheme.body
        selectionColor: KitTheme.accent
        echoMode: row.password ? TextInput.Password : TextInput.Normal
        inputMethodHints: (row.password ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : 0) | (row.digits ? Qt.ImhDigitsOnly : 0)
                          | (row.code ? Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhUrlCharactersOnly : 0)
        clip: true
        horizontalAlignment: row.label !== "" ? TextInput.AlignRight : TextInput.AlignLeft
        onTextEdited: { row.text = text; row.textEdited(text) }
        onAccepted: row.accepted()
        Binding { target: input; property: "text"; value: row.text }
    }
    KitText {
        x: input.x
        width: input.width
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text === ""
        text: row.placeholder
        color: KitTheme.tertiaryLabel
        horizontalAlignment: input.horizontalAlignment
    }
    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: input.forceActiveFocus()
    }
    Rectangle {
        visible: !row.isLast
        x: KitTheme.margin
        width: parent.width - x
        y: parent.height - height
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
