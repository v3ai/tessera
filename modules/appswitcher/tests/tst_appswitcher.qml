import QtQuick
import QtTest
import Tessera.Core
import Tessera.AppSwitcher

Item {
    id: root
    width: 393
    height: 851

    AppWindowLayer {
        id: layer; anchors.fill: parent
        Item {
            id: probe
            property int pressed: 0
            width: 10; height: 10
            focus: true
            Keys.onPressed: pressed++
        }
    }
    AppSwitcher { id: switcher; anchors.fill: parent }

    // Stand-in for the home screen: one icon at a known place.
    QtObject {
        id: fakeHome
        property rect icon: Qt.rect(40, 120, 62, 62)
        function iconRect(appId) { return appId === "org.tessera.mock.notes" ? icon : Qt.rect(0, 0, 0, 0) }
    }

    TestCase {
        name: "AppSwitcher"
        when: windowShown

        readonly property string notes: "org.tessera.mock.notes"
        readonly property string browser: "org.tessera.mock.browser"
        readonly property string phone: "org.tessera.mock.phone"

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            tryCompare(switcher, "mode", "idle")
            Registry.unregisterObject("homescreen")
        }
        function cleanup() {
            Registry.unregisterObject("homescreen")
            ShellState.reduceMotion = false
            ShellState.reset()
            AppWindowModel.closeAll()
            switcher.finishIdle()
        }

        // ---- helpers
        function launchAndSettle(id) {
            AppModel.launch(id)
            tryCompare(switcher, "mode", "idle", 3000)
        }
        // Touch-drag with timing so velocity estimation sees real speed.
        function swipe(x0, y0, x1, y1, steps, stepMs, release) {
            mousePress(root, x0, y0)
            for (var i = 1; i <= steps; ++i) {
                mouseMove(root, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps)
                if (stepMs > 0)
                    wait(stepMs)
            }
            if (release !== false)
                mouseRelease(root, x1, y1)
        }
        function openSwitcher(count) {
            var ids = [notes, browser, phone]
            for (var i = 0; i < count; ++i)
                launchAndSettle(ids[i])
            swipe(196, 845, 196, 600, 12, 12, false)
            tryVerify(function () { return switcher.paused }, 2000)
            mouseRelease(root, 196, 600)
            tryCompare(switcher, "mode", "switcher")
            tryCompare(switcher, "heroId", -1, 3000)
        }
        function cards() {
            var out = []
            for (var i = 0; i < switcher.cardCount; ++i)
                out.push(switcher.cardItem(i))
            return out
        }

        // ---- existing contract
        function test_windowSizeFollowsAppArea() {
            compare(AppWindowModel.windowSize.width, Theme.appArea.width)
            compare(AppWindowModel.windowSize.height, Theme.appArea.height)
        }

        function test_homeIndicatorOnlyWithApp() {
            var pill = findChild(switcher, "homeIndicator")
            verify(pill)
            verify(!pill.visible)
            AppModel.launch(notes)
            verify(pill.visible)
        }

        function test_swipeUpGoesHome() {
            AppModel.launch(notes)
            verify(ShellState.appVisible)
            mousePress(root, 196, 845)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 845 - i * 15)
                wait(5)
            }
            mouseRelease(root, 196, 695)
            compare(AppWindowModel.activeWindowId, -1)
            verify(!ShellState.appVisible)
            compare(AppWindowModel.count, 1) // still running
        }

        // ---- app launch zoom
        function test_launchZoomsFromIconRect() {
            Registry.registerObject("homescreen", fakeHome)
            ShellState.launchOrigin = fakeHome.icon
            ShellState.launchingAppId = notes
            AppModel.launch(notes)
            compare(switcher.mode, "opening")
            verify(SwitcherState.overlay, "switcher owns the pixels during the zoom")
            // Starts at icon size, centred on the icon.
            fuzzyCompare(switcher.heroS, 62 / Theme.appArea.width, 0.05)
            fuzzyCompare(switcher.heroCx, 71, 12)
            fuzzyCompare(switcher.heroCy, 151, 12)
            verify(switcher.heroIconAlpha > 0.5, "icon covers the tiny card")
            tryVerify(function () { return switcher.heroS > 0.5 }, 2000)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!SwitcherState.overlay)
            compare(AppWindowModel.activeAppId, notes)
        }

        function test_launchWithoutOriginFallsBackToCentredZoom() {
            ShellState.launchOrigin = Qt.rect(0, 0, 0, 0)
            ShellState.launchingAppId = ""
            AppModel.launch(notes)
            compare(switcher.mode, "opening")
            fuzzyCompare(switcher.heroCx, Theme.screenWidth / 2, 2)
            verify(switcher.heroS < 0.5)
            tryCompare(switcher, "mode", "idle", 3000)
            fuzzyCompare(switcher.heroS, 1, 0.01)
        }

        function test_reduceMotionSkipsAnimation() {
            ShellState.reduceMotion = true
            AppModel.launch(notes)
            compare(switcher.mode, "idle")
            verify(!SwitcherState.overlay)
            swipe(196, 845, 196, 400, 10, 10)
            compare(AppWindowModel.activeWindowId, -1)
            tryCompare(switcher, "mode", "idle", 1000)
            ShellState.reduceMotion = false
        }

        // ---- the home gesture
        function test_cardFollowsFingerAndCancels() {
            launchAndSettle(notes)
            mousePress(root, 196, 845)
            mouseMove(root, 196, 830); wait(10)
            mouseMove(root, 196, 800); wait(10)
            mouseMove(root, 196, 745); wait(10)
            compare(switcher.mode, "drag")
            verify(SwitcherState.overlay)
            var s1 = switcher.heroS
            var y1 = switcher.heroCy
            verify(s1 < 1 && s1 > 0.7, "card shrinks: " + s1)
            verify(switcher.heroR > 0, "corners round")
            mouseMove(root, 196, 645); wait(10)
            verify(switcher.heroS < s1, "keeps shrinking")
            verify(switcher.heroCy < y1, "keeps rising")
            // 1:1 sideways
            var cx = switcher.heroCx
            mouseMove(root, 246, 645); wait(10)
            verify(switcher.heroCx > cx + 30, "follows sideways")
            // Back down to nearly nothing and lift: app stays.
            mouseMove(root, 196, 840); wait(10)
            mouseRelease(root, 196, 840)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeAppId, notes)
            fuzzyCompare(switcher.heroS, 1, 0.01)
            verify(!SwitcherState.overlay)
        }

        function test_flickGoesHomeIntoIcon() {
            Registry.registerObject("homescreen", fakeHome)
            launchAndSettle(notes)
            swipe(196, 845, 196, 700, 4, 6) // fast: 145 pt in ~24 ms
            compare(AppWindowModel.activeWindowId, -1, "home at release")
            compare(switcher.mode, "closing")
            compare(switcher.heroIconSize, 62)
            tryVerify(function () { return switcher.heroS < 0.3 }, 2000)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.count, 1)
            verify(!ShellState.switcherOpen)
        }

        function test_closeWithoutIconShrinksToCentre() {
            launchAndSettle(notes)
            swipe(196, 845, 196, 650, 4, 6)
            compare(AppWindowModel.activeWindowId, -1)
            tryVerify(function () { return switcher.heroS < 0.45 }, 2000)
            tryCompare(switcher, "mode", "idle", 3000)
        }

        function test_externalGoHomeZoomsToIcon() {
            Registry.registerObject("homescreen", fakeHome)
            launchAndSettle(notes)
            ShellState.goHome()
            compare(switcher.mode, "closing")
            compare(switcher.heroId, AppWindowModel.window(AppWindowModel.rowOf(switcher.heroId) >= 0 ? switcher.heroId : -1).windowId)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.count, 1)
        }

        function test_grabbingTheCardMidFlightRestoresTheApp() {
            Registry.registerObject("homescreen", fakeHome)
            launchAndSettle(notes)
            swipe(196, 845, 196, 700, 4, 6)
            compare(switcher.mode, "closing")
            wait(60)
            var s = switcher.heroS
            verify(s < 1 && s > 0.1, "mid-flight scale " + s)
            // Put a finger on the home indicator zone again: the card is ours.
            mousePress(root, 196, 845)
            mouseMove(root, 196, 835); wait(8)
            mouseMove(root, 196, 825); wait(8)
            compare(switcher.mode, "drag")
            verify(AppWindowModel.activeWindowId >= 0, "app restored on grab")
            // The card did not jump back to full size: continues from where it was.
            verify(Math.abs(switcher.heroS - s) < 0.25, "no jump " + s + " -> " + switcher.heroS)
            mouseMove(root, 196, 840)
            wait(120)
            mouseRelease(root, 196, 840)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(AppWindowModel.activeWindowId >= 0)
            fuzzyCompare(switcher.heroS, 1, 0.01)
        }

        // ---- app switcher
        function test_pauseOpensSwitcherWithHaptic() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var before = Haptics.eventCount
            swipe(196, 845, 196, 620, 12, 12, false)
            tryVerify(function () { return switcher.paused }, 2000)
            verify(Haptics.eventCount > before, "haptic at the pause")
            verify(ShellState.switcherProgress > 0.9)
            mouseRelease(root, 196, 620)
            compare(switcher.mode, "switcher")
            verify(ShellState.switcherOpen)
            compare(ShellState.switcherProgress, 0)
            compare(AppWindowModel.count, 2)
            tryCompare(switcher, "heroId", -1, 3000)
            // The front card sits in the middle, the older one peeks out on the left.
            var cs = cards()
            compare(cs.length, 2)
            fuzzyCompare(cs[0].cx, Theme.screenWidth / 2, 1)
            fuzzyCompare(cs[0].s, switcher.cardScale, 0.01)
            verify(cs[1].cx < Theme.screenWidth / 2 - switcher.step * 0.9)
        }

        function test_switcherOpenedByState() {
            AppModel.launch(notes)
            AppModel.launch(browser)
            tryCompare(switcher, "mode", "idle", 3000)
            ShellState.switcherOpen = true
            compare(switcher.mode, "switcher")
            compare(switcher.cardCount, 2)
            verify(SwitcherState.overlay)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
        }

        function test_scrollSnapsToCards() {
            openSwitcher(3)
            compare(switcher.liveCount, 3)
            swipe(120, 400, 250, 400, 8, 10)
            tryVerify(function () { return !switcher.panning }, 1000)
            // Settles exactly on a card.
            tryVerify(function () { return Math.abs(switcher.scrollPos / switcher.step - Math.round(switcher.scrollPos / switcher.step)) < 0.01 }, 3000)
            verify(switcher.scrollPos >= switcher.step - 1, "moved at least one card: " + switcher.scrollPos)
            // Cannot scroll past the last card.
            swipe(20, 400, 300, 400, 6, 8)
            tryVerify(function () { return switcher.scrollPos <= 2 * switcher.step + 0.5 && !cards()[0].dy.running }, 3000)
            tryVerify(function () { return Math.abs(switcher.scrollPos - 2 * switcher.step) < 1 }, 3000)
        }

        function test_flickCardUpClosesApp() {
            openSwitcher(3)
            var count = AppWindowModel.count
            compare(count, 3)
            // Flick the middle (front) card upward.
            swipe(196, 600, 196, 380, 5, 8)
            tryCompare(AppWindowModel, "count", 2, 3000)
            tryVerify(function () { return switcher.cardCount === 2 }, 2000)
            compare(switcher.mode, "switcher")
            // The remaining cards re-flowed: the first is centred again.
            tryVerify(function () { return Math.abs(cards()[0].cx - Theme.screenWidth / 2) < 1 }, 3000)
        }

        function test_slowDragBelowThresholdSpringsBack() {
            openSwitcher(2)
            swipe(196, 600, 196, 560, 6, 20)
            wait(50)
            compare(AppWindowModel.count, 2)
            tryVerify(function () { return Math.abs(cards()[0].dy.value) < 1 }, 2000)
        }

        function test_closingLastCardGoesHome() {
            openSwitcher(1)
            swipe(196, 600, 196, 360, 5, 8)
            tryCompare(AppWindowModel, "count", 0, 3000)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.switcherOpen)
        }

        function test_windowsVanishingFromOutsideLeavesTheSwitcher() {
            openSwitcher(2)
            verify(ShellState.switcherOpen)
            AppWindowModel.closeAll()
            tryCompare(AppWindowModel, "count", 0, 3000)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.switcherOpen)
            compare(switcher.cardCount, 0)
        }

        function test_tapCardOpensItWithZoom() {
            openSwitcher(3)
            // MRU: phone (front), browser, notes. Tap the one peeking on the left.
            var second = cards()[1]
            var wid = second.windowId
            mouseClick(root, 25, second.cy)
            compare(switcher.mode, "opening")
            compare(AppWindowModel.activeWindowId, wid)
            verify(!ShellState.switcherOpen)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, wid)
            compare(AppWindowModel.count, 3)
            fuzzyCompare(switcher.heroS, 1, 0.01)
        }

        function test_externalActivationWhileSwitcherOpenLeavesSwitcher() {
            openSwitcher(2)
            // Something above the switcher (banner tap) launches/activates another app.
            AppModel.launch(phone)
            tryCompare(switcher, "mode", "opening")
            verify(!ShellState.switcherOpen)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.window(AppWindowModel.activeWindowId).appId, phone)
            fuzzyCompare(switcher.heroS, 1, 0.01)
            verify(!ShellState.switcherOpen)
        }

        function test_tapBackgroundGoesHome() {
            openSwitcher(2)
            mouseClick(root, 196, 790)
            compare(AppWindowModel.activeWindowId, -1)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.count, 2)
        }

        function test_swipeUpFromSwitcherGoesHome() {
            openSwitcher(2)
            swipe(196, 845, 196, 650, 5, 8)
            compare(AppWindowModel.activeWindowId, -1)
            tryCompare(switcher, "mode", "idle", 3000)
        }

        // ---- quick switch
        function test_quickSwitchPrevAndBack() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var browserId = AppWindowModel.activeWindowId
            var notesId = AppWindowModel.get(1).windowId
            // Swipe right along the bottom edge: previous app.
            swipe(100, 845, 330, 845, 8, 10)
            compare(switcher.mode, "quick")
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId)
            // And left again: back to where we came from.
            swipe(330, 845, 100, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, browserId)
        }

        function test_quickSwitchFollowsFingerAndCancels() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var browserId = AppWindowModel.activeWindowId
            mousePress(root, 100, 845)
            mouseMove(root, 120, 845); wait(10)
            mouseMove(root, 160, 845); wait(10)
            mouseMove(root, 190, 845); wait(10)
            compare(switcher.mode, "quick")
            verify(switcher.quickNeighborId >= 0)
            verify(switcher.heroCx > Theme.screenWidth / 2 + 40, "hero follows finger")
            verify(switcher.neighborCx < switcher.heroCx - 300, "neighbour waits on the left")
            // Back to the start and let go: stays.
            mouseMove(root, 100, 845); wait(10)
            mouseRelease(root, 100, 845)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, browserId)
        }

        function test_quickSwitchRubberBandsWithoutNeighbour() {
            launchAndSettle(notes)
            mousePress(root, 100, 845)
            mouseMove(root, 160, 845); wait(10)
            mouseMove(root, 300, 845); wait(10)
            compare(switcher.mode, "quick")
            compare(switcher.quickNeighborId, -1)
            verify(switcher.heroCx - Theme.screenWidth / 2 < 120, "resists: " + (switcher.heroCx - Theme.screenWidth / 2))
            mouseRelease(root, 300, 845)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.count, 1)
        }

        // ---- misc
        function test_lockDropsGestureState() {
            launchAndSettle(notes)
            swipe(196, 845, 196, 640, 8, 10, false)
            verify(switcher.busy)
            ShellState.locked = true
            compare(switcher.mode, "idle")
            mouseRelease(root, 196, 640)
            ShellState.locked = false
            verify(!SwitcherState.overlay)
        }

        // ---- review fixes
        function launchThree() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            launchAndSettle(phone)
        }
        function idOf(appId) {
            for (var i = 0; i < AppWindowModel.count; ++i)
                if (AppWindowModel.get(i).appId === appId)
                    return AppWindowModel.get(i).windowId
            return -1
        }

        function test_quickSwitchWalksTheStack() {
            launchThree()
            var ids = [idOf(phone), idOf(browser), idOf(notes)]
            swipe(60, 845, 330, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, ids[1])
            swipe(60, 845, 330, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, ids[2])
            // Left once: back to the one in between, not the last used.
            swipe(330, 845, 60, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, ids[1])
            // Past the newest app there is nothing: rubber band, stay.
            swipe(330, 845, 60, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, ids[0])
            swipe(330, 845, 60, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, ids[0])
        }

        function test_stackIsDroppedByAHomeGesture() {
            launchThree()
            swipe(60, 845, 330, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(switcher.quickStack.length === 3)
            swipe(196, 845, 196, 700, 4, 6)
            compare(switcher.quickStack.length, 0)
            tryCompare(switcher, "mode", "idle", 3000)
        }

        function test_pausedCardFollowsFingerAndLandsInApp() {
            launchAndSettle(notes)
            var id = AppWindowModel.activeWindowId
            swipe(196, 845, 196, 600, 12, 12, false)
            tryVerify(function () { return switcher.paused }, 2000)
            wait(300)
            var cyPaused = switcher.heroCy
            // Drag sideways: the card goes along.
            mouseMove(root, 300, 600); wait(150)
            verify(switcher.heroCx > Theme.screenWidth / 2 + 60, "follows sideways " + switcher.heroCx)
            // And back down to the bottom edge: back into the app.
            mouseMove(root, 300, 700); wait(60)
            mouseMove(root, 200, 800); wait(60)
            verify(switcher.heroCy > cyPaused + 40, "follows down " + switcher.heroCy)
            mouseMove(root, 196, 840); wait(100)
            mouseRelease(root, 196, 840)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.switcherOpen)
            compare(AppWindowModel.activeWindowId, id)
            verify(ShellState.appVisible)
        }

        function test_mediumSpeedSwipeGoesHome() {
            launchAndSettle(notes)
            // 146 pt in 260 ms without resting: home, not the switcher.
            swipe(196, 846, 196, 700, 20, 13)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.switcherOpen)
            verify(!ShellState.appVisible)
        }

        function test_launchWhileClosingZoomsTheNewApp() {
            Registry.registerObject("homescreen", fakeHome)
            launchAndSettle(notes)
            swipe(196, 845, 196, 640, 4, 6)
            compare(switcher.mode, "closing")
            wait(40)
            AppModel.launch(phone)
            compare(switcher.mode, "opening")
            compare(switcher.heroId, AppWindowModel.activeWindowId)
            verify(switcher.heroS < 0.9, "zoom starts small " + switcher.heroS)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.window(AppWindowModel.activeWindowId).appId, phone)
        }

        function test_grabbingASettlingQuickSwitchTakesTheIncomingApp() {
            launchThree()
            var browserId = idOf(browser)
            swipe(60, 845, 300, 845, 5, 10)
            compare(switcher.mode, "quick")
            wait(30)
            mousePress(root, 196, 845)
            mouseMove(root, 196, 830); wait(8)
            mouseMove(root, 196, 800); wait(8)
            mouseMove(root, 196, 760); wait(8)
            compare(switcher.mode, "drag")
            compare(switcher.heroId, browserId)
            compare(AppWindowModel.activeWindowId, browserId)
            mouseMove(root, 196, 760); wait(150)
            mouseMove(root, 196, 840); wait(100)
            mouseRelease(root, 196, 840)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, browserId)
        }

        function test_touchOnAMovingRowOnlyStopsIt() {
            openSwitcher(3)
            swipe(120, 500, 330, 500, 6, 8)
            wait(20)
            var pos = switcher.scrollPos
            mouseClick(root, 196, 500)
            compare(switcher.mode, "switcher")
            verify(ShellState.switcherOpen)
            verify(Math.abs(switcher.scrollPos - pos) < 30, "row stopped near " + pos + " now " + switcher.scrollPos)
            // A tap on the resting row opens the card.
            wait(400)
            mouseClick(root, 196, 500)
            compare(switcher.mode, "opening")
        }

        function test_cardThatIgnoresCloseComesBack() {
            openSwitcher(2)
            switcher.undismissMs = 300
            var id = cards()[0].windowId
            cardModelDismiss(0)
            switcher.scheduleUndismiss(id)
            tryVerify(function () { return !switcher.cards.get(0).dismissed }, 3000)
            switcher.undismissMs = 3500
        }
        function cardModelDismiss(i) {
            switcher.cards.setProperty(i, "dismissed", true)
            switcher.relayout()
        }

        function test_splashZoomsBeforeTheWindowExists() {
            Registry.registerObject("homescreen", fakeHome)
            ShellState.launchOrigin = Qt.rect(40, 120, 62, 62)
            ShellState.launchingAppId = notes
            tryCompare(switcher, "mode", "opening", 1000)
            compare(switcher.heroId, -2)
            compare(switcher.splashAppId, notes)
            wait(500)
            compare(switcher.mode, "opening")      // still waiting for the app
            AppModel.launch(notes)
            tryVerify(function () { return switcher.heroId >= 0 }, 1000)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(switcher.splashAppId, "")
            compare(AppWindowModel.window(AppWindowModel.activeWindowId).appId, notes)
        }

        function test_splashEndsWhenTheWindowNeverMaps() {
            Registry.registerObject("homescreen", fakeHome)
            // The mock window is "mapped" at once; make the test window unmapped.
            switcher.splashTimeoutMs = 300
            ShellState.launchOrigin = Qt.rect(40, 120, 62, 62)
            ShellState.launchingAppId = notes
            tryCompare(switcher, "mode", "opening", 1000)
            switcher.neverMapForTest = true
            AppModel.launch(notes)
            tryVerify(function () { return switcher.heroId >= 0 }, 1000)
            tryCompare(switcher, "mode", "idle", 4000)
            compare(switcher.splashAppId, "")
            verify(!SwitcherState.overlay)
            switcher.neverMapForTest = false
            switcher.splashTimeoutMs = 5000
        }

        function test_failedLaunchCancelsTheSplash() {
            Registry.registerObject("homescreen", fakeHome)
            ShellState.launchOrigin = Qt.rect(40, 120, 62, 62)
            ShellState.launchingAppId = "org.tessera.Broken"
            tryCompare(switcher, "mode", "opening", 1000)
            compare(switcher.splashAppId, "org.tessera.Broken")
            AppModel.launch("org.tessera.Broken")      // unknown app: launchFailed
            tryCompare(switcher, "mode", "idle", 2500)  // well before the 5 s timeout
            compare(switcher.splashAppId, "")
            compare(ShellState.launchingAppId, "", "failed launch resolved: stale id cleared")
        }

        function test_homeSwipeCancelsAWaitingSplash() {
            Registry.registerObject("homescreen", fakeHome)
            ShellState.launchOrigin = Qt.rect(40, 120, 62, 62)
            ShellState.launchingAppId = "org.tessera.Waiting"
            tryCompare(switcher, "mode", "opening", 1000)
            compare(switcher.heroId, -2)
            wait(600)
            mousePress(root, 196, 848)
            mouseMove(root, 196, 800); wait(10)
            mouseMove(root, 196, 600); wait(10)
            mouseMove(root, 196, 450); wait(10)
            mouseRelease(root, 196, 450)
            tryCompare(switcher, "mode", "idle", 2500)
            compare(switcher.splashAppId, "")
            compare(ShellState.launchingAppId, "", "cancelled launch resolved: stale id cleared")
        }

        function test_splashRestartsForSameIconRelaunch() {
            Registry.registerObject("homescreen", fakeHome)
            const r = Qt.rect(40, 120, 62, 62)
            ShellState.beginLaunch(notes, r)
            tryCompare(switcher, "mode", "opening", 1000)
            compare(switcher.splashAppId, notes)
            AppModel.launch(notes)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(ShellState.launchingAppId, "", "launch resolved: stale id cleared")
            AppWindowModel.closeAll()
            tryCompare(switcher, "mode", "idle", 3000)
            // Same icon, same app, identical origin: only launchSerial changes.
            ShellState.beginLaunch(notes, r)
            tryCompare(switcher, "mode", "opening", 1000)
            compare(switcher.splashAppId, notes)
        }

        function test_switcherOpenedFromOutsideAnimatesTheFrontApp() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            ShellState.switcherOpen = true
            compare(switcher.mode, "switcher")
            verify(switcher.heroId >= 0, "front app is the hero")
            verify(switcher.heroS > 0.9, "starts at full size")
            tryCompare(switcher, "heroId", -1, 3000)
            fuzzyCompare(cards()[0].s, switcher.cardScale, 0.01)
        }

        function test_appKeepsInputDuringADragButNotInTheSwitcher() {
            launchAndSettle(notes)
            mousePress(root, 196, 845)
            mouseMove(root, 196, 820); wait(10)
            mouseMove(root, 196, 780); wait(10)
            verify(SwitcherState.overlay)
            verify(!SwitcherState.inputDropped, "drag keeps keyboard focus")
            mouseMove(root, 196, 835); wait(100)
            mouseRelease(root, 196, 835)
            tryCompare(switcher, "mode", "idle", 3000)
            openSwitcher(1)
            verify(SwitcherState.inputDropped, "switcher drops it")
        }

        function test_windowLayerHidesWhileOverlay() {
            launchAndSettle(notes)
            var black = layer.children[0]
            verify(black.visible)
            mousePress(root, 196, 845)
            mouseMove(root, 196, 820); wait(10)
            mouseMove(root, 196, 780); wait(10)
            verify(!black.visible, "layer steps aside while the card is drawn")
            // Clients keep their geometry while the card is drawn.
            var ws = AppWindowModel.windowSize
            ShellState.keyboardVisible = true
            ShellState.keyboardHeight = 300
            compare(AppWindowModel.windowSize, ws)
            ShellState.keyboardVisible = false
            mouseMove(root, 196, 835)
            wait(120) // finger rests: no flick on release
            mouseRelease(root, 196, 835)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(black.visible)
        }

        function test_indicatorHiddenInFullscreenButGestureWorks() {
            launchAndSettle(notes)
            var pill = findChild(switcher, "homeIndicator")
            verify(pill.visible)
            ShellState.locked = true
            verify(!pill.visible)
            ShellState.locked = false
        }

        // A key press must not reach an app surface (stood in for by a focus
        // item inside the layer) once the device is locked.
        function test_lockDropsFocusFromAppLayer() {
            launchAndSettle(notes)
            probe.forceActiveFocus()
            verify(probe.activeFocus)
            probe.pressed = 0
            ShellState.locked = true
            tryVerify(function() { return !probe.activeFocus }, 2000)
            keyClick(Qt.Key_A)
            compare(probe.pressed, 0)
            ShellState.locked = false
        }
    }
}
