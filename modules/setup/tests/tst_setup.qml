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

    TestCase {
        name: "Setup"
        when: windowShown

        property var savedNet

        function init() {
            ShellState.reset()
            savedNet = { ssid: Network.wifiSsid, connected: Network.wifiConnected, enabled: Network.wifiEnabled }
            Network.wifiEnabled = true
            Network.wifiSsid = "Home Network"
            Network.wifiConnected = true
            ShellState.setupComplete = false
            setup.passcodeStepEnabled = true
            setup.store.complete = false
            setup.store.clearPasscode()
            setup.store.appearance = "light"
            tryCompare(setup, "position", 0)
            wait(30) // let the positioners lay out after the page became visible
        }
        function cleanup() {
            Network.wifiSsid = savedNet.ssid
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
            for (var i = 0; i < digits.length; ++i)
                tapIn("page_passcode", "key" + digits[i])
        }

        function test_shownUntilComplete() {
            verify(setup.visible)
            compare(setup.step, 0)
            tapIn("page_hello", "getStarted")
            compare(setup.step, 1)
            tryCompare(setup, "position", 1)
            goTo(setup.stepDone)
            tapIn("page_done", "finish")
            verify(ShellState.setupComplete)
            verify(setup.store.complete)
            tryVerify(function() { return !setup.visible })
        }

        function test_restartsAtGreetingWhenSetUpAgain() {
            goTo(setup.stepDone)
            setup.finish()
            tryVerify(function() { return !setup.visible })
            ShellState.setupComplete = false
            verify(setup.visible)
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
            Network.wifiSsid = ""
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
            compare(Network.wifiSsid, "Neighbour 5G")
            verify(Network.wifiConnected)
            compare(wp.passwordField.text, "") // never kept around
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

        function test_passcodeCreateConfirmStores() {
            goTo(3)
            var pp = page("page_passcode")
            compare(pp.phase, "create")
            typeCode("482913")
            tryCompare(pp, "phase", "confirm")
            compare(pp.entry, "")
            typeCode("482913")
            tryCompare(pp, "phase", "set")
            verify(setup.store.passcodeSet)
            verify(setup.store.verifyPasscode("482913"))
            verify(!setup.store.verifyPasscode("482914"))
            var cont = findChild(pp, "primary")
            tryVerify(function() { return cont.visible && cont.height > 0 })
            wait(50)
            tapIn("page_passcode", "primary") // Continue
            compare(setup.step, 4)
        }

        function test_passcodeMismatchRestarts() {
            goTo(3)
            var pp = page("page_passcode")
            typeCode("111111")
            tryCompare(pp, "phase", "confirm")
            typeCode("111112")
            tryCompare(pp, "phase", "create")
            verify(!setup.store.passcodeSet)
            verify(pp.message.length > 0)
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
        }

        function test_passcodeCanBeSkipped() {
            goTo(3)
            tapIn("page_passcode", "secondary") // Set Up Later
            compare(setup.step, 4)
            verify(!setup.store.passcodeSet)
        }

        function test_changePasscode() {
            goTo(3)
            typeCode("222333")
            tryCompare(page("page_passcode"), "phase", "confirm")
            typeCode("222333")
            tryCompare(page("page_passcode"), "phase", "set")
            tapIn("page_passcode", "secondary") // Change Passcode
            compare(page("page_passcode").phase, "create")
            verify(!setup.store.passcodeSet)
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
    }
}
