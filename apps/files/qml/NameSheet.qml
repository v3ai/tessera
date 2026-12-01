import QtQuick
import Tessera.Kit

// Sheet with one text field: rename an item or name a new folder.
Sheet {
    id: sheet
    objectName: "nameSheet"
    detents: ["medium"]
    mediumFraction: 0.42
    property string actionText: "Done"
    property string footerText: ""
    property alias text: field.text
    property alias placeholder: field.placeholder
    signal submitted(string text)

    function open(heading, initial, action, selectAll) {
        title = heading
        field.text = initial
        actionText = action || "Done"
        present("medium")
        focusTimer.selectAll = selectAll === undefined ? true : selectAll
        focusTimer.restart()
    }
    function _submit() {
        const t = field.text.trim()
        if (t === "")
            return
        sheet.dismiss()
        sheet.submitted(t)
    }

    Timer {
        id: focusTimer
        property bool selectAll: true
        interval: 320
        onTriggered: field.focusAndSelect(selectAll)
    }

    leading: NavButton { text: "Cancel"; objectName: "nameCancel"; onClicked: sheet.dismiss() }
    trailing: NavButton {
        objectName: "nameDone"
        text: sheet.actionText
        bold: true
        enabled: field.text.trim() !== ""
        onClicked: sheet._submit()
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.m
        ListSection {
            Item {
                width: parent.width
                height: KitTheme.rowHeight
                property bool isLast: false
                property bool isFirst: false
                property real cornerRadius: 0
                NameField {
                    id: field
                    objectName: "nameField"
                    anchors.fill: parent
                    onAccepted: sheet._submit()
                }
            }
        }
    }
}
