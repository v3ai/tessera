import QtQuick
import Tessera.Kit

// Face Unlock & Passcode (docs/specs/biometrics.md 8). Everything goes through AuthClient
// (org.tessera.Auth1 in the shell; the old pbkdf2 record while the shell has no Auth1; a mock in
// TESSERA_MOCK=1). With a passcode set, the page asks for it first and keeps the token while open;
// actions that lower security reuse that token or ask again once it expired.
Page {
    id: page
    objectName: "passcodePage"
    // The root row says "Face Unlock & Passcode"; the large title needs the shorter form to fit.
    title: AuthClient.faceAvailable ? "Face & Passcode" : "Passcode"

    property var pending: null          // runs after the passcode was entered (needs the token)
    property bool gating: false         // the entry prompt is up: Cancel leaves the page
    readonly property bool faceRows: AuthClient.faceAvailable && AuthClient.passcodeEnabled
    readonly property bool auth1: AuthClient.backend !== "legacy"

    function withToken(fn) {
        if (AuthClient.hasToken) {
            fn()
        } else {
            pending = fn
            sheet.begin("unlock")
        }
    }
    function gate() {
        if (AuthClient.passcodeEnabled && !AuthClient.hasToken) {
            gating = true
            sheet.begin("unlock")
        }
    }
    Component.onCompleted: Qt.callLater(gate)
    Component.onDestruction: AuthClient.forgetToken()      // the token belongs to this visit of the page

    // Toggles set `checked` themselves; put the bindings back once the backend answered (or the
    // passcode prompt was cancelled), so a refused change springs back.
    function rebind() {
        faceToggle.checked = Qt.binding(() => AuthClient.faceEnabled)
        blinkToggle.checked = Qt.binding(() => AuthClient.requireBlink)
        matchToggle.checked = Qt.binding(() => AuthClient.openOnMatch)
    }
    function setFace(key, on) {
        if (AuthClient.faceOptionNeedsToken(key, on))
            withToken(() => AuthClient.setFaceOption(key, on))
        else
            AuthClient.setFaceOption(key, on)
    }
    // The passcode is the account password (biometrics spec 4.5): say where else it is typed.
    function accountNote() {
        const base = "Your passcode is also the password of this phone’s account: you type it to log in on the text console, for sudo, and for SSH if SSH is on."
        return AuthClient.passcodeKind === "digits" && AuthClient.passcodeLength === 4
            ? base + " Four digits are quick to try over a network, so use SSH keys if SSH can be reached over Wi-Fi."
            : base
    }
    function formatName() {
        if (AuthClient.passcodeKind === "custom")
            return "Custom Numeric"
        return AuthClient.passcodeLength + "-Digit Numeric"
    }

    Connections {
        target: sheet
        function onUnlocked() {
            page.gating = false
            if (page.pending) {
                const fn = page.pending
                page.pending = null
                Qt.callLater(fn)
            }
        }
        function onCancelled() {
            page.pending = null
            page.rebind()
            if (page.gating) {
                page.gating = false
                if (page.stack && page.stack.currentPage === page)
                    page.stack.pop()
            }
        }
    }
    Connections {
        target: AuthClient
        function onActionFinished(op, ok, error) {
            page.rebind()
            if (!ok && !sheet.presented) {
                KitHaptics.notification(KitHaptics.Error)
                failure.message = error === "token" ? "Enter your passcode and try again." : ""
                failure.present()
            } else if (ok && op === "resetFace") {
                KitHaptics.notification(KitHaptics.Success)
            }
        }
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent

        // ------------------------------------------------ legacy record (4.8)
        ListSection {
            visible: AuthClient.legacyRecord
            ButtonRow {
                objectName: "updatePasscode"
                text: "Update Passcode"
                onClicked: sheet.begin("update")
            }
        }
        Hint {
            visible: AuthClient.legacyRecord
            mode: "footer"
            text: AuthClient.legacyRecord ? "Your passcode is now also the password of this phone’s account. Enter the account password once to finish." : ""
        }

        // ------------------------------------------------ face unlock (8.2)
        Hint { mode: "header"; text: page.faceRows ? "Use Face Unlock For" : "" }
        ListSection {
            objectName: "faceSection"
            visible: page.faceRows
            ListRow {
                id: faceToggle
                objectName: "faceToggle"
                title: "Phone Unlock"
                showSwitch: true
                checked: AuthClient.faceEnabled
                enabled: AuthClient.faceEnrolled && !AuthClient.faceNeedsReenrol && AuthClient.busy === ""
                onToggled: (on) => page.setFace("enabled", on)
            }
        }
        Hint {
            visible: page.faceRows
            mode: "footer"
            text: page.faceRows ? "Face unlock uses the regular front camera. A photo or video of you, or someone who looks like you, may unlock your phone. Your passcode is always safer." : ""
        }
        ListSection {
            visible: page.faceRows
            ListRow {
                objectName: "faceSetup"
                visible: !AuthClient.faceEnrolled || AuthClient.faceNeedsReenrol
                title: AuthClient.faceNeedsReenrol ? "Set Up Face Unlock Again" : "Set Up Face Unlock"
                chevron: true
                onClicked: page.withToken(() => enrol.open())
            }
            ButtonRow {
                objectName: "faceReset"
                visible: AuthClient.faceEnrolled
                text: "Reset Face Unlock"
                destructive: true
                onClicked: resetAlert.present()
            }
        }

        Hint { mode: "header"; text: page.faceRows && AuthClient.faceEnrolled ? "Liveness" : "" }
        ListSection {
            visible: page.faceRows && AuthClient.faceEnrolled
            ListRow {
                id: blinkToggle
                objectName: "requireBlink"
                title: "Require Blink"
                showSwitch: true
                checked: AuthClient.requireBlink
                enabled: AuthClient.busy === ""
                onToggled: (on) => page.setFace("requireBlink", on)
            }
        }
        Hint {
            visible: page.faceRows && AuthClient.faceEnrolled
            mode: "footer"
            text: page.faceRows && AuthClient.faceEnrolled ? "Face unlock waits for you to blink. This stops a still photo, not a video." : ""
        }
        ListSection {
            visible: page.faceRows && AuthClient.faceEnrolled
            ListRow {
                id: matchToggle
                objectName: "openOnMatch"
                title: "Open on Match"
                showSwitch: true
                checked: AuthClient.openOnMatch
                enabled: AuthClient.busy === ""
                onToggled: (on) => page.setFace("openOnMatch", on)
            }
        }
        Hint {
            visible: page.faceRows && AuthClient.faceEnrolled
            mode: "footer"
            text: page.faceRows && AuthClient.faceEnrolled ? "Unlock as soon as your face is recognized, without swiping up." : ""
        }
        ListSection {
            visible: page.faceRows && AuthClient.faceEnrolled
            ListRow {
                objectName: "facePrewarm"
                title: "Keep Face Unlock Ready"
                showSwitch: true
                checked: PrefsStore.value("face.prewarm", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("face.prewarm", on)
            }
        }
        Hint {
            visible: page.faceRows && AuthClient.faceEnrolled
            mode: "footer"
            text: page.faceRows && AuthClient.faceEnrolled
                  ? "Prepares the camera and face recognition when the phone locks, so it recognizes you sooner. Uses more battery and memory; off, the first scan is a little slower." : ""
        }
        Hint {
            objectName: "faceNeedsPasscode"
            visible: AuthClient.faceAvailable && !AuthClient.passcodeEnabled
            text: AuthClient.faceAvailable && !AuthClient.passcodeEnabled ? "Turn on a passcode to use face unlock." : ""
        }

        // ------------------------------------------------ the passcode
        ListSection {
            ButtonRow {
                objectName: AuthClient.passcodeEnabled ? "turnOff" : "turnOn"
                text: AuthClient.passcodeEnabled ? "Turn Passcode Off" : "Turn Passcode On"
                onClicked: AuthClient.passcodeEnabled ? offAlert.present() : sheet.begin("set")
            }
            ListRow {
                objectName: "change"
                visible: AuthClient.passcodeEnabled
                title: "Change Passcode"
                chevron: true
                onClicked: sheet.begin("change")
            }
            ListRow {
                objectName: "lengthRow"
                visible: AuthClient.passcodeEnabled
                title: "Passcode Format"
                value: page.formatName()
                selectable: false
            }
        }
        Hint {
            objectName: "passcodeFooter"
            mode: "footer"
            text: !AuthClient.passcodeEnabled ? "Choose a passcode to keep your data private. You will enter it to unlock the phone."
                : page.auth1 ? page.accountNote()
                : "Your passcode unlocks the phone and keeps your data private if it is lost."
        }

        // ------------------------------------------------ require after
        ListSection {
            visible: AuthClient.passcodeEnabled && !AuthClient.faceEnabled
            MenuRow {
                objectName: "requireAfterRow"
                title: "Require Passcode"
                choices: [{ value: "0", text: "Immediately" }, { value: "60", text: "After 1 minute" },
                          { value: "300", text: "After 5 minutes" }, { value: "900", text: "After 15 minutes" },
                          { value: "3600", text: "After 1 hour" }]
                current: String(PrefsStore.value("lock.requirePasscodeAfter", 0, PrefsStore.revision))
                onPicked: (v) => {
                    const apply = () => PrefsStore.setValue("lock.requirePasscodeAfter", Number(v))
                    if (Number(v) > Number(current)) page.withToken(apply)    // less secure: prove it first
                    else apply()
                }
            }
        }
        Hint {
            visible: AuthClient.passcodeEnabled && !AuthClient.faceEnabled
            mode: "footer"
            text: AuthClient.passcodeEnabled && !AuthClient.faceEnabled
                  ? "How long the phone may stay locked before unlocking it needs the passcode again." : ""
        }
        Hint {
            objectName: "delayFooter"
            visible: AuthClient.passcodeEnabled
            mode: "plain"
            text: !AuthClient.passcodeEnabled ? ""
                : page.auth1 ? "After 5 wrong attempts the phone waits 1 minute, then 5 minutes, then 15 minutes, then up to an hour."
                : "After 5 wrong attempts the phone waits 30 seconds, then a minute, then five minutes."
        }
        Hint {
            visible: !AuthClient.faceAvailable && page.auth1
            mode: "plain"
            text: !AuthClient.faceAvailable && page.auth1
                  ? (KitDevice.hasCamera ? "Face unlock needs the tessera-face package and a working front camera."
                                         : "Face unlock is not available on this phone: it has no camera.")
                  : ""
        }
    }

    Alert {
        id: offAlert
        objectName: "offAlert"
        anchors.fill: parent
        title: "Turn off passcode?"
        message: AuthClient.faceAvailable ? "Face unlock will be turned off too and anyone can use this phone."
                                          : "Anyone who picks up the phone will be able to use it."
        actions: [{ text: "Cancel" }, { text: "Turn Off", destructive: true, bold: true }]
        onTriggered: (i) => {
            if (i !== 1)
                return
            if (AuthClient.hasToken) AuthClient.setPasscodeEnabled(false)
            else sheet.begin("off")
        }
    }

    Alert {
        id: resetAlert
        objectName: "resetAlert"
        anchors.fill: parent
        title: "Reset face unlock?"
        message: "Your face data is deleted. You can set face unlock up again at any time."
        actions: [{ text: "Cancel" }, { text: "Reset", destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) page.withToken(() => AuthClient.resetFace()) }
    }

    Alert {
        id: failure
        objectName: "authFailure"
        anchors.fill: parent
        title: "Couldn’t change the setting."
        actions: [{ text: "OK", bold: true }]
    }

    PasscodeSheet {
        id: sheet
        anchors.fill: parent
    }

    FaceEnrolSheet {
        id: enrol
        anchors.fill: parent
    }
}
