import QtQuick
import Tessera.Kit

// General > About > Name: one text field with the phone's name. Done (or Return) renames it
// (hostnamed) and returns; the header card on the root page follows.
Page {
    id: page
    objectName: "renamePage"
    title: "Name"
    largeTitle: false

    property string draft: SystemInfo.deviceName
    readonly property bool valid: draft.trim() !== ""

    function commit() {
        if (!valid)
            return
        if (SystemInfo.setDeviceName(draft))
            KitHaptics.impact(KitHaptics.Light)
        page.stack.pop()
    }

    trailing: NavButton {
        objectName: "renameDone"
        text: "Done"
        bold: true
        enabled: page.valid
        opacity: enabled ? 1 : 0.4
        onClicked: page.commit()
    }

    Component.onCompleted: Qt.callLater(() => field.focusField())

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            footer: "Other devices see this name over Bluetooth and on the network."
            FieldRow {
                id: field
                objectName: "nameField"
                placeholder: "Name"
                text: page.draft
                onTextEdited: (t) => page.draft = t
                onAccepted: page.commit()
            }
        }
    }
}
