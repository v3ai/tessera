import QtQuick
import Tessera.Kit

// Ask for a short name (new / rename playlist).
//   NameSheet { id: ask; anchors.fill: parent; title: "New Playlist"; onAccepted: (name) => ... }
//   ask.open("")
Sheet {
    id: sheet
    property string confirmText: "Save"
    property string placeholder: "Name"
    readonly property alias text: field.text
    signal accepted(string name)

    detents: ["large"]
    leading: NavButton {
        objectName: "nameCancel"
        text: "Cancel"
        onClicked: sheet.dismiss()
    }
    trailing: NavButton {
        objectName: "nameConfirm"
        text: sheet.confirmText
        bold: true
        enabled: field.text.trim() !== ""
        onClicked: sheet.commit()
    }

    function open(initial) {
        field.text = initial ?? ""
        present("large")
        focusTimer.restart()
    }
    function commit() {
        const n = field.text.trim()
        if (n === "")
            return
        sheet.dismiss()
        sheet.accepted(n)
    }
    onDismissed: field.focus = false

    Timer {
        id: focusTimer
        interval: 350
        onTriggered: field.forceActiveFocus()
    }

    Rectangle {
        x: KitTheme.insetMargin
        y: KitTheme.spacing.m
        width: parent.width - 2 * KitTheme.insetMargin
        height: 48
        radius: KitTheme.radius.medium + 2
        color: KitTheme.groupedRowBackground

        TextInput {
            id: field
            objectName: "nameField"
            anchors.fill: parent
            anchors.leftMargin: KitTheme.margin
            anchors.rightMargin: 40
            verticalAlignment: TextInput.AlignVCenter
            font: KitTheme.body
            color: KitTheme.label
            selectionColor: KitTheme.accent
            clip: true
            inputMethodHints: Qt.ImhNoPredictiveText
            onAccepted: sheet.commit()
            KitText {
                visible: field.text === "" && !field.activeFocus
                text: sheet.placeholder
                color: KitTheme.tertiaryLabel
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        // clear button
        Item {
            visible: field.text !== ""
            anchors.right: parent.right
            width: 44
            height: parent.height
            KitIcon {
                anchors.centerIn: parent
                name: "xmark"
                size: 14
                color: KitTheme.tertiaryLabel
            }
            MouseArea {
                anchors.fill: parent
                onClicked: field.text = ""
            }
        }
    }
}
