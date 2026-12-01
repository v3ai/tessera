// PasscodePage — the passcode is the account password (docs/specs/biometrics.md 4, task SU-1):
// enter the password chosen when installing, create a 6 digit passcode, confirm it, then
// `passcodeAuth.changeCode(old, new, "digits")` changes the account password.
// Phases: "old" -> "create" -> "confirm" -> "saving" -> "set". "Set Up Later" skips it.
// Nothing is written to settings.json (the legacy pbkdf2 record is gone).
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_passcode"
    readonly property var store: assistant.store
    readonly property var auth: store ? store.passcodeAuth : null

    property string phase: "old"      // old | create | confirm | saving | set
    property string entry: ""
    property string first: ""
    property string oldCode: ""
    property string message
    // The account password was changed in this run: the next change starts from it.
    property bool codeSet: false
    // Old password typed on the keyboard (letters) instead of the keypad.
    property bool keyboardMode: false
    property string lastError: ""
    readonly property int length: 6
    readonly property int maxOld: 32

    title: phase === "old" ? (codeSet ? qsTr("Enter Your Passcode") : qsTr("Enter Password"))
         : phase === "create" ? qsTr("Create a Passcode")
         : phase === "confirm" || phase === "saving" ? qsTr("Confirm Your Passcode")
         : qsTr("Passcode Set")
    subtitle: phase === "set" ? qsTr("Your passcode protects this device when it is locked. It is also the password of this phone's account.")
            : message.length > 0 ? message
            : phase === "old" ? (codeSet ? qsTr("Enter your current passcode to change it.")
                                         : qsTr("Enter the password you chose when installing."))
            : phase === "create" ? qsTr("A passcode keeps your data safe when the screen is locked.")
            : qsTr("Enter the same six digits again.")
    primaryText: phase === "set" ? qsTr("Continue") : phase === "old" ? qsTr("Next") : ""
    primaryEnabled: phase !== "old" || entry.length > 0
    secondaryText: phase === "set" ? qsTr("Change Passcode") : qsTr("Set Up Later")

    function press(digit) {
        const max = phase === "old" ? maxOld : length
        if (phase === "set" || entry.length >= max || locked)
            return
        Haptics.selection()
        entry += digit
        message = ""
        if (phase !== "old" && entry.length === length)
            evaluate.restart()
    }
    function erase() {
        if (entry.length === 0 || locked)
            return
        Haptics.selection()
        entry = entry.slice(0, -1)
    }
    // Old password entered (Next / Return).
    function submitOld() {
        if (phase !== "old" || entry.length === 0 || locked)
            return
        Haptics.selection()
        oldCode = entry
        entry = ""
        message = ""
        setKeyboardMode(false)
        phase = "create"
    }
    function setKeyboardMode(on) {
        keyboardMode = on
        if (on)
            oldField.forceActiveFocus()
        else
            oldField.focus = false
    }
    function reset() {
        phase = codeSet ? "set" : "old"
        entry = ""
        first = ""
        oldCode = ""
        message = ""
        setKeyboardMode(false)
    }
    function fail(text, toPhase) {
        Haptics.notification(Haptics.Error)
        shake.snapTo(16)
        shake.animateTo(0)
        entry = ""
        first = ""
        if (toPhase === "old")
            oldCode = ""
        phase = toPhase
        message = text
    }
    property bool locked: evaluate.running || phase === "saving"
    readonly property alias keypad: pad

    onCurrentChanged: if (!current) reset()
    Component.onCompleted: reset()
    onPrimaryClicked: phase === "old" ? submitOld() : assistant.next()
    onSecondaryClicked: {
        if (phase === "set") {
            // Change it again: the passcode just set is the old password now.
            phase = "old"
            message = ""
        } else {
            first = ""
            entry = ""
            oldCode = ""
            setKeyboardMode(false)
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
            } else if (page.entry !== page.first) {
                page.fail(qsTr("The passcodes did not match. Try again."), "create")
            } else if (!page.auth) {
                page.fail(qsTr("The passcode could not be changed."), "create")
            } else {
                page.phase = "saving"
                page.lastError = ""
                page.auth.changeCode(page.oldCode, page.entry, "digits")
            }
        }
    }
    Connections {
        target: page.auth
        ignoreUnknownSignals: true
        function onChangeFinished(ok, error) {
            if (page.phase !== "saving")
                return
            page.lastError = ok ? "" : String(error)
            if (ok) {
                Haptics.notification(Haptics.Success)
                page.entry = ""
                page.first = ""
                page.oldCode = ""
                page.codeSet = true
                page.phase = "set"
            } else if (error === "wrongOld") {
                page.fail(page.codeSet ? qsTr("That passcode is not correct. Try again.")
                                       : qsTr("That password is not correct. Try again."), "old")
            } else if (error === "delayed") {
                page.fail(qsTr("Too many attempts. Try again later."), "old")
            } else if (error === "invalidNew" || error === "rejected") {
                page.fail(qsTr("This passcode cannot be used. Try another one."), "create")
            } else {
                page.fail(qsTr("The passcode could not be changed. Try again."), "old")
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
            visible: page.phase !== "old"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacing.l
            transform: Translate { x: shake.value }
            Repeater {
                model: page.length
                Rectangle {
                    required property int index
                    readonly property bool filled: page.phase === "set" || page.phase === "saving"
                                                   || index < page.entry.length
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

        // Old password: any length; keypad digits or (letters) the keyboard.
        Column {
            id: oldEntry
            visible: page.phase === "old"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacing.s
            transform: Translate { x: shake.value }
            Rectangle {
                id: oldBox
                objectName: "oldFieldBox"
                anchors.horizontalCenter: parent.horizontalCenter
                width: 260
                height: 44
                radius: Theme.radius.medium
                color: Theme.fill
                border.width: oldField.activeFocus ? 1.5 : 0
                border.color: Theme.accent
                TextInput {
                    id: oldField
                    objectName: "oldField"
                    anchors.fill: parent
                    anchors.leftMargin: Theme.spacing.m
                    anchors.rightMargin: Theme.spacing.m
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: TextInput.AlignHCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    font: Theme.title3
                    color: Theme.label
                    maximumLength: page.maxOld
                    readOnly: !page.keyboardMode || page.locked
                    activeFocusOnPress: page.keyboardMode
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    text: page.entry
                    onTextEdited: page.entry = text
                    onAccepted: page.submitOld()
                }
            }
            ShellText {
                id: keyboardLink
                objectName: "useKeyboard"
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.keyboardMode ? qsTr("Use Keypad") : qsTr("Use Keyboard")
                font: Theme.subheadline
                color: Theme.accent
                opacity: keyboardTap.pressed ? 0.4 : 1
                Accessible.role: Accessible.Button
                Accessible.name: text
                TapHandler {
                    id: keyboardTap
                    margin: 10
                    onTapped: {
                        Haptics.selection()
                        page.setKeyboardMode(!page.keyboardMode)
                    }
                }
            }
        }

        Grid {
            id: pad
            objectName: "keypad"
            visible: page.phase !== "set" && !page.keyboardMode
            opacity: page.phase === "saving" ? 0.4 : 1
            columns: 3
            rowSpacing: Theme.spacing.m
            columnSpacing: Theme.spacing.xl
            anchors.horizontalCenter: parent.horizontalCenter
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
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

        // Face unlock is offered later, from Settings (biometrics spec, SU-1).
        Column {
            id: faceLater
            objectName: "faceLater"
            visible: page.phase === "set"
            anchors.horizontalCenter: parent.horizontalCenter
            width: page.width - 2 * (Theme.margin + Theme.spacing.s)
            spacing: Theme.spacing.xs
            ShellText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Set Up Face Unlock Later")
                font: Theme.headline
                color: Theme.label
            }
            ShellText {
                width: parent.width
                text: qsTr("Unlock by looking at your phone. You can add your face any time in Settings.")
                font: Theme.footnote
                color: Theme.secondaryLabel
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
        }
    }
}
