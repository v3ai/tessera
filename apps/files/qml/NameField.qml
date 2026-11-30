import QtQuick
import Tessera.Kit

// Single-line text field in a grouped row (the Kit has no text field yet; see core-requests).
Item {
    id: root
    property alias text: input.text
    property string placeholder
    signal accepted()
    function focusAndSelect(selectAll) {
        input.forceActiveFocus()
        if (selectAll)
            input.selectAll()
        else
            input.cursorPosition = input.text.length
    }

    implicitHeight: KitTheme.rowHeight
    implicitWidth: parent ? parent.width : 320

    TextInput {
        id: input
        objectName: "nameInput"
        anchors.verticalCenter: parent.verticalCenter
        x: KitTheme.margin
        width: parent.width - 2 * KitTheme.margin - clear.width
        color: KitTheme.label
        font: KitTheme.body
        selectionColor: KitTheme.accent
        selectedTextColor: "#FFFFFF"
        clip: true
        autoScroll: true
        inputMethodHints: Qt.ImhNoPredictiveText
        EnterKey.type: Qt.EnterKeyDone
        onAccepted: root.accepted()
        KitText {
            visible: input.text === ""
            text: root.placeholder
            color: KitTheme.tertiaryLabel
        }
    }
    Item {
        id: clear
        objectName: "nameClear"
        anchors.right: parent.right
        width: input.text !== "" ? 40 : 0
        height: parent.height
        visible: input.text !== ""
        Rectangle {
            anchors.centerIn: parent
            width: 16
            height: 16
            radius: 8
            color: KitTheme.tertiaryLabel
            KitIcon { anchors.centerIn: parent; name: "xmark"; size: 10; strokeWidth: 3; color: KitTheme.groupedRowBackground }
        }
        MouseArea { anchors.fill: parent; onClicked: { input.text = ""; input.forceActiveFocus() } }
    }
}
