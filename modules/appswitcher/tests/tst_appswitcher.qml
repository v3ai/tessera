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
    // Something under the bottom zone that a tap must still reach (stand-in for the dock).
    MouseArea {
        id: dockProbe
        objectName: "dockProbe"
        y: 760; width: parent.width; height: parent.height - 760
        property int clicks: 0
        onClicked: clicks++
        property int cancels: 0
        onCanceled: cancels++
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
        // How long a test holds after the pause armed before it lifts: longer than
        // the lift guard (80 ms after arming, 130 ms after the last sample).
        readonly property int holdMs: 150

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            tryCompare(switcher, "mode", "idle")
            Registry.unregisterObject("homescreen")
            switcher.showIndicator = true     // the pill's own rules (it is off in the shell)
        }
        function cleanup() {
            TouchTune.force = -1
            switcher.showIndicator = false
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
            wait(holdMs)    // a real hold: a lift right after arming is a flick (lift guard)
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
            compare(AppWindowModel.fullscreenSize.width, Theme.screenWidth)
            compare(AppWindowModel.fullscreenSize.height, Theme.screenHeight)
        }

        // ---- edge to edge
        function windowView(id) {
            var v = findChild(layer, "appWindowView")
            verify(v, "window view")
            compare(v.windowId, idOf(id))
            return v
        }
        // A Kit app (mock notes) rests in a full-screen frame with no strip: it draws under the
        // status bar itself.
        function test_kitWindowRestsFullScreen() {
            launchAndSettle(notes)
            var v = windowView(notes)
            verify(v.edgeToEdge)
            compare(v.x, 0)
            compare(v.y, 0)
            compare(v.width, Theme.screenWidth)
            compare(v.height, Theme.screenHeight)
            compare(v.contentTop, 0)
            verify(!findChild(v, "topStrip").visible)
            compare(AppWindowModel.window(idOf(notes)).barStyle, "dark")
        }
        // Another client (mock maps) keeps the app area; the strip above it shows the colour of
        // its top edge, and the status bar style follows that colour's luminance.
        function test_otherClientGetsTopStrip() {
            var maps = "org.tessera.mock.maps"
            launchAndSettle(maps)
            var v = windowView(maps)
            verify(!v.edgeToEdge)
            compare(v.height, Theme.screenHeight)
            compare(v.contentTop, Theme.statusBarHeight)
            var strip = findChild(v, "topStrip")
            verify(strip.visible)
            compare(strip.height, Theme.statusBarHeight)
            var w = AppWindowModel.window(idOf(maps))
            tryVerify(function () { return Qt.colorEqual(strip.color, w.topColor) }, 1000)
            // A light top edge: dark status bar content; a dark one: light content.
            AppWindowModel.setTopColor(idOf(maps), "#f4f4f4")
            compare(AppWindowModel.window(idOf(maps)).barStyle, "dark")
            compare(AppWindowModel.activeBarStyle, "dark")
            tryVerify(function () { return Qt.colorEqual(strip.color, "#f4f4f4") }, 1000)
            AppWindowModel.setTopColor(idOf(maps), "#202020")
            compare(AppWindowModel.activeBarStyle, "light")
            tryVerify(function () { return Qt.colorEqual(strip.color, "#202020") }, 1000)
        }
        // Insets handed to Kit apps: the status bar on top, the home indicator at the bottom,
        // replaced by the keyboard (which shortens the windows) while it is up.
        function test_safeAreaFollowsKeyboard() {
            launchAndSettle(notes)
            compare(AppWindowModel.safeArea.top, Theme.safeArea.top)
            compare(AppWindowModel.safeArea.bottom, Theme.safeArea.bottom)
            ShellState.keyboardHeight = 300
            ShellState.keyboardVisible = true
            compare(AppWindowModel.safeArea.bottom, 0)
            compare(AppWindowModel.safeArea.top, Theme.safeArea.top)
            compare(AppWindowModel.fullscreenSize.height, Theme.screenHeight - 300)
            compare(AppWindowModel.windowSize.height, Theme.appArea.height - 300)
            compare(windowView(notes).height, Theme.screenHeight - 300)
            ShellState.keyboardVisible = false
            ShellState.keyboardHeight = 0
            compare(AppWindowModel.safeArea.bottom, Theme.safeArea.bottom)
            compare(AppWindowModel.fullscreenSize.height, Theme.screenHeight)
        }
        // Cards and zooms use the full frame: a card has the screen's aspect.
        function test_cardsUseFullFrame() {
            openSwitcher(2)
            var c = cards()
            verify(c.length === 2)
            for (var i = 0; i < c.length; ++i) {
                compare(c[i].cardW, Theme.screenWidth)
                compare(c[i].cardH, Theme.screenHeight)
            }
        }

        // The bar is not drawn by default, but the bottom strip still takes the home swipe.
        function test_noIndicatorByDefaultButSwipeGoesHome() {
            switcher.showIndicator = false
            var pill = findChild(switcher, "homeIndicator")
            AppModel.launch(notes)
            tryCompare(ShellState, "appVisible", true)
            verify(!pill.visible)
            var y0 = switcher.height - 6
            mousePress(switcher, 196, y0)
            for (var i = 1; i <= 12; ++i) mouseMove(switcher, 196, y0 - i * 25, 16)
            mouseRelease(switcher, 196, y0 - 300, Qt.LeftButton, Qt.NoModifier, 16)
            tryCompare(ShellState, "appVisible", false)
            verify(!pill.visible)
        }

        function test_homeIndicatorOnlyWithApp() {
            var pill = findChild(switcher, "homeIndicator")
            verify(pill)
            verify(!pill.visible)
            AppModel.launch(notes)
            verify(pill.visible)
        }

        // The cards pre-allocate their layers from the touch-down on the home-bar strip (first
        // gesture frames must not create them), and let go again when the touch ends.
        function test_warmFromHomeBarTouch() {
            AppModel.launch(notes)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!switcher.warm)
            mousePress(root, 196, 845)
            verify(switcher.warm, "warm on touch-down, before any movement")
            compare(switcher.mode, "idle")
            mouseRelease(root, 196, 845)
            verify(!switcher.warm, "a tap on the strip lets go again")
            mousePress(root, 196, 845)
            for (var i = 1; i <= 6; ++i) {
                mouseMove(root, 196, 845 - i * 15)
                wait(5)
            }
            verify(switcher.warm, "stays warm while the gesture runs")
            mouseRelease(root, 196, 755)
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

        // ---- late start (thumb sliding up from the bezel is first seen above the strip)
        function test_lateStartFastUpGoesHome() {
            launchAndSettle(notes)
            verify(ShellState.appVisible)
            swipe(196, 806, 196, 640, 10, 5, true)   // press 45 pt above the bottom
            compare(AppWindowModel.activeWindowId, -1)
            verify(!ShellState.appVisible)
        }
        function test_lateStartTapReachesUnderneath() {
            launchAndSettle(notes)
            dockProbe.clicks = 0
            mousePress(root, 196, 806)
            mouseRelease(root, 196, 806)
            compare(dockProbe.clicks, 1)
            verify(ShellState.appVisible)
            compare(switcher.mode, "idle")
        }
        function test_lateStartSlowUpStaysWithApp() {
            launchAndSettle(notes)
            mousePress(root, 196, 806)
            for (var i = 1; i <= 20; ++i)
                mouseMove(root, 196, 806 - i * 5, 40)   // event time advances 40 ms per move
            mouseRelease(root, 196, 706)
            verify(ShellState.appVisible)
            compare(switcher.mode, "idle")
        }
        function test_lateStartHorizontalIsNotHome() {
            launchAndSettle(notes)
            var g = findChild(switcher, "homeGesture")
            dockProbe.cancels = 0
            mousePress(root, 196, 806)
            for (var i = 1; i <= 6; ++i) {
                mouseMove(root, 196 + i * 20, 806 - i, 5)
                verify(!g.active)
            }
            mouseRelease(root, 316, 800, Qt.LeftButton, Qt.NoModifier, 5)
            verify(ShellState.appVisible)
            compare(dockProbe.cancels, 0, "the item underneath kept the touch")
        }
        // First report already far sideways (fast swipe): must not steal the grab either.
        function test_lateStartFastSidewaysKeepsTouch() {
            launchAndSettle(notes)
            dockProbe.cancels = 0
            mousePress(root, 196, 806)
            mouseMove(root, 214, 806, 5)
            mouseMove(root, 260, 806, 5)
            mouseRelease(root, 260, 806, Qt.LeftButton, Qt.NoModifier, 5)
            compare(dockProbe.cancels, 0)
            verify(ShellState.appVisible)
        }
        // A typical scroll flick (18 pt in 60 ms) from the band is the content's, not home.
        function test_lateStartScrollFlickStaysWithApp() {
            launchAndSettle(notes)
            dockProbe.cancels = 0
            mousePress(root, 196, 806)
            for (var i = 1; i <= 6; ++i) mouseMove(root, 196, 806 - i * 3, 10)
            for (i = 1; i <= 6; ++i) mouseMove(root, 196, 788 - i * 12, 10)
            mouseRelease(root, 196, 716, Qt.LeftButton, Qt.NoModifier, 10)
            compare(dockProbe.cancels, 0)
            verify(ShellState.appVisible)
            compare(switcher.mode, "idle")
        }
        // A fast bezel swipe (>= 30 pt in 60 ms) from the band goes home.
        function test_lateStartBezelSwipeGoesHome() {
            launchAndSettle(notes)
            mousePress(root, 196, 806)
            for (var i = 1; i <= 10; ++i) mouseMove(root, 196, 806 - i * 12, 10)
            mouseRelease(root, 196, 686, Qt.LeftButton, Qt.NoModifier, 10)
            compare(AppWindowModel.activeWindowId, -1)
            verify(!ShellState.appVisible)
        }
        function test_lateStartAbovePastZoneIgnored() {
            launchAndSettle(notes)
            swipe(196, 780, 196, 600, 10, 5, true)   // 71 pt above: outside the late zone
            verify(ShellState.appVisible)
        }
        function test_lateStartOffWithKeyboard() {
            launchAndSettle(notes)
            ShellState.keyboardVisible = true
            swipe(196, 806, 196, 640, 10, 5, true)
            verify(ShellState.appVisible, "keyboard bottom row: no home swipe from above the strip")
            ShellState.keyboardVisible = false
        }
        function test_strip30StillWorksWithKeyboardOff() {
            launchAndSettle(notes)
            swipe(196, 828, 196, 700, 10, 5, true)   // inside the old strip
            verify(!ShellState.appVisible)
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
            wait(holdMs)
            mouseRelease(root, 196, 620)
            compare(switcher.mode, "switcher")
            verify(ShellState.switcherOpen)
            compare(ShellState.switcherProgress, 0)
            compare(AppWindowModel.count, 2)
            tryCompare(switcher, "heroId", -1, 3000)
            // Opened from an app: the previous app is in focus, the current one
            // peeks in at the right (spec 6.1).
            var cs = cards()
            compare(cs.length, 2)
            fuzzyCompare(switcher.focusIndex, 1, 0.001)
            fuzzyCompare(cs[1].cx, switcher.focusX, 1)
            fuzzyCompare(cs[0].cx, switcher.focusX + 0.76 * switcher.cardW, 1)
            fuzzyCompare(cs[0].s, switcher.cardScale, 0.01)
            verify(cs[0].z > cs[1].z, "newer card on top")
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
            // The remaining cards re-flowed: the older one is in focus again.
            tryVerify(function () { return Math.abs(cards()[1].cx - switcher.focusX) < 1 }, 3000)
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
            // MRU: phone (current, right), browser (focus), notes (left). Tap
            // the sliver of notes peeking out on the left.
            var third = cards()[2]
            var wid = third.windowId
            mouseClick(root, third.cx - third.cardW * third.s / 2 + 12, third.cy)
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

        // ---- switcher layout (spec 6.1)
        function fSpec(q) {
            if (q >= 0) return 0.76 * q
            if (q >= -1) return 0.26 * q
            return -0.26 - 0.10 * (-q - 1)
        }
        function test_layoutOfFourCardsMatchesSpec() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            launchAndSettle(phone)
            launchAndSettle("org.tessera.mock.mail")
            ShellState.switcherOpen = true
            tryCompare(switcher, "heroId", -1, 3000)
            tryVerify(function () { return !switcher.heroMoving }, 3000)
            compare(switcher.cardCount, 4)
            fuzzyCompare(switcher.focusIndex, 1, 0.001)   // previous app in focus
            fuzzyCompare(switcher.focusX, 0.567 * root.width, 0.01)
            var cs = cards()
            for (var i = 0; i < 4; ++i) {
                var q = 1 - i
                fuzzyCompare(cs[i].cx, 0.567 * root.width + switcher.cardW * fSpec(q), 1)
                fuzzyCompare(cs[i].cy, 0.49 * root.height, 1)
                fuzzyCompare(cs[i].s, 0.66 * (1 - 0.03 * Math.min(2, Math.max(0, -q))), 0.001)
                compare(cs[i].r, 26)
            }
            // older cards dim, labels of piled cards fade
            verify(findChild(cs[3], "cardDim").opacity > 0.2)
            compare(findChild(cs[1], "cardDim").opacity, 0)
            verify(findChild(cs[1], "cardLabel").opacity > 0.9)
            verify(findChild(cs[3], "cardLabel").opacity < 0.01)
        }
        function test_layoutCurveIsContinuous() {
            // no jump across the smoothed knot, exact at integers
            for (var q = -2; q <= 2; q += 0.01) {
                var d = switcher.fq(q + 0.01) - switcher.fq(q)
                verify(d > 0 && d < 0.0092, "monotonic and smooth at " + q + ": " + d)
            }
            compare(switcher.fq(0), 0)
            fuzzyCompare(switcher.fq(1), 0.76, 1e-9)
            fuzzyCompare(switcher.fq(-1), -0.26, 1e-9)
            fuzzyCompare(switcher.fqInv(switcher.fq(-0.07)), -0.07, 1e-4)
        }
        function test_openedFromHomeFocusesNewestAndRises() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            ShellState.switcherOpen = true
            compare(switcher.mode, "switcher")
            compare(switcher.focusIndex, 0)
            var cs = cards()
            verify(cs[0].rise.value > 100 || cs[0].rise.running, "cards start below")
            tryVerify(function () { return Math.abs(cs[0].cy - 0.49 * root.height) < 1 && Math.abs(cs[1].cy - 0.49 * root.height) < 1 }, 3000)
            fuzzyCompare(cs[0].cx, switcher.focusX, 1)
            ShellState.switcherOpen = false
            tryCompare(switcher, "mode", "idle", 3000)
        }
        function test_emptySwitcherShowsLabelAndTapGoesHome() {
            ShellState.switcherOpen = true
            compare(switcher.mode, "switcher")
            var label = findChild(switcher, "noRecentApps")
            verify(label.visible)
            compare(label.text, "No recent apps")
            mouseClick(root, 196, 400)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.switcherOpen)
        }

        // ---- bottom-edge gestures on the home screen (spec 5.7)
        function test_homeSwipeAndHoldOpensSwitcher() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            verify(findChild(switcher, "homeGesture").enabled)
            var n = Haptics.eventCount
            swipe(196, 845, 196, 620, 10, 12, false)
            tryVerify(function () { return ShellState.switcherOpen }, 2000)
            verify(Haptics.eventCount > n, "light haptic when it arms")
            mouseRelease(root, 196, 620)
            compare(switcher.mode, "switcher")
            compare(switcher.focusIndex, 0)
            verify(!ShellState.appVisible)
            ShellState.switcherOpen = false
            tryCompare(switcher, "mode", "idle", 3000)
        }
        // Pause on the home screen, then keep pushing up: the switcher stays fully shown.
        function test_homePausePushOnKeepsSwitcherShown() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            swipe(196, 845, 196, 620, 10, 12, false)
            tryVerify(function () { return ShellState.switcherOpen }, 2000)
            compare(switcher.mode, "switcher")
            wait(holdMs)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 620 - i * 10)
                wait(12)
            }
            wait(holdMs)
            compare(switcher.mode, "switcher")
            mouseRelease(root, 196, 520)
            wait(100)
            compare(switcher.mode, "switcher")
            verify(ShellState.switcherOpen)
            tryVerify(function () { return switcher.cardsAlpha > 0.99 }, 2000)
            compare(switcher.cardsShown, true)
            ShellState.switcherOpen = false
            tryCompare(switcher, "mode", "idle", 3000)
        }
        function test_homeSwipeRightBringsNewestApp() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            swipe(40, 845, 300, 845, 8, 10)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(ShellState.appVisible)
            compare(AppWindowModel.activeAppId, browser)
        }
        // Left and down on the home screen follow the finger (the waiting app and the veil move
        // along) and settle back.
        function test_homeSwipeLeftFollowsAndSettles() {
            launchAndSettle(notes)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            swipe(300, 845, 40, 845, 8, 10, false)
            compare(switcher.mode, "homedrag")
            fuzzyCompare(switcher.heroCx, switcher.homePeek.cx - 260, 0.5)
            verify(switcher.veilValue > 0, "the reveal follows")
            mouseRelease(root, 40, 845)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.appVisible)
            verify(!ShellState.switcherOpen)
        }
        function test_homeSwipeDownFollowsAndSettles() {
            launchAndSettle(notes)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            mousePress(root, 196, 826)
            for (var i = 1; i <= 5; ++i) { mouseMove(root, 196 + i * 2, 826 + i * 4); wait(10) }
            compare(switcher.mode, "homedrag")
            fuzzyCompare(switcher.heroCy, switcher.homePeek.cy + 20, 0.5)
            mouseRelease(root, 206, 846)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.appVisible)
        }
        function test_homeFlickIsHomeAgain() {
            launchAndSettle(notes)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            ShellState.homePage = 2
            swipe(196, 845, 196, 700, 4, 6)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.switcherOpen)
            verify(!ShellState.appVisible)
            compare(ShellState.homePage, 0)
        }
        function test_homeGestureWithoutAppsOpensEmptySwitcher() {
            swipe(196, 845, 196, 620, 10, 12, false)
            tryVerify(function () { return ShellState.switcherOpen }, 2000)
            mouseRelease(root, 196, 620)
            verify(findChild(switcher, "noRecentApps").visible)
            mouseClick(root, 196, 400)
            tryCompare(switcher, "mode", "idle", 3000)
        }
        function test_homeGestureOffWhileOverlaysOpen() {
            var g = findChild(switcher, "homeGesture")
            verify(g.enabled)
            ShellState.searchOpen = true
            verify(!g.enabled)
            ShellState.searchOpen = false
            ShellState.ccOpen = true
            verify(!g.enabled)
            ShellState.ccOpen = false
            ShellState.locked = true
            verify(!g.enabled)
            ShellState.locked = false
            verify(g.enabled)
        }

        // ---- pause detection and arc (spec 5.4, 5.5)
        function test_hardStopArmsQuickly() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            swipe(196, 845, 196, 600, 8, 12, false)   // ~2500 pt/s, then stop
            wait(90)
            verify(switcher.paused, "armed within ~70 ms of a hard stop")
            compare(ShellState.switcherProgress, 1)
            wait(holdMs)
            mouseRelease(root, 196, 600)
            compare(switcher.mode, "switcher")
        }
        function test_slowSteadyDragDoesNotArm() {
            launchAndSettle(notes)
            // 150 pt/s: slow but moving, never a pause
            mousePress(root, 196, 845)
            for (var i = 1; i <= 30; ++i) { mouseMove(root, 196, 845 - i * 3); wait(20) }
            verify(!switcher.paused)
            mouseRelease(root, 196, 755)
            tryCompare(switcher, "mode", "idle", 3000)
        }
        function test_arcSwitchesToPreviousApp() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var prev = idOf(notes)
            // up 120 pt, then a fast sideways fling to the right
            mousePress(root, 120, 845)
            for (var i = 1; i <= 6; ++i) { mouseMove(root, 120, 845 - i * 20); wait(12) }
            for (i = 1; i <= 8; ++i) { mouseMove(root, 120 + i * 28, 725 - i * 2); wait(12) }
            mouseRelease(root, 344, 709)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, prev)
            verify(ShellState.appVisible)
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
            // The sheet model: no early commitment, the card is dragged (the release decides).
            compare(switcher.mode, "drag")
            verify(switcher.quickNeighborId >= 0)
            verify(switcher.heroCx > Theme.screenWidth / 2 + 40, "hero follows finger")
            verify(switcher.neighborCx < switcher.heroCx - 300, "neighbour waits on the left")
            // Back to the start and let go: stays.
            mouseMove(root, 100, 845); wait(10)
            mouseRelease(root, 100, 845)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, browserId)
        }

        // Without a neighbour the card still follows the finger 1:1 (a sheet, not a rubber band)
        // and goes back into the app on release.
        function test_sidewaysWithoutNeighbourFollowsAndReturns() {
            launchAndSettle(notes)
            var id = AppWindowModel.activeWindowId
            mousePress(root, 100, 845)
            mouseMove(root, 160, 845); wait(10)
            mouseMove(root, 300, 845); wait(10)
            compare(switcher.mode, "drag")
            compare(switcher.quickNeighborId, -1)
            fuzzyCompare(switcher.heroCx - Theme.screenWidth / 2, 200, 0.5)
            mouseRelease(root, 300, 845)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.count, 1)
            compare(AppWindowModel.activeWindowId, id)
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

        function test_launchSnapshotIsTakenAndShownByTheNextSplash() {
            Registry.registerObject("homescreen", fakeHome)
            LaunchSnapshots.clear()
            switcher.snapshotDelayMs = 150
            const r = Qt.rect(40, 120, 62, 62)
            const shot = findChild(switcher, "splashSnapshot")
            verify(shot)
            // First cold start: nothing to show, the plain card; a picture is taken afterwards.
            ShellState.beginLaunch(notes, r)
            tryCompare(switcher, "mode", "opening", 1000)
            verify(!shot.shown)
            AppModel.launch(notes)
            tryCompare(switcher, "mode", "idle", 3000)
            tryVerify(function () { return LaunchSnapshots.has(notes, ShellState.darkMode) }, 5000)
            verify(!LaunchSnapshots.has(notes, !ShellState.darkMode), "one picture per appearance")
            verify(!LaunchSnapshots.has(browser, ShellState.darkMode))
            // Next cold start: the splash carries the picture once it is large, until the window is there.
            AppWindowModel.closeAll()
            tryCompare(switcher, "mode", "idle", 3000)
            ShellState.beginLaunch(notes, r)
            tryCompare(switcher, "mode", "opening", 1000)
            compare(switcher.heroId, -2)
            tryVerify(function () { return shot.shown }, 3000)
            tryVerify(function () { return switcher.heroS > 0.9 }, 3000)
            verify(shot.visible)
            verify(shot.opacity > 0.9, "picture covers the card at rest, opacity " + shot.opacity)
            AppModel.launch(notes)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(switcher.splashAppId, "")
            verify(!shot.visible)
            // Not taken when the app is no longer on screen by the time the picture is due.
            LaunchSnapshots.clear()
            AppWindowModel.closeAll()
            tryCompare(switcher, "mode", "idle", 3000)
            ShellState.beginLaunch(notes, r)
            tryCompare(switcher, "mode", "opening", 1000)
            AppModel.launch(notes)
            tryCompare(switcher, "mode", "idle", 3000)
            AppWindowModel.closeAll()
            wait(400)
            verify(!LaunchSnapshots.has(notes, ShellState.darkMode))
            switcher.snapshotDelayMs = 1500
            LaunchSnapshots.clear()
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

        // ---- home indicator (spec 5.1)
        function test_indicatorNeverDimsInNormalApps() {
            launchAndSettle(notes)
            var pill = findChild(switcher, "homeIndicator")
            switcher.indicatorHideMs = 300
            wait(600)
            compare(pill.opacity, 1)
            verify(pill.visible)
            switcher.indicatorHideMs = 3000
        }
        function test_indicatorAutoHidesInFullscreenAndReturnsOnTouch() {
            launchAndSettle(notes)
            var pill = findChild(switcher, "homeIndicator")
            switcher.indicatorHideMs = 400
            switcher.appFullscreen = true
            verify(pill.visible, "shown when the app enters full screen")
            compare(pill.opacity, 1)
            tryVerify(function () { return !pill.visible }, 2000)
            // a touch in the bottom 60 pt brings it back
            mousePress(root, 120, root.height - 30)
            mouseRelease(root, 120, root.height - 30)
            tryVerify(function () { return pill.visible && pill.opacity > 0.99 }, 2000)
            tryVerify(function () { return !pill.visible }, 2000)
            switcher.appFullscreen = Qt.binding(function () { return ShellState.appFullscreen })
            switcher.indicatorHideMs = 3000
            tryVerify(function () { return pill.visible && pill.opacity > 0.99 }, 2000)
        }
        function test_indicatorFadesWithTheCardAndHidesInSwitcher() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var pill = findChild(switcher, "homeIndicator")
            mousePress(root, 196, 845)
            mouseMove(root, 196, 835); wait(10)
            mouseMove(root, 196, 825); wait(10)
            verify(pill.opacity < 1 && pill.opacity > 0, "fading: " + pill.opacity)
            mouseMove(root, 196, 760); wait(10)
            verify(!pill.visible)
            mouseMove(root, 196, 840); wait(120)
            mouseRelease(root, 196, 840)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(pill.opacity, 1)
            ShellState.switcherOpen = true
            verify(!pill.visible)
        }
        function test_indicatorColourHysteresis() {
            var pill = findChild(switcher, "homeIndicator")
            AppWindowModel.addMockWindow("org.tessera.mock.notes", "Light", "#f2f2f2")
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!pill.lightContent, "dark pill over a light app")
            AppWindowModel.addMockWindow("org.tessera.mock.browser", "Mid", "#8c8c8c")
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!pill.lightContent, "mid grey (0.27..0.62) keeps the previous colour")
            AppWindowModel.addMockWindow("org.tessera.mock.phone", "Dark", "#202020")
            tryCompare(switcher, "mode", "idle", 3000)
            verify(pill.lightContent, "light pill over a dark app")
        }

        // ---- home bar travel (docs/specs/gestures-home-bar.md section 5)
        // A finger path with realistic event times: press at pts[0], one move per
        // later point `stepMs` apart (the events carry those times), release
        // `releaseMs` after the last move (at the last point unless `releaseAt`).
        function trace(pts, stepMs, releaseMs, releaseAt) {
            // These cases check finger speed and touch-report gaps to the
            // millisecond; a slow host (QEMU in the package check) cannot
            // deliver the events on time, so they only run in real time.
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity); not run with TESSERA_TEST_TIMEOUT_SCALE > 1")
            mousePress(root, pts[0][0], pts[0][1])
            for (var i = 1; i < pts.length; ++i)
                mouseMove(root, pts[i][0], pts[i][1], Array.isArray(stepMs) ? stepMs[i - 1] : stepMs)
            if (releaseMs === false)
                return
            var r = releaseAt || pts[pts.length - 1]
            if (releaseMs > 0)
                wait(releaseMs)
            mouseRelease(root, r[0], r[1])
        }
        // Straight line from (x0, y0) by (dx, dy) in `steps` moves.
        function line(x0, y0, dx, dy, steps) {
            var pts = [[x0, y0]]
            for (var i = 1; i <= steps; ++i)
                pts.push([x0 + dx * i / steps, y0 + dy * i / steps])
            return pts
        }
        function expectHome(msg) {
            compare(AppWindowModel.activeWindowId, -1, msg + ": home at release")
            verify(!ShellState.switcherOpen, msg + ": not the switcher")
            tryCompare(switcher, "mode", "idle", 3000)
            verify(!ShellState.appVisible)
        }
        function expectBack(id, msg) {
            verify(switcher.mode !== "switcher", msg + ": not the switcher")
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, id, msg + ": back in the app")
            verify(ShellState.appVisible)
        }

        // The fingertip rolls 2 pt back as it lifts: still a flick home (the old
        // tracker kept only that last step and read -125 pt/s: back into the app).
        function test_liftOffRollbackGoesHome() {
            launchAndSettle(notes)
            trace([[196, 845], [196, 825], [196, 800], [196, 775], [196, 755], [196, 757]],
                  [15, 15, 15, 15, 8], 8)
            expectHome("rollback")
        }
        // ... and a 3 pt sideways wobble against the drift at the very end.
        function test_liftOffWobbleGoesHome() {
            launchAndSettle(notes)
            trace([[196, 845], [198, 825], [200, 800], [202, 775], [204, 755], [201, 754]], 15, 8)
            expectHome("wobble")
        }
        // 30 pt in 40 ms: a light flick is enough (it used to need 40 pt).
        function test_shortFlickGoesHome() {
            launchAndSettle(notes)
            trace(line(196, 845, 0, -30, 4), 10, 4)
            expectHome("30 pt flick")
        }
        // Short flicks at normal flick speeds go home.
        function test_shortFastFlicksGoHome() {
            launchAndSettle(notes)
            trace(line(196, 845, 0, -60, 5), 15, 0)          // 60 pt at 800 pt/s
            expectHome("60 pt at 800 pt/s")
            launchAndSettle(notes)
            trace(line(196, 845, 0, -90, 6), 10, 0)          // 90 pt at 1500 pt/s
            expectHome("90 pt at 1500 pt/s")
        }
        // A slow, short drag is not a flick: back into the app.
        function test_slowShortDragSnapsBack() {
            launchAndSettle(notes)
            var id = AppWindowModel.activeWindowId
            trace(line(196, 845, 0, -40, 10), 40, 0)         // 40 pt at 100 pt/s
            expectBack(id, "40 pt at 100 pt/s")
        }
        // A steady, unhurried swipe that is still moving at release goes home,
        // not to the switcher (the old +-250 pt/s band opened the switcher).
        function test_steadySlowSwipeGoesHome() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            trace(line(196, 845, 0, -300, 52), 32, false)    // 180 pt/s
            verify(!switcher.paused, "a moving finger never arms")
            mouseMove(root, 196, 539, 32)
            mouseRelease(root, 196, 539)
            expectHome("300 pt at 180 pt/s")
        }
        // Stop, hold, lift: the switcher.
        function test_stopHoldAndReleaseOpensSwitcher() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            trace(line(196, 845, 0, -200, 12), 16, false)     // ~1000 pt/s
            wait(150)
            verify(switcher.paused)
            mouseRelease(root, 196, 645)
            tryCompare(switcher, "mode", "switcher")
        }
        // The touch reports stop 60 ms before the lift: the pause may arm, but the
        // lift guard turns the release back into the flick it was.
        function test_sampleGapAtLiftGoesHome() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            trace(line(196, 845, 0, -120, 5), 16, 60)         // 1500 pt/s, then 60 ms without samples
            expectHome("gap before lift")
        }
        // A 70 ms gap between two moves in the middle of a flick.
        function test_frameStallFlickGoesHome() {
            launchAndSettle(notes)
            trace(line(196, 845, 0, -90, 6), [12, 12, 70, 12, 12, 12], 0)
            expectHome("stalled flick")
        }
        // Starting a little above the 24 pt the strip used to have.
        function test_lateStartGoesHome() {
            launchAndSettle(notes)
            verify(Theme.edge.bottom >= 28)
            trace(line(196, root.height - 28, 0, -60, 4), 15, 0)
            expectHome("start 28 pt above the bottom")
        }
        // Up-and-sideways along the bottom at about 20 degrees (under 30 above horizontal) is still a quick switch.
        function test_diagonalQuickSwitch() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var notesId = idOf(notes)
            trace(line(100, 845, 90, -33, 8), 15, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId, "neighbour app")
            verify(ShellState.appVisible)
        }
        // 50 pt sideways at 300 pt/s switches apps (projected 200 pt > 0.4 card steps).
        function test_shortSidewaysFlickSwitches() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var notesId = idOf(notes)
            trace(line(150, 845, 50, 0, 10), 16, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId, "neighbour app")
        }
        // The card follows from the claim (6 pt) on, before the direction is
        // decided, and the point the finger grabbed stays under it 1:1 (within
        // 10 %) while the card shrinks to 0.62.
        function test_cardTracksFingerOneToOne() {
            launchAndSettle(notes)
            var cy0 = Theme.screenHeight / 2              // every app window rests full screen
            var hh = Theme.screenHeight / 2
            var ay = Math.max(-hh, Math.min(hh, 845 - cy0))
            mousePress(root, 196, 845)
            mouseMove(root, 196, 837, 16)                    // 8 pt: claimed, not classified
            compare(switcher.mode, "drag")
            fuzzyCompare(cy0 - switcher.heroCy + ay * (1 - switcher.heroS), 8, 1)
            for (var d = 20; d <= 320; d += 20) {
                mouseMove(root, 196, 845 - d, 16)
                var grabbed = switcher.heroCy + ay * switcher.heroS
                fuzzyCompare(cy0 + ay - grabbed, d, Math.max(2, 0.1 * d))
            }
            verify(switcher.heroS < 0.65)
            mouseMove(root, 196, 840, 16)
            mouseMove(root, 196, 842, 100)
            mouseRelease(root, 196, 842)
            tryCompare(switcher, "mode", "idle", 3000)
        }

        // ---- grazes: a light, short upward flick from the bottom strip (or from the
        // bezel below the glass, first reported at y 849-851) goes home; slow short
        // drags and taps do not. pts are [x, y]; ms the gap before each move;
        // lift the gap before the release (reported at the last point).
        function test_graze_data() {
            return [
                { tag: "12pt in 30ms, 2 moves", pts: [[196, 846], [196, 840], [196, 834]], ms: [15, 15], lift: 8 },
                { tag: "12pt in 30ms, 1 move", pts: [[196, 846], [196, 834]], ms: [30], lift: 8 },
                { tag: "18pt in 50ms", pts: [[196, 845], [196, 836], [196, 827]], ms: [25, 25], lift: 8 },
                { tag: "three reports at 16ms", pts: [[196, 846], [196, 838], [196, 832], [196, 826]], ms: [16, 16, 16], lift: 10 },
                { tag: "lift at once", pts: [[196, 846], [196, 838], [196, 828]], ms: [16, 16], lift: 0 },
                { tag: "bezel y850, 18pt coalesced first move", pts: [[196, 850], [196, 832]], ms: [16], lift: 8 },
                { tag: "bezel y850, 14pt in 16ms", pts: [[196, 850], [196, 836]], ms: [16], lift: 0 },
                { tag: "bezel y849, 20pt in 33ms", pts: [[196, 849], [196, 839], [196, 829]], ms: [16, 17], lift: 8 },
                { tag: "slightly sideways", pts: [[196, 846], [200, 838], [204, 830]], ms: [16, 16], lift: 8 },
                { tag: "late zone 45pt up, 12pt in 25ms", pts: [[196, 806], [196, 794]], ms: [25], lift: 8 },
                { tag: "late zone 53pt up, 3 reports", pts: [[196, 798], [196, 790], [196, 782], [196, 774]], ms: [10, 10, 10], lift: 8 },
            ]
        }
        function test_graze(data) {
            launchAndSettle(notes)
            trace(data.pts, data.ms, data.lift)
            expectHome(data.tag)
        }
        // On the home screen a graze is "home again" (the same flick as before).
        function test_grazeOnHomeScreenIsHomeAgain() {
            launchAndSettle(notes)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            homeAgain.clear()
            trace([[196, 849], [196, 837]], [16], 8)
            tryCompare(homeAgain, "count", 1, 2000)
        }
        SignalSpy { id: homeAgain; target: ShellState; signalName: "homePressedWhileHome" }
        // ... and it dismisses what the bottom swipe dismisses (the app library here).
        function test_grazeDismissesOverlay() {
            launchAndSettle(notes)
            ShellState.goHome()
            tryCompare(switcher, "mode", "idle", 3000)
            ShellState.appLibraryOpen = true
            trace([[196, 849], [196, 835]], [16], 8)
            tryCompare(ShellState, "appLibraryOpen", false, 2000)
        }
        function test_slowShort_data() {
            return [
                { tag: "15pt over 300ms", pts: line(196, 846, 0, -15, 6), ms: 50, lift: 8 },
                { tag: "12pt over 240ms, lift late", pts: line(196, 846, 0, -12, 4), ms: 60, lift: 40 },
                { tag: "18pt over 400ms", pts: line(196, 846, 0, -18, 6), ms: 66, lift: 8 },
                { tag: "bezel slow 15pt", pts: line(196, 850, 0, -15, 5), ms: 60, lift: 8 },
                { tag: "late zone slow", pts: line(196, 806, 0, -15, 5), ms: 60, lift: 8 },
                { tag: "short fast, rests 120ms, lifts", pts: [[196, 846], [196, 836]], ms: [16], lift: 120 },
                { tag: "fast then rest", pts: [[196, 846], [196, 836], [196, 834], [196, 834]], ms: [16, 30, 120], lift: 0 },
            ]
        }
        function test_slowShort(data) {
            launchAndSettle(notes)
            trace(data.pts, data.ms, data.lift)
            expectBack(idOf(notes), data.tag)
        }
        // Taps and a jittery tap in the strip or the late zone are not grazes.
        function test_tapsAreNotGrazes_data() {
            return [
                { tag: "strip tap", y: 846, jitter: 0 },
                { tag: "strip tap, 4pt jitter", y: 840, jitter: 4 },
                { tag: "bezel tap", y: 850, jitter: 0 },
                { tag: "late zone tap, jitter", y: 806, jitter: 3 },
            ]
        }
        function test_tapsAreNotGrazes(data) {
            launchAndSettle(notes)
            dockProbe.clicks = 0
            mousePress(root, 196, data.y)
            if (data.jitter > 0)
                mouseMove(root, 196, data.y - data.jitter, 16)
            mouseRelease(root, 196, data.y - data.jitter, Qt.LeftButton, Qt.NoModifier, 16)
            verify(ShellState.appVisible)
            compare(switcher.mode, "idle")
            if (data.jitter === 0)
                compare(dockProbe.clicks, 1)
        }
        // A slow longer drag that holds still still opens the switcher.
        function test_slowDragHoldOpensSwitcher() {
            launchAndSettle(notes)
            trace(line(196, 846, 0, -240, 12), 33, 400)
            tryCompare(ShellState, "switcherOpen", true, 3000)
        }
        // Quick switch along the bottom stays.
        function test_grazeKeepsQuickSwitch() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var notesId = idOf(notes)
            trace(line(120, 848, 90, -4, 6), 16, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId, "neighbour app")
        }

        // ---- angled swipes: a thumb rarely goes straight up. Up to 45 degrees off vertical is
        // home (graze or long, either side, with a neighbour app present); only a stroke under
        // 30 degrees above horizontal is a quick switch.
        function angled(x0, y0, len, deg, steps) {
            var r = deg * Math.PI / 180
            return line(x0, y0, len * Math.sin(r), -len * Math.cos(r), steps)
        }
        function test_angledHome_data() {
            var rows = []
            for (var deg of [15, 30, 45])
                for (var side of [1, -1]) {
                    var d = deg * side
                    rows.push({ tag: "graze " + d + " deg", from: 849, len: 28, deg: d, steps: 2, ms: 16 })
                    rows.push({ tag: "long " + d + " deg", from: 848, len: 300, deg: d, steps: 16, ms: 14 })
                    rows.push({ tag: "late zone " + d + " deg", from: 806, len: 140, deg: d, steps: 8, ms: 8 })
                }
            return rows
        }
        function test_angledHome(data) {
            launchAndSettle(notes)
            launchAndSettle(browser)       // a neighbour exists: arc/quick must not take it
            trace(angled(196, data.from, data.len, data.deg, data.steps), data.ms, 0)
            expectHome(data.tag)
        }
        function test_lowAngleQuickSwitch_data() {
            return [
                { tag: "5 deg above horizontal", dx: 90, dy: -8 },
                { tag: "15 deg", dx: 90, dy: -24 },
                { tag: "25 deg", dx: 90, dy: -42 },
            ]
        }
        function test_lowAngleQuickSwitch(data) {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var notesId = idOf(notes)
            trace(line(110, 848, data.dx, data.dy, 6), 16, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId, "neighbour app")
        }

        // ---- the sheet model (spec 7): any stroke from anywhere on the strip follows the finger
        // 1:1 from the first frame; only the release decides.
        // Largest distance between the finger (as the edge area received it: test input is
        // delivered at whole points) and the grabbed point of the drawn card (the hero springs, as
        // the cards draw them) over a stroke that starts at pts[0].
        property real maxAnchorError: 0
        function sheetTrace(pts, stepMs, releaseMs) {
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity)")
            var area = findChild(switcher, "homeGesture")
            maxAnchorError = 0
            mousePress(root, pts[0][0], pts[0][1])
            for (var i = 1; i < pts.length; ++i) {
                mouseMove(root, pts[i][0], pts[i][1], stepMs)
                if (switcher.mode !== "drag")
                    continue
                var ax = area.startPosition.x - Theme.screenWidth / 2, ay = area.startPosition.y - Theme.screenHeight / 2
                var e = Math.hypot(switcher.heroCx + ax * switcher.heroS - area.position.x,
                                   switcher.heroCy + ay * switcher.heroS - area.position.y)
                maxAnchorError = Math.max(maxAnchorError, e)
            }
            if (releaseMs === false)
                return
            if (releaseMs > 0)
                wait(releaseMs)
            mouseRelease(root, pts[pts.length - 1][0], pts[pts.length - 1][1])
        }
        function test_sheetAnyAngleFollowsAndFlicksHome_data() {
            var rows = []
            for (var deg of [10, 30, 45, 60, 80])
                for (var xf of [0.02, 0.5, 0.98])
                    rows.push({ tag: deg + " deg from " + Math.round(xf * 100) + "%", deg: deg, x: 393 * xf,
                                side: xf > 0.6 ? -1 : 1 })
            return rows
        }
        // A flick (200 pt at 2000 pt/s) at any angle up to 80 degrees off vertical, from the corners
        // and the middle: the grabbed point of the card stays under the finger, and it goes home.
        function test_sheetAnyAngleFollowsAndFlicksHome(data) {
            launchAndSettle(notes)
            var r = data.deg * Math.PI / 180
            var pts = [[data.x, 847]]
            for (var i = 1; i <= 6; ++i)
                pts.push([data.x + data.side * 200 * Math.sin(r) * i / 6, 847 - 200 * Math.cos(r) * i / 6])
            sheetTrace(pts, 16, 0)
            verify(maxAnchorError < 0.01, "card under the finger within " + maxAnchorError + " pt")
            expectHome(data.tag)
        }
        // With a neighbour app on that side, 60 degrees is still home (only a stroke flatter than
        // the side cone, 63 degrees off vertical, can be a quick switch).
        function test_sheetSixtyDegreesWithNeighbourGoesHome_data() {
            return [ { tag: "left corner", x: 8, side: 1 }, { tag: "right corner", x: 385, side: -1 } ]
        }
        function test_sheetSixtyDegreesWithNeighbourGoesHome(data) {
            launchAndSettle(notes)
            launchAndSettle(browser)
            trace(angled(data.x, 847, 200, 60 * data.side, 6), 16, 0)
            expectHome(data.tag)
        }
        // The finger's first report (6 pt, the claim) already has the card under it, sideways
        // included: nothing jumps when the direction becomes clear.
        function test_sheetNoJumpAtTheClaim() {
            launchAndSettle(notes)
            var ax = 60 - Theme.screenWidth / 2, ay = 847 - Theme.screenHeight / 2
            mousePress(root, 60, 847)
            mouseMove(root, 69, 843, 16)          // Qt's 6 pt threshold is per axis
            compare(switcher.mode, "drag")
            fuzzyCompare(switcher.heroCx + ax * switcher.heroS, 69, 0.1)
            fuzzyCompare(switcher.heroCy + ay * switcher.heroS, 843, 0.1)
            mouseMove(root, 75, 838, 16)
            fuzzyCompare(switcher.heroCx + ax * switcher.heroS, 75, 0.1)
            mouseMove(root, 75, 846, 16)
            mouseRelease(root, 75, 846, Qt.LeftButton, Qt.NoModifier, 100)
            tryCompare(switcher, "mode", "idle", 3000)
            verify(ShellState.appVisible)
        }
        // Starts sideways along the bottom, then curves up: home (it used to stay a quick switch).
        function test_sheetSidewaysThenUpGoesHome() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var pts = [[60, 847]]
            for (var i = 1; i <= 6; ++i) pts.push([60 + i * 15, 846])
            for (i = 1; i <= 6; ++i) pts.push([150 + i * 5, 846 - i * 35])
            sheetTrace(pts, 16, 0)
            verify(maxAnchorError < 0.01, "under the finger: " + maxAnchorError)
            expectHome("sideways then up")
        }
        // Starts up, then curves sideways low: the neighbour, either way.
        function test_sheetUpThenSidewaysLowSwitches() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var notesId = idOf(notes), browserId = idOf(browser)
            var pts = [[100, 847]]
            for (var i = 1; i <= 4; ++i) pts.push([100, 847 - i * 10])
            for (i = 1; i <= 8; ++i) pts.push([100 + i * 20, 807 - i * 0.5])
            sheetTrace(pts, 16, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId, "previous app (finger right)")
            // ... and back the other way while the quick-switch order is kept.
            pts = [[300, 847]]
            for (i = 1; i <= 4; ++i) pts.push([300, 847 - i * 10])
            for (i = 1; i <= 8; ++i) pts.push([300 - i * 20, 807 - i * 0.5])
            sheetTrace(pts, 16, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, browserId, "next app (finger left)")
        }
        // While dragged sideways the neighbour comes in beside the card.
        function test_sheetShowsTheNeighbourWhileDraggedSideways() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            mousePress(root, 60, 847)
            for (var i = 1; i <= 6; ++i) { mouseMove(root, 60 + i * 20, 847 - i * 6); wait(16) }
            compare(switcher.mode, "drag")
            compare(switcher.quickNeighborId, idOf(notes))
            verify(switcher.neighborAlpha > 0.99)
            var nb = null
            for (var c of cards())
                if (c.windowId === idOf(notes)) nb = c
            verify(nb && nb.isNeighbor && nb.visible)
            verify(nb.cx < switcher.heroCx - 300)
            mouseMove(root, 60, 846, 16)
            mouseRelease(root, 60, 846, Qt.LeftButton, Qt.NoModifier, 120)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, idOf(browser))
        }
        // Late zone (above the strip): a fast stroke up to 70 degrees off vertical is the gesture;
        // a slow one (a list scroll near the bottom of an app) stays with the app.
        function test_lateStartAngledFastSwipeGoesHome_data() {
            return [ { tag: "60 deg right", dx: 1 }, { tag: "60 deg left", dx: -1 } ]
        }
        function test_lateStartAngledFastSwipeGoesHome(data) {
            launchAndSettle(notes)
            trace(angled(196, 806, 140, 60 * data.dx, 6), 10, 0)
            expectHome(data.tag)
        }
        function test_lateStartAngledSlowScrollStaysWithApp() {
            launchAndSettle(notes)
            dockProbe.cancels = 0
            trace(angled(196, 806, 120, 50, 12), 40, 0)      // 250 pt/s
            compare(dockProbe.cancels, 0, "the app kept its touch")
            verify(ShellState.appVisible)
            compare(switcher.mode, "idle")
        }

        // ---- resampling on (TouchTune.force): the main gestures with uneven report timing. The same
        // end states as with resampling off; the home gesture's distance / lateral never go back, never
        // run ahead of the finger and lag it by at most (segment speed x (5 ms + 4 ms of handler delay on a loaded host) + 1 pt).
        function rsTrace(pts, stepMs, releaseMs) {
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity)")
            TouchTune.force = 1
            verify(Theme.edge.resample)
            var area = findChild(switcher, "homeGesture")
            verify(area, "home gesture")
            var x0 = pts[0][0], y0 = pts[0][1]
            var tot = [-(pts[pts.length - 1][1] - y0), pts[pts.length - 1][0] - x0]
            var prevRaw = [0, 0], prevShown = [0, 0], tPrev = Date.now(), checked = 0, prevSpeed = [0, 0]
            mousePress(root, x0, y0)
            for (var i = 1; i < pts.length; ++i) {
                var gap = (Array.isArray(stepMs) ? stepMs[i - 1] : stepMs) * (i % 2 ? 0.7 : 1.3)
                mouseMove(root, pts[i][0], pts[i][1], gap)
                var now = Date.now()
                var raw = [-(pts[i][1] - y0), pts[i][0] - x0]
                var shown = [area.distance, area.lateral]
                if (area.active) {
                    for (var a = 0; a < 2; ++a) {
                        if (Math.abs(tot[a]) < 3)
                            continue
                        var sg = tot[a] > 0 ? 1 : -1
                        // pt/ms; a late event (loaded host) stretches the segment: allow the faster of this and the last
                        var speed = Math.max(prevSpeed[a], Math.abs(raw[a] - prevRaw[a]) / Math.max(1, now - tPrev))
                        prevSpeed[a] = Math.abs(raw[a] - prevRaw[a]) / Math.max(1, now - tPrev)
                        var lag = (raw[a] - shown[a]) * sg
                        verify(lag >= -1, "ahead of the finger by " + (-lag) + " at move " + i + " axis " + a)
                        verify(lag <= speed * (Theme.edge.resampleOffsetMs + 4) + 1,
                               "lag " + lag + " > speed " + speed + " x 9 ms + 1 at move " + i + " axis " + a)
                        if (checked > 0)
                            verify((shown[a] - prevShown[a]) * sg >= -0.01, "moved back at move " + i + " axis " + a)
                    }
                    prevShown = shown
                    ++checked
                }
                prevRaw = raw
                tPrev = now
            }
            verify(checked > 0, "the gesture was never followed")
            if (releaseMs === false)
                return
            if (releaseMs > 0)
                wait(releaseMs)
            mouseRelease(root, pts[pts.length - 1][0], pts[pts.length - 1][1])
        }
        function test_resampledGrazeGoesHome() {
            launchAndSettle(notes)
            rsTrace([[196, 846], [196, 838], [196, 828]], [16, 16], 8)
            expectHome("graze")
        }
        function test_resampledAngledLongGoesHome() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            rsTrace(angled(196, 848, 300, 30, 16), 14, 0)
            expectHome("30 deg long")
        }
        function test_resampledStopHoldOpensSwitcher() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            rsTrace(line(196, 845, 0, -200, 12), 16, false)
            wait(150)
            verify(switcher.paused)
            mouseRelease(root, 196, 645)
            tryCompare(switcher, "mode", "switcher")
        }
        function test_resampledSideFlickSwitchesToPrevious() {
            launchAndSettle(notes)
            launchAndSettle(browser)
            var notesId = idOf(notes)
            rsTrace(line(150, 845, 50, 0, 10), 16, 0)
            tryCompare(switcher, "mode", "idle", 3000)
            compare(AppWindowModel.activeWindowId, notesId, "neighbour app")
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
