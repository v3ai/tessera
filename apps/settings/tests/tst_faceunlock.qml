import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Settings

// Face Unlock & Passcode (docs/specs/biometrics.md 8, 10.2), kept apart from tst_settings.qml so each
// file stays under the ctest timeout. Touches in, state out; AuthClient runs its mock (TESSERA_MOCK=1)
// and PrefsStore is memory-only, so nothing here reads or writes the developer's real settings.
TestCase {
    id: tc
    name: "FaceUnlock"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { RootPage { } }
        }
    }

    function findChild(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    property var nav: null

    function start() {
        nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)               // first polish pass
        return nav
    }
    function root() { return findChild(nav, "rootPage") }
    function open(panel) {
        verify(root().open(panel))
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function sw(page, rowName) { return findChild(findChild(page, rowName), "rowSwitch") }
    function tapSwitch(page, rowName) {
        const s = sw(page, rowName)
        verify(s, rowName)
        mouseClick(s)
        wait(60)
    }
    function type(item, text) {
        item.forceActiveFocus()
        for (let i = 0; i < text.length; ++i)
            keyClick(text[i])
    }

    function init() {
        PasscodeStore.clear()
        PrefsStore.setShellValue("doNotDisturb", false)
        WifiService.enabled = true
        TimeService.setNtp(false)
        TimeService.setTime(new Date(Date.UTC(2026, 5, 1, 8, 30)))    // 10:30 in Amsterdam (mock start)
        TimeService.setTimezone("Europe/Amsterdam")
        TimeService.setNtp(true)
        SearchHistory.clear()
        PrefsStore.setShellValue("airplaneMode", false)
        BluetoothService.enabled = true
        MobileService.setRadioEnabled(true)
        AuthClient.mockReset({})
        PrefsStore.setValue("lock.requirePasscodeAfter", 0)
    }

    // ------------------------------------------------------------------ Face Unlock & Passcode
    // AuthClient runs its mock (code 123456, scripted enrolment); mockReset() sets the starting state.

    function code(sheet, digits) {
        for (const d of digits)
            sheet.press(d)
    }
    function pad(sheet) {
        tryVerify(() => sheet.presented)
        tryVerify(() => sheet.position < sheet.largeY + 1, 3000)
        tryVerify(() => !sheet.inputBlocked, 3000)
    }
    // Opens the page with a passcode set and gets past the entry prompt.
    function openUnlocked() {
        const p = open("passcode")
        const sheet = findChild(p, "passcodeSheet")
        pad(sheet)
        compare(sheet.mode, "unlock")
        code(sheet, "123456")
        tryVerify(() => !sheet.presented, 3000)
        verify(AuthClient.hasToken)
        tryVerify(() => sheet.position > sheet.hiddenY - 0.5, 3000)
        return p
    }
    function alertAction(alert, i) {
        tryVerify(() => alert.presented)
        wait(400)
        mouseClick(findChild(alert, "alertAction" + i))
        tryVerify(() => !alert.presented, 2000)
    }

    function test_passcodeTurnOnWithTheAccountPasswordThenOff() {
        start()
        compare(findChild(nav, "row-passcode").title, "Face Unlock & Passcode")
        const p = open("passcode")
        const sheet = findChild(p, "passcodeSheet")
        wait(100)
        verify(!sheet.presented)                        // nothing to ask for: no passcode yet
        verify(findChild(p, "turnOn").visible)
        verify(!findChild(p, "change").visible)
        verify(!findChild(p, "faceSection").visible)
        verify(findChild(p, "faceNeedsPasscode").visible)
        mouseClick(findChild(p, "turnOn"))
        pad(sheet)
        compare(sheet.stage, "old")
        compare(sheet.prompt, "Enter Account Password")
        verify(sheet.custom)
        verify(findChild(findChild(sheet, "key-ok"), "okLabel").visible)
        wait(300)
        for (const d of "1234")
            mouseClick(findChild(sheet, "key-" + d))
        compare(sheet.entry, "1234")
        mouseClick(findChild(sheet, "key-ok"))
        tryCompare(sheet, "error", "1 Failed Passcode Attempt", 3000)
        tryVerify(() => sheet.entry === "" && !sheet.inputBlocked, 3000)
        code(sheet, "123456")
        mouseClick(findChild(sheet, "key-ok"))
        tryCompare(sheet, "stage", "enter", 3000)
        verify(!sheet.custom)
        compare(sheet.length, 6)
        compare(findChild(sheet, "passcodePrompt").text, "Enter your new passcode")
        code(sheet, "135790")
        tryCompare(sheet, "stage", "confirm", 2000)
        code(sheet, "135790")
        tryVerify(() => !sheet.presented, 4000)
        verify(AuthClient.passcodeEnabled)
        compare(AuthClient.passcodeLength, 6)
        compare(findChild(p, "lengthRow").value, "6-Digit Numeric")
        verify(findChild(p, "change").visible)
        verify(findChild(p, "faceSection").visible)
        wait(150)
        compare(findChild(findChild(nav, "row-passcode"), "rowValue").text, "On")
        tryVerify(() => sheet.position > sheet.hiddenY - 0.5, 3000)

        // turning off: the alert, then (token still fresh) no prompt
        mouseClick(findChild(p, "turnOff"))
        const alert = findChild(p, "offAlert")
        compare(alert.message, "Face unlock will be turned off too and anyone can use this phone.")
        alertAction(alert, 1)
        tryVerify(() => !AuthClient.passcodeEnabled, 3000)
        verify(!sheet.presented)
        // without a token the code is asked for first
        AuthClient.mockReset({ passcodeEnabled: true })
        tryVerify(() => findChild(p, "turnOff"))
        mouseClick(findChild(p, "turnOff"))
        alertAction(alert, 1)
        pad(sheet)
        compare(sheet.mode, "off")
        code(sheet, "123456")
        tryVerify(() => !AuthClient.passcodeEnabled, 3000)
        tryVerify(() => !sheet.presented)
    }

    function test_passcodePageAsksForThePasscodeFirst() {
        AuthClient.mockReset({ passcodeEnabled: true })
        start()
        let p = open("passcode")
        let sheet = findChild(p, "passcodeSheet")
        pad(sheet)
        compare(sheet.mode, "unlock")
        compare(sheet.prompt, "Enter Passcode")
        wait(300)
        mouseClick(findChild(sheet, "passcodeCancel"))
        tryCompare(nav, "depth", 1, 3000)               // Cancel leaves the page
        tryCompare(nav, "progress", 1, 3000)
        p = open("passcode")
        sheet = findChild(p, "passcodeSheet")
        pad(sheet)
        verify(!findChild(findChild(sheet, "key-ok"), "okLabel").visible)    // digits: no OK
        code(sheet, "000000")
        tryCompare(sheet, "error", "1 Failed Passcode Attempt", 3000)
        verify(sheet.shaking)
        tryCompare(sheet, "entry", "", 1000)
        tryVerify(() => !sheet.inputBlocked, 2000)
        code(sheet, "123456")
        tryVerify(() => !sheet.presented, 3000)
        verify(AuthClient.hasToken)
        compare(nav.currentPage, p)
    }

    function test_passcodeLockoutShowsTheDelay() {
        AuthClient.mockReset({ passcodeEnabled: true, failedAttempts: 5 })
        start()
        const p = open("passcode")
        const sheet = findChild(p, "passcodeSheet")
        tryVerify(() => sheet.presented)
        verify(sheet.delayed)
        verify(sheet.inputBlocked)
        compare(findChild(sheet, "passcodeError").text, "Try again in 1 minute")
        sheet.press("1")
        compare(sheet.entry, "")
        wait(300)
        mouseClick(findChild(sheet, "passcodeCancel"))
        tryCompare(nav, "depth", 1, 3000)
    }

    function test_passcodeChangeFlowWeakMismatchRejectedAndFormat() {
        AuthClient.mockReset({ passcodeEnabled: true })
        start()
        const p = openUnlocked()
        const sheet = findChild(p, "passcodeSheet")
        mouseClick(findChild(p, "change"))
        pad(sheet)
        compare(sheet.mode, "change")
        compare(sheet.prompt, "Enter your old passcode")
        code(sheet, "999999")
        tryCompare(sheet, "error", "1 Failed Passcode Attempt", 3000)
        tryVerify(() => !sheet.inputBlocked, 2000)
        code(sheet, "123456")
        tryCompare(sheet, "stage", "enter", 3000)
        // weak: the alert, "Change" starts the entry over
        code(sheet, "654321")
        const weak = findChild(sheet, "weakAlert")
        tryVerify(() => weak.presented)
        compare(weak.title, "This passcode can be easily guessed.")
        alertAction(weak, 1)
        compare(sheet.stage, "enter")
        compare(sheet.entry, "")
        // mismatch goes back to the new code
        code(sheet, "135790")
        tryCompare(sheet, "stage", "confirm", 2000)
        compare(sheet.prompt, "Verify your new passcode")
        code(sheet, "135791")
        tryCompare(sheet, "stage", "enter", 2000)
        compare(sheet.error, "Passcodes did not match. Try again.")
        tryVerify(() => !sheet.inputBlocked, 2000)
        // weak, Use Anyway, but the system refuses it
        code(sheet, "000000")
        tryVerify(() => weak.presented)
        alertAction(weak, 0)
        compare(sheet.stage, "confirm")
        code(sheet, "000000")
        tryCompare(sheet, "stage", "enter", 3000)
        compare(sheet.error, "This passcode isn’t allowed. Choose another.")
        tryVerify(() => !sheet.inputBlocked, 2000)
        code(sheet, "135790")
        tryCompare(sheet, "stage", "confirm", 2000)
        code(sheet, "135790")
        tryVerify(() => !sheet.presented, 4000)
        tryVerify(() => sheet.position > sheet.hiddenY - 0.5, 3000)

        // Passcode Options -> 4 digits
        mouseClick(findChild(p, "change"))
        pad(sheet)
        code(sheet, "135790")
        tryCompare(sheet, "stage", "enter", 3000)
        const optionsButton = findChild(sheet, "passcodeOptions")
        verify(optionsButton.visible)
        mouseClick(optionsButton)
        const options = findChild(sheet, "passcodeOptionsSheet")
        tryVerify(() => options.visible)
        wait(400)
        mouseClick(findChild(options, "action0"))
        tryVerify(() => !options.visible, 3000)
        compare(sheet.length, 4)
        compare(findChild(sheet, "passcodeNote").text, "A 4-digit code is much easier to guess.")
        mouseClick(findChild(sheet, "key-7"))
        mouseClick(findChild(sheet, "key-3"))
        mouseClick(findChild(sheet, "key-back"))
        compare(sheet.entry, "7")
        code(sheet, "391")
        tryCompare(sheet, "stage", "confirm", 2000)
        code(sheet, "7391")
        tryVerify(() => !sheet.presented, 4000)
        compare(AuthClient.passcodeLength, 4)
        compare(findChild(p, "lengthRow").value, "4-Digit Numeric")
    }

    function test_passcodeCustomFormatUsesOk() {
        AuthClient.mockReset({ passcodeEnabled: true })
        start()
        const p = openUnlocked()
        const sheet = findChild(p, "passcodeSheet")
        mouseClick(findChild(p, "change"))
        pad(sheet)
        code(sheet, "123456")
        tryCompare(sheet, "stage", "enter", 3000)
        sheet.chooseFormat("custom", 0)
        verify(sheet.custom)
        verify(findChild(findChild(sheet, "key-ok"), "okLabel").visible)
        code(sheet, "13579")
        wait(100)
        compare(sheet.stage, "enter")                   // no auto-submit
        mouseClick(findChild(sheet, "key-ok"))
        tryCompare(sheet, "stage", "confirm", 2000)
        code(sheet, "13579")
        mouseClick(findChild(sheet, "key-ok"))
        tryVerify(() => !sheet.presented, 4000)
        compare(AuthClient.passcodeKind, "custom")
        compare(findChild(p, "lengthRow").value, "Custom Numeric")
    }

    function dotCount(sheet) {
        const row = findChild(sheet, "passcodeDots")
        let n = 0
        for (let i = 0; i < row.children.length; ++i)
            if (row.children[i].radius === 7)
                ++n
        return n
    }
    // After a change to 4 digits: the page's entry pad has 4 dots and opens on the 4th correct
    // digit (no OK key), a wrong 4-digit code shakes and counts; the footer says the code is also
    // the login / sudo / SSH password, with a note for 4 digits.
    function test_passcodeFourDigitsEntryAndFooter() {
        AuthClient.mockReset({ passcodeEnabled: true, passcodeKind: "digits", passcodeLength: 4, code: "2580" })
        start()
        const p = open("passcode")
        const sheet = findChild(p, "passcodeSheet")
        pad(sheet)
        compare(sheet.mode, "unlock")
        compare(sheet.length, 4)
        verify(!sheet.custom)
        compare(dotCount(sheet), 4)
        verify(!findChild(findChild(sheet, "key-ok"), "okLabel").visible)
        code(sheet, "1111")
        tryCompare(sheet, "error", "1 Failed Passcode Attempt", 3000)
        verify(sheet.shaking)
        tryVerify(() => !sheet.inputBlocked, 2000)
        compare(sheet.entry, "")
        code(sheet, "258")
        wait(200)
        verify(sheet.presented)                         // three digits: nothing submitted
        compare(AuthClient.busy, "")
        code(sheet, "0")
        tryVerify(() => !sheet.presented, 3000)
        verify(AuthClient.hasToken)
        compare(findChild(p, "lengthRow").value, "4-Digit Numeric")
        const footer = findChild(p, "passcodeFooter")
        verify(footer.text.indexOf("password of this phone’s account") >= 0, footer.text)
        verify(footer.text.indexOf("log in") >= 0 && footer.text.indexOf("sudo") >= 0
               && footer.text.indexOf("SSH") >= 0, footer.text)
        verify(footer.text.indexOf("Four digits") >= 0, footer.text)
        // The options sheet says the same when choosing the length.
        tryVerify(() => sheet.position > sheet.hiddenY - 0.5, 3000)
        mouseClick(findChild(p, "change"))
        pad(sheet)
        code(sheet, "2580")
        tryCompare(sheet, "stage", "enter", 3000)
        compare(sheet.length, 4)                        // the new code keeps the current format
        const options = findChild(sheet, "passcodeOptionsSheet")
        verify(options.message.indexOf("account password") >= 0, options.message)
        sheet.cancel()
    }

    // "Easy to find": Settings search knows the passcode by the words people use for it.
    function test_passcodeFoundBySearch() {
        AuthClient.mockReset({ passcodeEnabled: false })
        start()
        for (const q of ["4 digit", "four digit", "pin", "passcode"]) {
            root().query = q
            const hit = root().results.find(r => r.panel === "passcode")
            verify(hit, q)
        }
        root().query = "4 digit"
        wait(100)
        const hit = findChild(nav, "result-Change Passcode")
        verify(hit)
        mouseClick(hit)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "passcodePage")
    }

    function test_passcodeUpdateReplacesTheLegacyRecord() {
        AuthClient.mockReset({ passcodeEnabled: true, legacyRecord: true })
        start()
        const p = openUnlocked()
        const sheet = findChild(p, "passcodeSheet")
        const update = findChild(p, "updatePasscode")
        verify(update.visible)
        mouseClick(update)
        pad(sheet)
        compare(sheet.mode, "update")
        compare(sheet.prompt, "Enter Account Password")
        code(sheet, "123456")
        mouseClick(findChild(sheet, "key-ok"))
        tryCompare(sheet, "stage", "enter", 2000)
        code(sheet, "246810")
        tryCompare(sheet, "stage", "confirm", 2000)
        code(sheet, "246810")
        tryVerify(() => !sheet.presented, 4000)
        verify(!AuthClient.legacyRecord)
        tryVerify(() => !findChild(p, "updatePasscode").visible)
    }

    function test_faceRowsHiddenWhenUnavailable() {
        AuthClient.mockReset({ passcodeEnabled: true, faceAvailable: false })
        start()
        compare(findChild(nav, "row-passcode").title, "Passcode")
        const p = openUnlocked()
        compare(p.title, "Passcode")
        verify(!findChild(p, "faceSection").visible)
        verify(!findChild(p, "faceSetup").visible)
        verify(!findChild(p, "requireBlink").visible)
        verify(!findChild(p, "faceNeedsPasscode").visible)
        compare(findChild(p, "offAlert").message, "Anyone who picks up the phone will be able to use it.")
    }

    function test_faceEnrolmentToDoneTurnsTheToggleOn() {
        AuthClient.mockReset({ passcodeEnabled: true })
        start()
        const p = openUnlocked()
        const toggle = findChild(p, "faceToggle")
        verify(toggle.visible)
        verify(!toggle.enabled)                         // nothing enrolled yet
        verify(!toggle.checked)
        mouseClick(findChild(p, "faceSetup"))
        const enrol = findChild(p, "faceEnrolSheet")
        tryVerify(() => enrol.presented)
        compare(enrol.step, "intro")
        verify(findChild(enrol, "faceWarning").visible)
        compare(findChild(enrol, "enrolPrimary").text, "Get Started")
        wait(400)
        mouseClick(findChild(enrol, "enrolPrimary"))
        tryCompare(enrol, "step", "position", 2000)
        compare(findChild(enrol, "enrolTitle").text, "Position your face within the frame.")
        tryCompare(enrol, "step", "scan", 3000)
        compare(findChild(enrol, "enrolTitle").text, "Move your head slowly to complete the circle.")
        tryVerify(() => AuthClient.previewSerial > 0, 2000)
        const shown = findChild(enrol, "facePreviewImage")
        verify(shown.visible)
        tryCompare(shown, "status", Image.Ready, 2000)
        verify(!shown.mirror)                          // the engine mirrors it once; twice is no mirror
        tryVerify(() => findChild(enrol, "faceRing").lit > 20, 3000)
        tryCompare(enrol, "step", "scanDone", 5000)
        compare(findChild(enrol, "faceRing").lit, 72)
        compare(findChild(enrol, "enrolTitle").text, "First scan complete.")
        wait(400)
        mouseClick(findChild(enrol, "enrolPrimary"))     // Continue
        tryCompare(AuthClient, "enrolScan", 2, 2000)
        tryVerify(() => findChild(enrol, "faceRing").lit < 72, 2000)
        tryCompare(enrol, "step", "done", 6000)
        compare(findChild(enrol, "enrolTitle").text, "Face Unlock Is Set Up")
        compare(findChild(enrol, "enrolPrimary").text, "Done")
        wait(400)                                          // the button has just appeared
        mouseClick(findChild(enrol, "enrolPrimary"))
        tryVerify(() => !enrol.presented, 3000)
        verify(AuthClient.faceEnrolled)
        verify(toggle.checked)
        verify(toggle.enabled)
        verify(!findChild(p, "faceSetup").visible)
        verify(findChild(p, "faceReset").visible)
        verify(findChild(p, "requireBlink").visible)
    }

    function test_faceEnrolmentErrorsAndCancel() {
        AuthClient.mockReset({ passcodeEnabled: true, enrolFail: "cameraBusy" })
        start()
        const p = openUnlocked()
        mouseClick(findChild(p, "faceSetup"))
        const enrol = findChild(p, "faceEnrolSheet")
        tryVerify(() => enrol.presented)
        wait(400)
        mouseClick(findChild(enrol, "enrolPrimary"))
        tryCompare(enrol, "step", "error", 2000)
        compare(findChild(enrol, "enrolTitle").text, "Camera in use. Close the app that uses the camera and try again.")
        compare(findChild(enrol, "enrolPrimary").text, "Try Again")
        wait(300)
        mouseClick(findChild(enrol, "enrolCancel"))
        tryVerify(() => !enrol.presented, 3000)
        compare(AuthClient.enrolState, "idle")
        tryVerify(() => enrol.position > enrol.hiddenY - 0.5, 3000)
        // a scan in progress is cancelled and nothing is stored
        AuthClient.mockReset({ passcodeEnabled: true })
        AuthClient.verify("123456")
        tryVerify(() => AuthClient.hasToken, 2000)
        mouseClick(findChild(p, "faceSetup"))
        tryVerify(() => enrol.presented)
        wait(400)
        mouseClick(findChild(enrol, "enrolPrimary"))
        tryCompare(enrol, "step", "scan", 3000)
        mouseClick(findChild(enrol, "enrolCancel"))
        tryVerify(() => !enrol.presented, 3000)
        compare(AuthClient.enrolState, "idle")
        wait(2500)
        verify(!AuthClient.faceEnrolled)
        compare(AuthClient.enrolState, "idle")
    }

    function test_faceKeepReadySwitchFollowsTierDefault() {
        KitDevice.tier = "lite"
        PrefsStore.remove("face.prewarm")
        AuthClient.mockReset({ passcodeEnabled: true, faceEnrolled: true, faceEnabled: true })
        start()
        const p = openUnlocked()
        verify(findChild(p, "facePrewarm").visible)
        compare(sw(p, "facePrewarm").checked, false, "lite tier: off by default")
        tapSwitch(p, "facePrewarm")
        compare(PrefsStore.value("face.prewarm"), true)
        tapSwitch(p, "facePrewarm")
        compare(PrefsStore.value("face.prewarm"), false)
        PrefsStore.remove("face.prewarm")
        KitDevice.tier = "full"
    }

    function test_faceResetAndRequireBlinkNeedsAToken() {
        AuthClient.mockReset({ passcodeEnabled: true, faceEnrolled: true, faceEnabled: true, requireBlink: true })
        start()
        const p = openUnlocked()
        const sheet = findChild(p, "passcodeSheet")
        verify(findChild(p, "faceToggle").checked)
        verify(findChild(p, "requireBlink").checked)
        verify(!findChild(p, "requireAfterRow").visible)     // face on: the shell decides
        // Require Blink off lowers security: the passcode first
        AuthClient.forgetToken()
        tapSwitch(p, "requireBlink")
        pad(sheet)
        compare(sheet.mode, "unlock")
        verify(AuthClient.requireBlink)
        code(sheet, "123456")
        tryVerify(() => !AuthClient.requireBlink, 3000)
        tryVerify(() => !sheet.presented)
        tryVerify(() => sheet.position > sheet.hiddenY - 0.5, 3000)
        verify(!findChild(p, "requireBlink").checked)
        // cancelling the prompt springs the switch back
        AuthClient.forgetToken()
        tapSwitch(p, "openOnMatch")
        pad(sheet)
        wait(300)
        mouseClick(findChild(sheet, "passcodeCancel"))
        tryVerify(() => !sheet.presented)
        tryVerify(() => !findChild(p, "openOnMatch").checked)
        verify(!AuthClient.openOnMatch)
        compare(nav.currentPage, p)                      // only the entry prompt leaves the page
        tryVerify(() => sheet.position > sheet.hiddenY - 0.5, 3000)
        // Phone Unlock off needs no token
        tapSwitch(p, "faceToggle")
        tryVerify(() => !AuthClient.faceEnabled, 3000)
        verify(!sheet.presented)
        // Reset: alert, passcode, gone
        mouseClick(findChild(p, "faceReset"))
        alertAction(findChild(p, "resetAlert"), 1)
        pad(sheet)
        code(sheet, "123456")
        tryVerify(() => !AuthClient.faceEnrolled, 3000)
        tryVerify(() => findChild(p, "faceSetup").visible)
        verify(!findChild(p, "faceReset").visible)
    }

    function test_requirePasscodeAfterIsStored() {
        AuthClient.mockReset({ passcodeEnabled: true })
        start()
        const p = openUnlocked()
        const sheet = findChild(p, "passcodeSheet")
        const row = findChild(p, "requireAfterRow")
        verify(row.visible)
        compare(row.currentText, "Immediately")
        row.picked("300")
        tryCompare(row, "currentText", "After 5 minutes", 2000)
        compare(PrefsStore.value("lock.requirePasscodeAfter", 0), 300)
        // loosening it again without a token asks first; tightening never does
        AuthClient.forgetToken()
        row.picked("3600")
        pad(sheet)
        wait(300)
        mouseClick(findChild(sheet, "passcodeCancel"))
        tryVerify(() => !sheet.presented)
        compare(PrefsStore.value("lock.requirePasscodeAfter", 0), 300)
        row.picked("60")
        tryCompare(row, "currentText", "After 1 minute", 2000)
        compare(PrefsStore.value("lock.requirePasscodeAfter", 0), 60)
        compare(findChild(p, "delayFooter").text,
                "After 5 wrong attempts the phone waits 1 minute, then 5 minutes, then 15 minutes, then up to an hour.")
    }

    function test_faceDeepLinkAsksForThePasscode() {
        AuthClient.mockReset({ passcodeEnabled: true })
        start()
        DeepLink.request("tessera-settings://faceunlock")
        tryCompare(nav.currentPage, "objectName", "passcodePage", 3000)
        const sheet = findChild(nav.currentPage, "passcodeSheet")
        tryVerify(() => sheet.presented)
        compare(sheet.mode, "unlock")
    }
}
