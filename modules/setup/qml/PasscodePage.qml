// PasscodePage — create a 6 digit passcode, confirm it, store it (SetupStore, hashed).
// Phases: "create" -> "confirm" -> "set". Optional step: "Set Up Later" skips it.
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_passcode"
    readonly property var store: assistant.store

    property string phase: "create"   // create | confirm | set
    property string entry: ""
    property string first: ""
    property string message
    readonly property int length: 6

    title: phase === "create" ? qsTr("Create a Passcode")
         : phase === "confirm" ? qsTr("Confirm Your Passcode")
         : qsTr("Passcode Set")
    subtitle: phase === "set" ? qsTr("Your passcode protects this device when it is locked.")
            : message.length > 0 ? message
            : phase === "create" ? qsTr("A passcode keeps your data safe when the screen is locked.")
            : qsTr("Enter the same six digits again.")
    primaryText: phase === "set" ? qsTr("Continue") : ""
    secondaryText: phase === "set" ? qsTr("Change Passcode") : qsTr("Set Up Later")

    function press(digit) {
        if (phase === "set" || entry.length >= length || locked)
            return
        Haptics.selection()
        entry += digit
        message = ""
        if (entry.length === length)
            evaluate.restart()
    }
    function erase() {
        if (entry.length === 0 || locked)
            return
        Haptics.selection()
        entry = entry.slice(0, -1)
    }
    function reset() {
        phase = store.passcodeSet ? "set" : "create"
        entry = ""
        first = ""
        message = ""
    }
    property bool locked: evaluate.running
    readonly property alias keypad: pad

    onCurrentChanged: if (!current) reset()
    Connections {
        target: page.store
        function onPasscodeSetChanged() { if (!page.store.passcodeSet && page.phase === "set") page.reset() }
    }
    Component.onCompleted: reset()
    onPrimaryClicked: assistant.next()
    onSecondaryClicked: {
        if (phase === "set") {
            store.clearPasscode()
            reset()
        } else {
            first = ""
            entry = ""
            assistant.next()
        }
    }

    Timer {
        id: evaluate
        interval: 160 // let the sixth dot fill before the page reacts
        onTriggered: {
            if (page.phase === "create") {
                page.first = page.entry
                page.entry = ""
                page.phase = "confirm"
            } else if (page.entry === page.first && page.store.setPasscode(page.entry)) {
                Haptics.notification(Haptics.Success)
                page.entry = ""
                page.first = ""
                page.phase = "set"
            } else {
                Haptics.notification(Haptics.Error)
                shake.snapTo(16)
                shake.animateTo(0)
                page.entry = ""
                page.first = ""
                page.phase = "create"
                page.message = qsTr("The passcodes did not match. Try again.")
            }
        }
    }
    SpringValue { id: shake; preset: Motion.bouncy }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacing.xxxl

        Row {
            id: dots
            objectName: "dots"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacing.l
            transform: Translate { x: shake.value }
            Repeater {
                model: page.length
                Rectangle {
                    required property int index
                    readonly property bool filled: page.phase === "set" || index < page.entry.length
                    width: 14
                    height: 14
                    radius: 7
                    color: filled ? (page.phase === "set" ? Theme.green : Theme.label) : "transparent"
                    border.width: 1.5
                    border.color: filled ? (page.phase === "set" ? Theme.green : Theme.label) : Theme.tertiaryLabel
                    scale: filled ? 1 : 0.9
                    Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
                }
            }
        }

        Grid {
            id: pad
            objectName: "keypad"
            visible: page.phase !== "set"
            columns: 3
            rowSpacing: Theme.spacing.m
            columnSpacing: Theme.spacing.xl
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<"]
                Item {
                    id: key
                    required property string modelData
                    objectName: modelData === "<" ? "keyDelete" : (modelData === "" ? "keyBlank" : "key" + modelData)
                    width: 74
                    height: 74
                    opacity: modelData === "" ? 0 : 1
                    enabled: modelData !== ""
                    scale: tap.pressed ? 0.94 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: key.modelData === "<" ? "transparent" : Theme.fill
                        opacity: key.modelData === "<" ? 1 : (tap.pressed ? 1 : 0.55)
                        Behavior on opacity { SpringBehavior { preset: Motion.snappy } }
                    }
                    ShellText {
                        visible: key.modelData !== "<"
                        anchors.centerIn: parent
                        text: key.modelData
                        font.family: Theme.displayFontFamily
                        font.pixelSize: 30
                        font.weight: Font.Normal
                    }
                    Chevron {
                        visible: key.modelData === "<"
                        anchors.centerIn: parent
                        color: Theme.label
                        opacity: page.entry.length > 0 ? 1 : 0.3
                    }
                    TapHandler {
                        id: tap
                        onTapped: key.modelData === "<" ? page.erase() : page.press(key.modelData)
                    }
                }
            }
        }
    }
}
