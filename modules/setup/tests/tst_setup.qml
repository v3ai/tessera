import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Setup

Item {
    id: root
    width: 393
    height: 851

    SetupAssistant { id: setup; anchors.fill: parent }

    // Stand-in for services' PasscodeAuth (docs/specs/biometrics.md 3.6): the account password
    // is `code`; changeCode answers asynchronously like the real helper.
    QtObject {
        id: fakeAuth
        property string code: "147147"
        property var calls: []
        signal changeFinished(bool ok, string error)
        function changeCode(oldCode, newCode, kind) {
            calls = calls.concat([oldCode + ">" + newCode + ":" + kind])
            authReply.ok = oldCode === code
            authReply.error = authReply.ok ? "" : "wrongOld"
            if (authReply.ok)
                code = newCode
            authReply.restart()
        }
    }
    Timer {
        id: authReply
        interval: 120
        property bool ok
        property string error
        onTriggered: fakeAuth.changeFinished(ok, error)
    }
    Component { id: assistantComponent; SetupAssistant {} }

    TestCase {
        name: "Setup"
        when: windowShown

        property var savedNet

        function init() {
            ShellState.reset()
            savedNet = { connected: Network.wifiConnected, enabled: Network.wifiEnabled }
            Network.wifiEnabled = true
            Network.connectToNetwork("Home Network")
            tryCompare(Network, "wifiSsid", "Home Network")
            ShellState.setupComplete = false
            setup.passcodeStepEnabled = true
            setup.store.complete = false
            setup.store.clearPasscode()
            fakeAuth.code = "147147"
            fakeAuth.calls = []
            setup.store.passcodeAuth = fakeAuth
            page("page_passcode").codeSet = false
            page("page_passcode").askOld = false
            page("page_passcode").reset()
            setup.store.appearance = "light"
            tryCompare(setup, "position", 0)
            wait(30) // let the positioners lay out after the page became visible
        }
        function cleanup() {
            authReply.stop()
            setup.store.passcodeAuth = null
            Network.wifiConnected = savedNet.connected
            Network.wifiEnabled = savedNet.enabled
            ShellState.reset()
        }

        function page(name) { return findChild(setup, name) }
        function tapItem(item) {
            verify(item, "item exists")
            var p = item.mapToItem(root, item.width / 2, item.height / 2)
            mouseClick(root, p.x, p.y)
        }
        function tapIn(pageName, objectName) {
            var item = findChild(page(pageName), objectName)
            verify(item, objectName + " in " + pageName)
            tapItem(item)
        }
        function goTo(n) {
            setup.goTo(n)
            tryCompare(setup, "position", n)
            wait(30) // positioners lay out lazily once a page becomes visible
        }
        function typeCode(digits) {
            verify(waitForPolish(root.Window.window, 2000 * Session.timeoutScale), "passcode page laid out")
            for (var i = 0; i < digits.length; ++i)
                tapIn("page_passcode", "key" + digits[i])
        }
        // The password chosen when installing (asked only when the install default is refused, or
        // to change a code set in this run), then Next.
        function enterOld(code, nextPhase) {
            var pp = page("page_passcode")
            compare(pp.phase, "old")
            wait(50) // the keypad grid lays out lazily when it becomes visible again
            typeCode(code)
            compare(pp.entry, code)
            compare(findChild(pp, "oldField").text, code)   // bullets in the field
            var next = findChild(pp, "primary")
            tryVerify(function() { return next.visible && next.enabled && next.height > 0 })
            wait(50) // the button column lays out lazily after the phase change
            tapItem(next)
            compare(pp.phase, nextPhase === undefined ? "create" : nextPhase)
        }

        function test_shownUntilComplete() {
            verify(setup.visible)
            verify(findChild(setup, "page_hello") !== null, "pages exist while setup is incomplete")
            compare(setup.step, 0)
            compare(findChild(setup, "brand").text, Session.productName)
            compare(Session.productName, "Vera")
            verify(findChild(setup, "brandMark") === null, "no logo mark on the greeting, only the name")
            tapIn("page_hello", "getStarted")
            compare(setup.step, 1)
            tryCompare(setup, "position", 1)
            goTo(setup.stepDone)
            tapIn("page_done", "finish")
            verify(ShellState.setupComplete)
            verify(setup.store.complete)
            tryVerify(function() { return !setup.visible })
            // the ~1200 items of the pages are dropped once the exit animation has ended
            tryVerify(function() { return findChild(setup, "page_hello") === null && findChild(setup, "greeting") === null })
            verify(setup.autoTimer !== null)
        }

        function test_restartsAtGreetingWhenSetUpAgain() {
            goTo(setup.stepDone)
            setup.finish()
            tryVerify(function() { return !setup.visible })
            tryVerify(function() { return findChild(setup, "page_hello") === null })
            ShellState.setupComplete = false
            verify(setup.visible)
            verify(findChild(setup, "page_hello") !== null, "pages are rebuilt")
            compare(setup.step, 0)
            compare(setup.position, 0)
            compare(setup.opacity, 1)
        }

        function test_greetingCyclesLanguages() {
            var g = findChild(setup, "greeting")
            compare(g.currentText, "Hello")
            g.hold = 100
            tryVerify(function() { return g.currentText !== "Hello" }, 3000)
            verify(g.currentText.length > 0)
            g.hold = 1900
        }

        function test_passcodeStepSkippedUntilEnforced() {
            setup.passcodeStepEnabled = false
            goTo(setup.stepWifi)
            setup.next()
            tryCompare(setup, "step", setup.stepAppearance)
            setup.back()
            tryCompare(setup, "step", setup.stepWifi)
        }

        function test_storeCompleteRestoresShellState() {
            setup.store.complete = true
            ShellState.setupComplete = false
            setup.syncFromStore()
            verify(ShellState.setupComplete)
        }

        function test_autoAppearanceFollowsScheduleAfterSetup() {
            setup.store.complete = true
            setup.store.appearance = "auto"
            ShellState.setupComplete = true
            verify(setup.autoTimer.running)
            setup.store.complete = false
        }

        function test_greetingStopsOffPage() {
            goTo(setup.stepLanguage)
            var g = findChild(setup, "greeting")
            var t = g.currentText
            g.hold = 100
            wait(1500)
            g.hold = 1900
            compare(g.currentText, t)
        }

        function test_backButtonAndSpring() {
            goTo(1)
            tapIn("page_language", "back")
            compare(setup.step, 0)
            // spring in flight: position is between the pages at some point or already arrived
            tryCompare(setup, "position", 0)
            // no back on the first page
            verify(!findChild(page("page_hello"), "back").visible)
            setup.back()
            compare(setup.step, 0)
        }

        function test_pageTransitionIsInterruptible() {
            setup.next()
            wait(60)
            var mid = setup.position
            verify(mid > 0 && mid < 1, "mid-flight " + mid)
            setup.back() // reverse while moving: no jump
            verify(Math.abs(setup.position - mid) < 0.3)
            tryCompare(setup, "position", 0)
        }

        function test_edgeDragFollowsFingerAndGoesBack() {
            goTo(2)
            mousePress(root, 6, 400)
            mouseMove(root, 100, 402)
            mouseMove(root, 197, 404)
            mouseMove(root, 200, 404)
            verify(setup.dragging)
            verify(Math.abs(setup.position - (2 - 194 / 393)) < 0.12, "1:1 tracking " + setup.position)
            mouseMove(root, 330, 404)
            mouseRelease(root, 330, 404)
            compare(setup.step, 1)
            tryCompare(setup, "position", 1)
        }

        function test_edgeDragSnapsBackWhenShort() {
            goTo(2)
            mousePress(root, 6, 400)
            mouseMove(root, 40, 400, 120)
            mouseMove(root, 70, 400, 300)
            wait(150)
            mouseRelease(root, 70, 400)
            compare(setup.step, 2)
            tryCompare(setup, "position", 2)
        }

        function test_languageAndRegion() {
            goTo(1)
            compare(setup.store.language, "en")
            tapIn("page_language", "lang_de") 
            compare(setup.store.language, "de")
            var de = findChild(page("page_language"), "region_DE")
            var fl = findChild(page("page_language"), "languageList")
            fl.contentY = de.mapToItem(fl.contentItem, 0, 0).y - 100
            tapItem(de)
            compare(setup.store.region, "DE")
            var list = findChild(page("page_language"), "languageList")
            verify(list.contentHeight > list.height) // scrollable
        }

        function test_wifiSecuredNetworkNeedsPassword() {
            goTo(2)
            Network.wifiConnected = false
            var wp = page("page_wifi")
            tapIn("page_wifi", "ap_Neighbour 5G")
            tryVerify(function() { return wp.sheetOpen && wp.sheetSettled })
            var join = findChild(wp, "join")
            verify(!join.enabled)
            wp.passwordField.text = "short"
            verify(!join.enabled)
            wp.passwordField.text = "correct horse"
            verify(join.enabled)
            tapItem(join)
            tryVerify(function() { return !wp.sheetOpen })
            tryCompare(Network, "wifiSsid", "Neighbour 5G")
            verify(Network.wifiConnected)
            compare(wp.passwordField.text, "") // never kept around
        }

        // The whole flow as a finger does it: pick a secured network, tap into the password box
        // (also near its edge, outside the text line), type with keys, tap around the card
        // and next to it (the sheet stays, the typed text too), join with Return.
        function test_wifiJoinSecuredNetworkByTouch() {
            goTo(setup.stepWifi)
            Network.forget("Neighbour 5G")
            Network.wifiConnected = false
            var wp = page("page_wifi")
            verify(waitForPolish(root.Window.window, 2000 * Session.timeoutScale), "wifi list laid out")
            tapIn("page_wifi", "ap_Neighbour 5G")
            tryVerify(function() { return wp.sheetOpen && wp.sheetSettled })
            var field = wp.passwordField
            verify(field.activeFocus, "the password field takes focus when the sheet opens")

            field.focus = false
            var box = field.parent
            var edge = box.mapToItem(root, box.width / 3, 3) // top edge of the rounded box
            mouseClick(root, edge.x, edge.y)
            verify(wp.sheetOpen, "a tap on the field box keeps the sheet open")
            verify(field.activeFocus, "a tap on the field box focuses the field")

            keyClick(Qt.Key_S)
            keyClick(Qt.Key_E)
            keyClick(Qt.Key_C)
            keyClick(Qt.Key_R)
            keyClick(Qt.Key_E)
            keyClick(Qt.Key_T)
            keyClick(Qt.Key_9)
            keyClick(Qt.Key_9)
            compare(field.text, "secret99")
            verify(findChild(wp, "join").enabled)

            var card = findChild(wp, "join").parent.parent.parent // Row > Column > card
            var cardCorner = card.mapToItem(root, 6, card.height - 6)
            mouseClick(root, cardCorner.x, cardCorner.y)
            var below = card.mapToItem(root, card.width / 2, card.height + 40)
            mouseClick(root, below.x, below.y)
            wait(100)
            verify(wp.sheetOpen, "taps on the card or the dimmer do not close the sheet")
            compare(field.text, "secret99", "nor drop the typed password")

            field.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryVerify(function() { return !wp.sheetOpen })
            tryCompare(Network, "wifiSsid", "Neighbour 5G")
            verify(Network.wifiConnected)
            compare(wp.errorText, "")
            compare(field.text, "")
            var primary = findChild(wp, "primary")
            tryVerify(function() { return primary.visible && primary.enabled && primary.height > 0 && !findChild(wp, "passwordSheet").visible })
            wait(50) // the button column lays out lazily once Continue appears
            tapItem(primary) // Continue
            compare(setup.step, setup.stepWifi + 1)
        }

        // An open network that cannot be joined says so on the page (there is no sheet).
        function test_wifiOpenNetworkFailureIsShown() {
            goTo(setup.stepWifi)
            Network.wifiConnected = false
            var wp = page("page_wifi")
            var status = findChild(wp, "wifiStatus")
            verify(!status.visible)
            wp.select({ ssid: "Gone Away", secured: false, connected: false })
            verify(!wp.sheetOpen)
            tryVerify(function() { return wp.errorText.length > 0 })
            verify(status.visible, "the error shows on the page")
            compare(status.text, wp.errorText)
            verify(!wp.joining)
        }

        function test_wifiOpenNetworkJoinsDirectly() {
            goTo(2)
            Network.wifiConnected = false
            tapIn("page_wifi", "ap_Cafe Guest")
            compare(Network.wifiSsid, "Cafe Guest")
            verify(!page("page_wifi").sheetOpen)
        }

        function test_wifiCancelAndSkip() {
            goTo(2)
            Network.wifiConnected = false
            var wp = page("page_wifi")
            tapIn("page_wifi", "ap_Neighbour 5G")
            tryVerify(function() { return wp.sheetOpen && wp.sheetSettled })
            tapIn("page_wifi", "cancel")
            tryVerify(function() { return !wp.sheetOpen })
            verify(Network.wifiSsid !== "Neighbour 5G")
            tapIn("page_wifi", "secondary") // Set Up Later
            compare(setup.step, 3)
        }

        function test_wifiContinueWhenConnected() {
            goTo(2)
            var primary = findChild(page("page_wifi"), "primary")
            verify(primary.visible)
            tapItem(primary)
            compare(setup.step, 3)
        }

        // SU-1: new code -> confirm -> PasscodeAuth.changeCode with the install password, which
        // nobody types; 4 digits by default; no record written.
        function test_passcodeChangesAccountPassword() {
            goTo(3)
            var pp = page("page_passcode")
            compare(pp.phase, "create")
            compare(findChild(pp, "title").text, "Create a Passcode")
            compare(pp.newKind, "digits")
            compare(pp.newLength, 4)
            compare(countDots(pp), 4)
            verify(!findChild(pp, "oldFieldBox").visible, "no install password asked")
            verify(!findChild(pp, "primary").visible, "no Next for a fixed length")
            typeCode("4829")
            tryCompare(pp, "phase", "confirm")
            compare(pp.entry, "")
            typeCode("4829")
            tryCompare(pp, "phase", "saving")
            compare(fakeAuth.calls, ["147147>4829:digits"])
            // keys are ignored while the change runs
            tapIn("page_passcode", "key1")
            compare(pp.entry, "4829")
            tryCompare(pp, "phase", "set")
            compare(Haptics.lastEvent, "notification-success")
            compare(fakeAuth.code, "4829")
            compare(countDots(pp), 4)
            verify(!setup.store.passcodeSet, "no pbkdf2 record")
            verify(findChild(pp, "faceLater").visible)
            verify(findChild(pp, "subtitle").text.indexOf("password of this phone's account") >= 0)
            var cont = findChild(pp, "primary")
            tryVerify(function() { return cont.visible && cont.height > 0 })
            wait(50)
            tapIn("page_passcode", "primary") // Continue
            compare(setup.step, 4)
        }

        // Installed with another password: the default is refused, the page asks for the password
        // once (no error: nothing was typed wrong) and sets the code already chosen.
        function test_otherInstallPasswordAskedOnce() {
            fakeAuth.code = "246802"
            goTo(3)
            var pp = page("page_passcode")
            typeCode("4829")
            tryCompare(pp, "phase", "confirm")
            typeCode("4829")
            tryCompare(pp, "phase", "old", 3000)
            compare(pp.message, "")
            compare(findChild(pp, "title").text, "Enter Password")
            verify(findChild(pp, "subtitle").text.indexOf("finish") >= 0)
            compare(pp.pendingCode, "4829")
            // a wrong password: asked again, the chosen code is kept
            enterOld("111111", "saving")
            tryCompare(pp, "phase", "old", 3000)
            compare(pp.message, "That password is not correct. Try again.")
            compare(Haptics.lastEvent, "notification-error")
            compare(pp.pendingCode, "4829")
            compare(fakeAuth.code, "246802")
            // the right one sets the code without typing it again
            enterOld("246802", "saving")
            tryCompare(pp, "phase", "set", 3000)
            compare(fakeAuth.code, "4829")
            compare(fakeAuth.calls, ["147147>4829:digits", "111111>4829:digits", "246802>4829:digits"])
            compare(countDots(pp), 4)
        }

        function test_passcodeMismatchRestarts() {
            goTo(3)
            var pp = page("page_passcode")
            typeCode("1111")
            tryCompare(pp, "phase", "confirm")
            typeCode("1112")
            tryCompare(pp, "phase", "create")
            verify(pp.message.length > 0)
            compare(fakeAuth.calls.length, 0)
            compare(pp.oldCode, "147147")
            compare(pp.newLength, 4)
        }

        function test_passcodeDeleteAndLimit() {
            goTo(3)
            var pp = page("page_passcode")
            typeCode("123")
            compare(pp.entry, "123")
            tapIn("page_passcode", "keyDelete")
            compare(pp.entry, "12")
            tapIn("page_passcode", "keyDelete")
            tapIn("page_passcode", "keyDelete")
            tapIn("page_passcode", "keyDelete") // empty: no-op
            compare(pp.entry, "")
            // a 6-digit code stops at six digits
            chooseOption(pp, "passcodeOption6")
            typeCode("12345")
            compare(pp.entry, "12345")
            tapIn("page_passcode", "keyDelete")
            compare(pp.entry, "1234")
        }

        // Install passwords may have letters: the keyboard enters them.
        function test_installPasswordWithKeyboard() {
            fakeAuth.code = "fp4pass"
            goTo(3)
            var pp = page("page_passcode")
            typeCode("2468")
            tryCompare(pp, "phase", "confirm")
            typeCode("2468")
            tryCompare(pp, "phase", "old", 3000)
            var link = findChild(pp, "useKeyboard")
            tryVerify(function() { return link.visible })
            compare(link.text, "Use Keyboard")
            verify(waitForPolish(root.Window.window, 2000 * Session.timeoutScale), "passcode page laid out")
            tapItem(link)
            verify(pp.keyboardMode)
            var field = findChild(pp, "oldField")
            verify(field.activeFocus)
            verify(!findChild(pp, "keypad").visible)
            compare(field.echoMode, TextInput.Password)
            keyClick(Qt.Key_F)
            keyClick(Qt.Key_P)
            keyClick(Qt.Key_4)
            keyClick(Qt.Key_P)
            keyClick(Qt.Key_A)
            keyClick(Qt.Key_S)
            keyClick(Qt.Key_S)
            compare(pp.entry, "fp4pass")
            keyClick(Qt.Key_Return)
            verify(!pp.keyboardMode)
            tryCompare(pp, "phase", "set", 3000)
            compare(fakeAuth.calls, ["147147>2468:digits", "fp4pass>2468:digits"])
        }

        function countDots(pp) {
            var row = findChild(pp, "dots")
            var n = 0
            for (var i = 0; i < row.children.length; ++i)
                if (row.children[i].radius === 7)
                    ++n
            return n
        }
        function chooseOption(pp, name) {
            var link = findChild(pp, "passcodeOptions")
            verify(link.visible && link.opacity > 0, "Passcode Options offered")
            // the column lays out again after a phase change (polish) before the link has its place
            verify(waitForPolish(root.Window.window, 2000 * Session.timeoutScale), "passcode page laid out")
            tapItem(link)
            var sheet = findChild(pp, "passcodeOptionsSheet")
            tryVerify(function() { return sheet.shown && sheet.visible })
            wait(400) // the sheet springs in
            verify(findChild(sheet, "passcodeOptionsMessage").text.indexOf("sudo") >= 0)
            tapItem(findChild(sheet, name))
            tryVerify(function() { return !sheet.visible }, 3000)
        }

        // 4 digits is the default: 4 dots, the 4th digit moves on (no button); 6-Digit Numeric Code
        // and back to 4-Digit through Passcode Options.
        function test_fourDigitPasscode() {
            goTo(3)
            var pp = page("page_passcode")
            compare(countDots(pp), 4)
            chooseOption(pp, "passcodeOption6")
            compare(pp.newLength, 6)
            compare(countDots(pp), 6)
            chooseOption(pp, "passcodeOption4")
            compare(pp.newKind, "digits")
            compare(pp.newLength, 4)
            compare(countDots(pp), 4)
            verify(!findChild(pp, "primary").visible, "no Next for a fixed length")
            compare(pp.entry, "")                   // the tap on the sheet reached nothing below it
            typeCode("258")
            wait(250)
            compare(pp.phase, "create")
            typeCode("0")
            tryCompare(pp, "phase", "confirm")
            compare(findChild(pp, "subtitle").text, "Enter the same four digits again.")
            verify(findChild(pp, "passcodeOptions").opacity === 0, "options only before the first digit")
            typeCode("2580")
            tryCompare(pp, "phase", "set", 3000)
            compare(fakeAuth.calls, ["147147>2580:digits"])
            compare(fakeAuth.code, "2580")
            compare(countDots(pp), 4)
        }

        // A 4-digit mismatch goes back to a new 4-digit code (the format is kept); the sheet's
        // Cancel keeps the format; 6 digits can be chosen again.
        function test_passcodeOptionsCancelAndBackToSix() {
            goTo(3)
            var pp = page("page_passcode")
            chooseOption(pp, "passcodeOption4")
            typeCode("2580")
            tryCompare(pp, "phase", "confirm")
            typeCode("2581")
            tryCompare(pp, "phase", "create")
            compare(pp.newLength, 4)
            chooseOption(pp, "passcodeOptionsCancel")
            compare(pp.newLength, 4)
            chooseOption(pp, "passcodeOption6")
            compare(pp.newLength, 6)
            compare(countDots(pp), 6)
            typeCode("482913")
            tryCompare(pp, "phase", "confirm")
            typeCode("482913")
            tryCompare(pp, "phase", "set", 3000)
            compare(fakeAuth.calls, ["147147>482913:digits"])
        }

        // Custom Numeric Code: Next submits (4..32 digits), kind "custom".
        function test_customPasscode() {
            goTo(3)
            var pp = page("page_passcode")
            chooseOption(pp, "passcodeOptionCustom")
            verify(pp.custom)
            var next = findChild(pp, "primary")
            tryVerify(function() { return next.visible && next.height > 0 })
            verify(!next.enabled)
            typeCode("13579")
            compare(pp.entry, "13579")
            wait(250)
            compare(pp.phase, "create")      // no auto-submit
            verify(next.enabled)
            wait(50)
            tapItem(next)
            tryCompare(pp, "phase", "confirm")
            typeCode("13579")
            wait(50)
            tapItem(next)
            tryCompare(pp, "phase", "set", 3000)
            compare(fakeAuth.calls, ["147147>13579:custom"])
            compare(countDots(pp), 5)
        }

        function test_passcodeCanBeSkipped() {
            goTo(3)
            tapIn("page_passcode", "secondary") // Set Up Later
            compare(setup.step, 4)
            verify(!setup.store.passcodeSet)
            compare(fakeAuth.calls.length, 0)
        }

        function test_changePasscode() {
            goTo(3)
            var pp = page("page_passcode")
            typeCode("2223")
            tryCompare(pp, "phase", "confirm")
            typeCode("2223")
            tryCompare(pp, "phase", "set", 3000)
            tapIn("page_passcode", "secondary") // Change Passcode
            compare(pp.phase, "old")
            compare(findChild(pp, "title").text, "Enter Your Passcode")
            // the old password is now the passcode just set
            enterOld("2223")
            typeCode("4445")
            tryCompare(pp, "phase", "confirm")
            typeCode("4445")
            tryCompare(pp, "phase", "set", 3000)
            compare(fakeAuth.code, "4445")
            compare(fakeAuth.calls, ["147147>2223:digits", "2223>4445:digits"])
        }

        // Shown only when something can change the passcode (services' PasscodeAuth or a Registry entry).
        function test_passcodeStepFollowsBackend() {
            var a = createTemporaryObject(assistantComponent, root, { visible: false })
            verify(a !== null)
            compare(a.passcodeStepEnabled, a.store.passcodeAuth !== null)
            a.store.passcodeAuth = fakeAuth
            verify(a.passcodeStepEnabled)
        }

        function test_appearanceLive() {
            goTo(4)
            verify(!ShellState.darkMode)
            tapIn("page_appearance", "appearance_dark")
            verify(ShellState.darkMode)
            compare(setup.store.appearance, "dark")
            compare(page("page_appearance").selected, "dark")
            tapIn("page_appearance", "appearance_light")
            verify(!ShellState.darkMode)
            tapIn("page_appearance", "appearance_auto")
            compare(setup.store.appearance, "auto")
            compare(page("page_appearance").selected, "auto")
            // fake time is 10:30: day
            verify(!ShellState.darkMode)
            verify(setup.isNight(22))
            verify(setup.isNight(3))
            verify(!setup.isNight(12))
        }

        function test_reduceMotionSwitch() {
            goTo(5)
            verify(!ShellState.reduceMotion)
            tapIn("page_accessibility", "reduceMotion")
            verify(ShellState.reduceMotion)
            tapIn("page_accessibility", "reduceMotion")
            verify(!ShellState.reduceMotion)
        }

        function test_fullFlowViaButtons() {
            tapIn("page_hello", "getStarted")
            tryCompare(setup, "position", 1)
            tapIn("page_language", "primary")
            tryCompare(setup, "position", 2)
            tapIn("page_wifi", "primary")
            tryCompare(setup, "position", 3)
            tapIn("page_passcode", "secondary")
            tryCompare(setup, "position", 4)
            tapIn("page_appearance", "primary")
            tryCompare(setup, "position", 5)
            tapIn("page_accessibility", "primary")
            tryCompare(setup, "position", 6)
            verify(!ShellState.setupComplete)
            tapIn("page_done", "finish")
            verify(ShellState.setupComplete)
        }

        function test_inputBlockedFromPagesBelow() {
            // pages that are not current ignore touches
            goTo(1)
            verify(!page("page_wifi").enabled)
            verify(!page("page_hello").enabled)
            verify(page("page_language").enabled)
        }

        // Leaving while the password is being changed is blocked (Back, edge swipe, Set Up
        // Later); the result is recorded either way.
        function test_backWhileSavingIsBlocked() {
            goTo(3)
            var pp = page("page_passcode")
            typeCode("1234")
            tryCompare(pp, "phase", "confirm")
            typeCode("1234")
            tryCompare(pp, "phase", "saving")
            verify(setup.leaveBlocked)
            setup.back()
            compare(setup.step, 3)
            verify(!pp.interactive)
            tryCompare(pp, "phase", "set", 3000)
            verify(pp.codeSet)
            compare(fakeAuth.code, "1234")
            verify(!setup.leaveBlocked)
            setup.back()
            compare(setup.step, 2)
        }

        // Even if the page was left some other way, the result of the change is recorded.
        function test_resultRecordedWhenPageNotCurrent() {
            goTo(3)
            var pp = page("page_passcode")
            typeCode("1234")
            tryCompare(pp, "phase", "confirm")
            typeCode("1234")
            tryCompare(pp, "phase", "saving")
            setup.goTo(4)
            tryCompare(setup, "position", 4)
            tryCompare(pp, "phase", "set", 3000)
            verify(pp.codeSet)
            compare(pp.oldCode, "")
        }

        function test_cancelLabelAfterCodeSet() {
            goTo(3)
            var pp = page("page_passcode")
            compare(pp.secondaryText, "Set Up Later")
            typeCode("2223")
            tryCompare(pp, "phase", "confirm")
            typeCode("2223")
            tryCompare(pp, "phase", "set", 3000)
            tapIn("page_passcode", "secondary") // Change Passcode
            compare(pp.phase, "old")
            compare(pp.secondaryText, "Cancel")
            wait(50)
            tapIn("page_passcode", "secondary") // Cancel: back to the set code, page stays
            compare(pp.phase, "set")
            compare(setup.step, 3)
        }

        function test_optionsSheetMarksCurrentFormat() {
            goTo(3)
            var pp = page("page_passcode")
            function marked(name) { return findChild(pp, name).current }
            verify(marked("passcodeOption4"))
            verify(!marked("passcodeOption6"))
            pp.chooseFormat("digits", 6)
            verify(!marked("passcodeOption4"))
            verify(marked("passcodeOption6"))
            pp.chooseFormat("custom", 0)
            verify(marked("passcodeOptionCustom"))
        }

        // The keypad stays put between "Create" (long subtitle) and "Confirm" (short), and a long
        // custom code keeps its dots on the screen.
        function test_keypadFixedAndDotsFit() {
            goTo(3)
            var pp = page("page_passcode")
            var pad = findChild(pp, "keypad")
            var y0 = pad.mapToItem(root, 0, 0).y
            typeCode("1234")
            tryCompare(pp, "phase", "confirm")
            wait(50)
            compare(pad.mapToItem(root, 0, 0).y, y0)
            pp.chooseFormat("custom", 0)
            for (var i = 0; i < 32; ++i)
                pp.press("7")
            wait(50)
            var dots = findChild(pp, "dots")
            var left = dots.mapToItem(root, 0, 0).x
            verify(left >= 0 && left + dots.width <= root.width, "32 dots inside the screen: " + left + " " + dots.width)
        }
    }
}
