import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// Passcode entry on a numeric keypad, over AuthClient (org.tessera.Auth1; docs/specs/biometrics.md 8.4):
//   sheet.begin("unlock")  ask for the passcode (page entry, or before an action that needs the token)
//   sheet.begin("change")  old code -> new code (format options, weak-code check) -> verify -> ChangePasscode
//   sheet.begin("set")     turn on: account password -> new -> verify -> change, then enable
//   sheet.begin("update")  legacy record: account password -> new -> verify -> change (drops the record)
//   sheet.begin("off")     verify, then turn the passcode off
// The code is the account password: digits only, 4 or 6 with auto-submit, or custom (4..32) with OK.
// Signals: finished(ok) when a flow completes, cancelled() when the user backs out, unlocked() after
// the "unlock" step succeeded (the page token is then fresh).
Sheet {
    id: sheet
    objectName: "passcodeSheet"
    detents: ["large"]
    dismissOnDimTap: false

    property string mode: "set"
    property string stage: "enter"        // "old" | "enter" | "confirm" | "busy"
    property string entry: ""
    property string oldCode: ""
    property string firstEntry: ""
    property string error: ""
    property string newKind: "digits"
    property int newLength: 6
    property bool shaking: false
    signal finished(bool ok)
    signal cancelled()
    signal unlocked()

    // The pad shows the account password (custom) or the current code's format at "old", the chosen
    // format for the new code.
    readonly property bool accountStep: stage === "old" && (mode === "update" || (mode === "set" && AuthClient.needsAccountPassword))
    readonly property bool custom: stage === "old" ? (accountStep || AuthClient.passcodeKind === "custom")
                                                   : newKind === "custom"
    // Digits of a fixed-length pad (old tests read `length`); 0 for custom.
    readonly property int length: custom ? 0 : (stage === "old" ? AuthClient.passcodeLength : newLength)
    readonly property bool delayed: stage === "old" && !accountStep && AuthClient.retryAfter > 0
    readonly property bool inputBlocked: busyNow || shaking || delayed || stage === "busy"
    readonly property bool busyNow: AuthClient.busy !== "" && sheet.presented

    title: mode === "off" ? "Turn Passcode Off" : mode === "change" ? "Change Passcode"
         : mode === "set" ? "Turn Passcode On" : mode === "update" ? "Update Passcode" : ""
    leading: NavButton { objectName: "passcodeCancel"; text: "Cancel"; onClicked: sheet.cancel() }

    readonly property string prompt: stage === "old" ? (accountStep ? "Enter Account Password"
                                                        : (mode === "change" ? "Enter your old passcode" : "Enter Passcode"))
                                   : stage === "enter" ? "Enter your new passcode"
                                   : stage === "confirm" ? "Verify your new passcode" : "Changing…"
    readonly property string note: accountStep ? "The password of this phone’s account, the one you chose when installing unless you changed it."
                                 : stage === "enter" && newKind === "digits" && newLength === 4 ? "A 4-digit code is much easier to guess."
                                 : ""

    function begin(m) {
        mode = m
        oldCode = ""
        entry = ""
        firstEntry = ""
        error = ""
        newKind = AuthClient.passcodeEnabled ? AuthClient.passcodeKind : "digits"
        newLength = AuthClient.passcodeEnabled && AuthClient.passcodeKind === "digits" ? AuthClient.passcodeLength : 6
        // Turning the passcode on without Auth1 (legacy record) starts at the new code.
        stage = (m === "set" && !AuthClient.needsAccountPassword) ? "enter" : "old"
        present("large")
    }
    function cancel() {
        dismiss()
        cancelled()
    }
    function done(ok) {
        if (ok)
            KitHaptics.notification(KitHaptics.Success)
        finished(ok)
        dismiss()
    }

    function failureText(n) {
        return n === 1 ? "1 Failed Passcode Attempt" : n + " Failed Passcode Attempts"
    }
    function delayText(s) {
        if (s >= 3600)
            return "Try again in 1 hour"
        const m = Math.max(1, Math.ceil(s / 60))
        return m === 1 ? "Try again in 1 minute" : "Try again in " + m + " minutes"
    }

    function press(d) {
        if (inputBlocked)
            return
        if (!custom && entry.length >= length)
            return
        if (custom && entry.length >= 32)
            return
        KitHaptics.selection()
        entry += d
        error = ""
        if (!custom && entry.length === length)
            Qt.callLater(complete)       // paint the last dot first
    }
    function erase() {
        if (entry.length > 0 && !inputBlocked) {
            entry = entry.slice(0, -1)
            KitHaptics.selection()
        }
    }
    function ok() {
        if (!custom || inputBlocked)
            return
        if (stage === "old" ? entry.length >= 1 : entry.length >= 4)
            complete()
    }
    function chooseFormat(kind, len) {
        newKind = kind
        newLength = len
        entry = ""
        error = ""
    }

    // Wrong code: error haptic, the dots shake (spring) and empty together 380 ms later.
    function fail(msg) {
        KitHaptics.notification(KitHaptics.Error)
        error = msg
        shaking = true
        shakeX.snapTo(22)
        shakeX.animateTo(0, -2600)
        clearLater.restart()
    }
    Timer {
        id: clearLater
        interval: 380
        onTriggered: { sheet.entry = ""; sheet.shaking = false }
    }

    function complete() {
        const code = entry
        if (stage === "old") {
            oldCode = code
            if (mode === "update") {             // checked by ChangePasscode at the end (PAM, not the record)
                entry = ""
                stage = "enter"
                return
            }
            AuthClient.verify(code)
        } else if (stage === "enter") {
            if (!AuthClient.validNewCode(code, newKind)) {
                fail("Choose a passcode of 4 to 32 digits.")
                return
            }
            if (AuthClient.isWeakCode(code)) {
                firstEntry = code
                weakAlert.present()
                return
            }
            acceptNew(code)
        } else if (stage === "confirm") {
            if (code !== firstEntry) {
                firstEntry = ""
                stage = "enter"
                fail("Passcodes did not match. Try again.")
                return
            }
            entry = ""
            stage = "busy"
            AuthClient.changeCode(oldCode, code, newKind)
        }
    }
    function acceptNew(code) {
        firstEntry = code
        entry = ""
        stage = "confirm"
    }

    Connections {
        target: AuthClient
        enabled: sheet.presented
        function onVerifyFinished(ok, retryAfter) {
            if (sheet.stage === "busy" && sheet.mode === "set") {
                // Turn on, after the change: the new code's token enables the passcode.
                if (ok)
                    AuthClient.setPasscodeEnabled(true)
                else
                    sheet.done(false)
                return
            }
            if (sheet.stage !== "old")
                return
            if (!ok) {
                sheet.fail(retryAfter > 0 ? sheet.delayText(retryAfter) : sheet.failureText(AuthClient.failedAttempts))
                return
            }
            if (sheet.mode === "unlock") {
                sheet.unlocked()
                sheet.done(true)
            } else if (sheet.mode === "off") {
                sheet.stage = "busy"
                AuthClient.setPasscodeEnabled(false)
            } else {
                sheet.entry = ""
                sheet.stage = "enter"
            }
        }
        function onChangeFinished(ok, err) {
            if (sheet.stage !== "busy")
                return
            if (ok) {
                if (sheet.mode === "set" && AuthClient.needsAccountPassword)
                    AuthClient.verify(sheet.firstEntry)        // -> token -> SetPasscodeEnabled(true)
                else
                    sheet.done(true)
                return
            }
            if (err === "wrongOld" || err === "delayed") {
                sheet.stage = "old"
                sheet.fail(AuthClient.retryAfter > 0 ? sheet.delayText(AuthClient.retryAfter)
                           : (sheet.accountStep ? "Incorrect password. Try again." : sheet.failureText(AuthClient.failedAttempts)))
            } else if (err === "rejected" || err === "invalidNew") {
                sheet.stage = "enter"
                sheet.fail(err === "rejected" ? "This passcode isn’t allowed. Choose another." : "Choose a passcode of 4 to 32 digits.")
            } else {
                KitHaptics.notification(KitHaptics.Error)
                changeFailed.present()
            }
        }
        function onActionFinished(op, ok, err) {
            if (op !== "passcodeEnabled" || sheet.stage !== "busy")
                return
            if (ok) {
                sheet.done(true)
            } else {
                KitHaptics.notification(KitHaptics.Error)
                changeFailed.present()
            }
        }
    }

    KitSpring { id: shakeX; value: 0; response: 0.22; dampingFraction: 0.32 }

    Column {
        anchors.fill: parent
        anchors.topMargin: KitTheme.spacing.xxl
        spacing: KitTheme.spacing.l

        KitText {
            objectName: "passcodePrompt"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            font: KitTheme.title3
            text: sheet.prompt
        }
        KitText {
            objectName: "passcodeNote"
            visible: text !== ""
            x: KitTheme.margin * 2
            width: parent.width - 4 * KitTheme.margin
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            text: sheet.note
        }
        Item {
            width: parent.width
            height: 16
            Row {
                objectName: "passcodeDots"
                anchors.centerIn: parent
                spacing: 14
                transform: Translate { x: shakeX.value }
                visible: sheet.stage !== "busy"
                Repeater {
                    model: sheet.custom ? Math.max(4, sheet.entry.length) : sheet.length
                    delegate: Rectangle {
                        required property int index
                        width: 14
                        height: 14
                        radius: 7
                        color: index < sheet.entry.length ? KitTheme.label : "transparent"
                        border.width: 1.5
                        border.color: index < sheet.entry.length ? KitTheme.label : KitTheme.tertiaryLabel
                    }
                }
            }
            Spinner {
                objectName: "passcodeBusy"
                anchors.centerIn: parent
                visible: sheet.stage === "busy"
                size: 20
            }
        }
        KitText {
            objectName: "passcodeError"
            width: parent.width
            height: 20
            horizontalAlignment: Text.AlignHCenter
            font: KitTheme.footnote
            color: sheet.delayed ? KitTheme.secondaryLabel : KitTheme.red
            text: sheet.delayed ? sheet.delayText(AuthClient.retryAfter) : sheet.error
        }

        Grid {
            objectName: "passcodeKeys"
            anchors.horizontalCenter: parent.horizontalCenter
            columns: 3
            columnSpacing: 22
            rowSpacing: 14
            opacity: sheet.delayed || sheet.stage === "busy" ? 0.4 : 1
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "<", "0", "ok"]    // OK right of 0 (custom only)
                delegate: Item {
                    id: key
                    required property string modelData
                    readonly property bool isDigit: modelData !== "<" && modelData !== "ok"
                    readonly property bool isOk: modelData === "ok"
                    objectName: "key-" + (modelData === "<" ? "back" : modelData)
                    width: 74
                    height: 74
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        visible: key.isDigit
                        color: area.pressed ? KitTheme.fill : KitTheme.tertiaryFill
                    }
                    KitText {
                        visible: key.isDigit
                        anchors.centerIn: parent
                        text: key.modelData
                        font.pixelSize: KitTheme.title1.pixelSize
                        font.weight: Font.Normal
                    }
                    KitText {
                        objectName: "okLabel"
                        visible: key.isOk && sheet.custom     // the cell stays in the grid either way
                        anchors.centerIn: parent
                        text: "OK"
                        font: KitTheme.title3
                        opacity: sheet.entry.length > 0 ? 1 : 0.3
                    }
                    KitIcon {
                        visible: key.modelData === "<"
                        anchors.centerIn: parent
                        path: Glyphs.path("backspace")
                        size: 28
                        color: area.pressed ? KitTheme.secondaryLabel : KitTheme.label
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        enabled: !sheet.inputBlocked && (!key.isOk || sheet.custom)
                        onClicked: {
                            if (key.modelData === "<") sheet.erase()
                            else if (key.isOk) sheet.ok()
                            else sheet.press(key.modelData)
                        }
                    }
                }
            }
        }

        NavButton {
            objectName: "passcodeOptions"
            anchors.horizontalCenter: parent.horizontalCenter
            visible: sheet.stage === "enter" && sheet.entry.length === 0
            text: "Passcode Options"
            onClicked: options.present()
        }
    }

    ActionSheet {
        id: options
        objectName: "passcodeOptionsSheet"
        anchors.fill: parent
        message: "A 4-digit code is much easier to guess. Your passcode is also the account password (login, sudo and SSH)."
        actions: [{ text: "4-Digit Numeric Code" }, { text: "6-Digit Numeric Code" }, { text: "Custom Numeric Code" }]
        onTriggered: (i) => {
            KitHaptics.selection()
            if (i === 0) sheet.chooseFormat("digits", 4)
            else if (i === 1) sheet.chooseFormat("digits", 6)
            else sheet.chooseFormat("custom", 0)
        }
    }

    Alert {
        id: weakAlert
        objectName: "weakAlert"
        anchors.fill: parent
        title: "This passcode can be easily guessed."
        actions: [{ text: "Use Anyway" }, { text: "Change", bold: true }]
        onTriggered: (i) => {
            if (i === 0) {
                sheet.acceptNew(sheet.firstEntry)
            } else {
                sheet.firstEntry = ""
                sheet.entry = ""
            }
        }
        onCancelled: { sheet.firstEntry = ""; sheet.entry = "" }
    }

    Alert {
        id: changeFailed
        objectName: "changeFailedAlert"
        anchors.fill: parent
        title: "Couldn’t change the passcode."
        actions: [{ text: "OK", bold: true }]
        onTriggered: sheet.done(false)
        onCancelled: sheet.done(false)
    }
}
