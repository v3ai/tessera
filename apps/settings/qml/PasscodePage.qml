import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "passcodePage"
    title: "Passcode"

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            visible: !PasscodeStore.isSet
            ListRow {
                objectName: "turnOn"
                title: "Turn Passcode On"
                chevron: true
                onClicked: sheet.begin("set")
            }
        }
        Hint {
            visible: !PasscodeStore.isSet
            mode: "footer"
            text: "Choose a passcode to keep your data private. You will enter it to unlock the phone."
        }

        ListSection {
            visible: PasscodeStore.isSet
            ListRow {
                objectName: "change"
                title: "Change Passcode"
                chevron: true
                onClicked: sheet.begin("change")
            }
            ListRow {
                objectName: "turnOff"
                title: "Turn Passcode Off"
                destructive: true
                onClicked: offAlert.present()
            }
        }
        Hint {
            visible: PasscodeStore.isSet
            mode: "footer"
            text: "Your passcode unlocks the phone and keeps your data private if it is lost."
        }

        Hint { visible: PasscodeStore.isSet; mode: "header"; text: "Details" }
        ListSection {
            visible: PasscodeStore.isSet
            ListRow { objectName: "lengthRow"; title: "Length"; value: PasscodeStore.length + " digits"; selectable: false }
        }
        Hint {
            visible: PasscodeStore.isSet
            mode: "footer"
            text: "After 5 wrong attempts the phone waits 30 seconds, then a minute, then five minutes."
        }
    }

    Alert {
        id: offAlert
        objectName: "offAlert"
        anchors.fill: parent
        title: "Turn off passcode?"
        message: "Anyone who picks up the phone will be able to use it."
        actions: [{ text: "Cancel" }, { text: "Turn Off", destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) sheet.begin("off") }
    }

    PasscodeSheet {
        id: sheet
        anchors.fill: parent
    }
}
