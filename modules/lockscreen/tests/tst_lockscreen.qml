import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.LockScreen
import Tessera.Notifications
import Tessera.Wallpaper

Item {
    id: root
    width: 393
    height: 851

    LockScreen { id: lock; anchors.fill: parent }
    SignalSpy { id: actionSpy; target: NotificationStore; signalName: "actionInvoked" }

    TestCase {
        name: "LockScreen"
        when: windowShown

        function init() {
            ShellState.reset()
            LockAuth.reset()
            LockAuth.passcodeSet = false
            LockAuth.formatKnown = true
            LockAuth.clearSessionFormat()
            LockAuth.lockoutScale = 1
            LockFace.resetForTesting()
            Flashlight.on = false
            AppWindowModel.closeAll()
            // Most tests act on single cards: list mode (the default "stack" has tests of its own).
            SettingsStore.setValue("notifications.lockDisplay", "list")
            lock._resetState()
            ShellState.locked = true
        }
        function cleanup() {
            TouchTune.force = -1
            SettingsStore.remove("notifications.lockDisplay")
            SettingsStore.remove("notifications.previews")
            SettingsStore.remove("keyboard.haptics")
            SettingsStore.remove("sound.keyboardHaptics")
            ExternalSettings.end()
            Passcode.clear()
            LockAuth.reset()
            if (PasscodeAuth.mockCode !== "123456")         // a test changed the code (Settings path)
                PasscodeAuth.changeCode(PasscodeAuth.mockCode, "123456", "digits")
            LockAuth.passcodeSet = false
            LockAuth.formatKnown = true
            LockAuth.clearSessionFormat()
            LockAuth.lockoutScale = 1
            LockFace.resetForTesting()
            ShellState.reduceMotion = false
            lock.padIdleTimeout = 10000
            Flashlight.on = false
            AppWindowModel.closeAll()
        }

        function swipeUp(fromY, toY, steps) {
            mousePress(root, 196, fromY)
            for (var i = 1; i <= steps; ++i) {
                mouseMove(root, 196, fromY + (toY - fromY) * i / steps)
                wait(5)
            }
        }
        function center(item) { return item.mapToItem(root, item.width / 2, item.height / 2) }
        function clickItemAt(item, x, y) {
            var p = item.mapToItem(root, x, y)
            mouseClick(root, p.x, p.y)
        }
        function tapKey(digit) {
            var p = center(findChild(lock, "key" + digit))
            mouseClick(root, p.x, p.y)
        }
        function typeCode(code) {
            for (var i = 0; i < code.length; ++i)
                tapKey(code[i])
        }
        // A y on empty wallpaper between the clock and the content list (unlocks too).
        function middleY() { return (Theme.safeArea.top + 140 + lock.contentTop) / 2 }
        function openPad() {
            LockAuth.passcodeSet = true
            swipeUp(840, 400, 10)
            mouseRelease(root, 196, 400)
            tryVerify(function() { return lock.padOpen && lock.padShown > 0.99 }, 3000 * Session.timeoutScale)
        }
        // The page is in place: the keys take input.
        function waitLanded() {
            tryVerify(function() { return lock.padLanded }, 3000 * Session.timeoutScale, "the passcode page lands")
        }

        // Require Passcode after (lock.requirePasscodeAfter): a short lock opens without the pad,
        // but never before the first unlock of the session and never once the period is over.
        function test_requirePasscodeAfterGrace() {
            LockAuth.passcodeSet = true
            SettingsStore.setValue("lock.requirePasscodeAfter", 60)
            lock._unlockedThisSession = false
            ShellState.locked = false
            ShellState.locked = true
            verify(lock.inGracePeriod)
            verify(!lock.needsPasscode)
            swipeUp(840, 640, 10)
            mouseRelease(root, 196, 640)
            tryVerify(function() { return !ShellState.locked })
            verify(!lock.padOpen)
            // the period is over (the wall clock ran on while suspended)
            ShellState.locked = true
            verify(lock.inGracePeriod)
            lock._graceUntil = Date.now() - 1
            ShellState.screenOn = false
            ShellState.screenOn = true
            verify(!lock.inGracePeriod)
            verify(lock.needsPasscode)
            // the power menu's lockdown ends it at once
            ShellState.locked = false
            ShellState.locked = true
            verify(lock.inGracePeriod)
            LockFace.requirePasscode("lockdown")
            verify(!lock.inGracePeriod)
            // off: the pad every time
            SettingsStore.setValue("lock.requirePasscodeAfter", 0)
            ShellState.locked = false
            ShellState.locked = true
            verify(lock.needsPasscode)
            SettingsStore.remove("lock.requirePasscodeAfter")
        }
        function test_requirePasscodeAfterNeedsAnUnlockFirst() {
            LockAuth.passcodeSet = true
            SettingsStore.setValue("lock.requirePasscodeAfter", 300)
            lock._unlockedThisSession = false
            lock._startGrace()          // the first lock after a restart
            verify(!lock.inGracePeriod)
            verify(lock.needsPasscode)
            SettingsStore.remove("lock.requirePasscodeAfter")
        }

        function test_visibleOnlyWhenLocked() {
            ShellState.locked = false
            verify(!lock.visible)
            ShellState.locked = true
            verify(lock.visible)
            compare(findChild(lock, "lockClock").text, Clock.time)
            compare(findChild(lock, "lockDate").text, Clock.longDate)
        }

        function test_swipeUpUnlocks() {
            ShellState.locked = true
            mousePress(root, 196, 840)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 840 - i * 20)
                wait(5)
            }
            mouseRelease(root, 196, 640)
            // the layer flies off first; `locked` turns false once it has left
            tryVerify(function() { return !ShellState.locked })
            verify(!lock.visible)
            compare(ShellState.lockProgress, 0)
        }

        // An upward drag on the empty middle reveals the history, it never unlocks (4.1, 11.3).
        function test_middleDragRevealsHistoryNotUnlock() {
            NotificationStore.clear()
            NotificationStore.notify("Calendar", "Standup", "10:00", "", "org.tessera.mock.calendar")
            NotificationStore.markAllSeen()   // history
            NotificationStore.notify("Messages", "Alex", "hi", "", "org.tessera.mock.messages")
            var list = findChild(lock, "lockNotifications")
            tryCompare(list, "count", 1)   // recent only
            verify(lock.contentTop - 140 > Theme.safeArea.top + 40, "room between clock and list")
            const y = middleY()
            swipeUp(y, y - 300, 10)
            mouseRelease(root, 196, y - 300)
            wait(300)
            verify(ShellState.locked)
            compare(ShellState.lockProgress, 0)
            verify(lock.historyShown)
            tryCompare(list, "count", 2)
            tryVerify(function() { return findChild(list, "historyHeader") !== null })
            // a drag down from the middle hides it again
            const y2 = lock.freeTop - 40
            mousePress(root, 196, y2)
            for (var i = 1; i <= 8; ++i) { mouseMove(root, 196, y2 + 20 * i); wait(5) }
            mouseRelease(root, 196, y2 + 160)
            tryVerify(function() { return !lock.historyShown })
            tryCompare(list, "count", 1)
            verify(ShellState.locked)
            // re-lock resets it as well
            lock.showHistory(true)
            ShellState.locked = false
            ShellState.locked = true
            verify(!lock.historyShown)
        }

        function test_noOlderNotificationsWhenHistoryIsEmpty() {
            NotificationStore.clear()
            NotificationStore.notify("Messages", "Alex", "hi", "", "org.tessera.mock.messages")
            lock.showHistory(true)
            verify(findChild(lock, "lockNoHistory").visible)
            NotificationStore.clear()
        }

        // Default display mode: one pile of every recent notification, a tap lists them.
        // Glass on the lock screen blurs the lock wallpaper, never the underlay (the home screen
        // under it changes on every frame of an unlock swipe; each card re-blurred it).
        function test_glassBlursTheLockWallpaper() {
            const wall = findChild(lock, "lockWallpaperLayer").children[0]
            verify(wall.backdropSource !== undefined, "the lock wallpaper")
            compare(findChild(lock, "lockPile").backdropSource, wall)
            compare(findChild(lock, "pileCard").backdropSource, wall)
            compare(findChild(lock, "lockNotifications").backdropSource, wall)
            let checked = 0
            function walk(it) {
                if (it.usesBackdrop !== undefined && it.kind !== undefined && it.visible) {
                    ++checked
                    verify(it.source !== Backdrops.underlay || it.backdrop !== null,
                           "a lock screen Material blurs the underlay: " + it.parent.objectName)
                }
                for (let i = 0; i < it.children.length; ++i)
                    walk(it.children[i])
            }
            walk(findChild(lock, "lockLayer"))
            verify(checked >= 1, "Materials found: " + checked)
        }
        function test_stackModeShowsOnePile() {
            SettingsStore.remove("notifications.lockDisplay")
            compare(lock.displayMode, "stack")
            NotificationStore.clear()
            for (var i = 0; i < 5; ++i)
                NotificationStore.notify("App " + i, "Title " + i, "Body", "", "org.example.App" + i)
            var pile = findChild(lock, "lockPile")
            tryVerify(function() { return pile.visible })
            verify(!findChild(lock, "lockNotifications").visible)
            compare(pile.count, 5)
            compare(pile.layers, 2)
            tryVerify(function() { return findChild(pile, "pileCard").notification.summary === "Title 4" }, 2000,
                      "top of the pile: " + findChild(pile, "pileCard").notification.summary)
            verify(findChild(pile, "pileMore").visible)
            verify(Math.abs(pile.y + pile.height - lock.listBottom) < 1, "bottom anchored")
            clickItemAt(pile, 150, 30)
            tryVerify(function() { return findChild(lock, "lockNotifications").visible })
            verify(!pile.visible)
            verify(ShellState.locked)
            // until the next lock
            ShellState.locked = false
            ShellState.locked = true
            tryVerify(function() { return pile.visible })
            NotificationStore.clear()
        }

        function test_countModeTapLists() {
            SettingsStore.setValue("notifications.lockDisplay", "count")
            NotificationStore.clear()
            NotificationStore.notify("Messages", "Alex", "hi", "", "org.tessera.mock.messages")
            NotificationStore.notify("Calendar", "Standup", "10:00", "", "org.tessera.mock.calendar")
            var pile = findChild(lock, "lockPile")
            tryVerify(function() { return pile.visible })
            var cap = findChild(pile, "pileCount")
            verify(cap.visible, "mode " + pile.mode + " " + lock.effectiveMode + " " + lock.displayMode + " " + SettingsStore.value("notifications.lockDisplay"))
            compare(cap.height, 36)
            compare(cap.children[1].text, "2 Notifications")
            var p = center(cap)
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return findChild(lock, "lockNotifications").visible })
            verify(ShellState.locked)
            NotificationStore.clear()
        }

        function test_tapEmptyShowsHint() {
            var hint = findChild(lock, "lockHint")
            verify(!hint.visible)
            mouseClick(root, 196, middleY())
            tryVerify(function() { return hint.visible && hint.opacity > 0.9 }, 2000)
            verify(ShellState.locked)
            compare(hint.text, "Swipe up to unlock")
            tryVerify(function() { return !hint.visible }, 4000)
        }

        function test_doNotDisturbPill() {
            NotificationStore.clear()
            var pillItem = findChild(lock, "lockFocusPill")
            verify(!pillItem.visible)
            ShellState.doNotDisturb = true
            verify(pillItem.visible)
            compare(pillItem.height, 30)
            NotificationStore.notify("Messages", "Alex", "hi", "", "org.tessera.mock.messages")
            compare(findChild(lock, "lockFocusText").text, "Do Not Disturb · 1 silenced")
            // sits 8 pt above the content
            tryVerify(function() { return Math.abs(pillItem.y + pillItem.height + 8 - lock.contentTop) < 1 })
            ShellState.doNotDisturb = false
            NotificationStore.clear()
        }

        function test_clockGrid() {
            var clock = findChild(lock, "lockClock")
            compare(clock.font.pixelSize, 108)
            var date = findChild(lock, "lockDate")
            verify(Math.abs(date.parent.mapToItem(root, 0, 0).y - 76) < 1)
            compare(lock.listBottom, 723)
        }

        function test_shortSwipeStaysLocked() {
            ShellState.locked = true
            mousePress(root, 196, 840)
            mouseMove(root, 196, 830)
            mouseMove(root, 196, 820)
            wait(300) // slow: no fling
            mouseMove(root, 196, 815)
            wait(100)
            mouseRelease(root, 196, 815)
            verify(ShellState.locked)
            tryCompare(lock, "lift", 0, 3000)
        }

        // ---- resampling on (TouchTune.force 1), uneven report timing. The tests below end in the same
        // state as their resampling-off twins; while an edge area follows the finger, its distance /
        // lateral never go back, never run ahead of the finger and lag it by at most
        // (segment speed x (Theme.edge.resampleOffsetMs + 4 ms of handler delay on a loaded host) + 1 pt). `areaName` "": no EdgeSwipeArea to check.
        function rsDrag(owner, areaName, pts, stepMs, restMs) {
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity)")
            TouchTune.force = 1
            verify(Theme.edge.resample)
            var area = areaName === "" ? null : findChild(owner, areaName)
            if (areaName !== "")
                verify(area, areaName)
            var x0 = pts[0][0], y0 = pts[0][1]
            var edgeDown = area && area.edge === 0     // TopEdge: inward is +y
            var last = pts[pts.length - 1]
            var tot = [(edgeDown ? 1 : -1) * (last[1] - y0), last[0] - x0]
            var prevRaw = [0, 0], prevShown = [0, 0], tPrev = Date.now(), checked = 0, prevSpeed = [0, 0]
            mousePress(root, x0, y0)
            for (var i = 1; i < pts.length; ++i) {
                mouseMove(root, pts[i][0], pts[i][1], stepMs * (i % 2 ? 0.7 : 1.3))
                var now = Date.now()
                var raw = [(edgeDown ? 1 : -1) * (pts[i][1] - y0), pts[i][0] - x0]
                if (area && area.active) {
                    var shown = [area.distance, area.lateral]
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
            if (area)
                verify(checked > 0, "the gesture was never followed")
            if (restMs > 0)
                wait(restMs)
            mouseRelease(root, last[0], last[1])
        }
        function rsLine(x0, y0, x1, y1, steps) {
            var pts = []
            for (var i = 0; i <= steps; ++i)
                pts.push([x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps])
            return pts
        }

        function test_resampledSwipeUpOpensThePasscodePad() {
            LockAuth.passcodeSet = true
            rsDrag(lock, "unlockGesture", rsLine(196, 840, 196, 400, 10), 16, 0)
            tryVerify(function() { return lock.padOpen && lock.padShown > 0.99 }, 3000 * Session.timeoutScale)
            verify(ShellState.locked)
            verify(findChild(lock, "passcodePad").visible)
        }
        function test_resampledShortSwipeSnapsBack() {
            LockAuth.passcodeSet = true
            rsDrag(lock, "unlockGesture", rsLine(196, 840, 196, 790, 5), 30, 120)
            verify(ShellState.locked)
            verify(!lock.padOpen)
            tryCompare(lock, "lift", 0, 3000)
        }

        function test_followsFingerAndProgress() {
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 840)
            mouseMove(root, 196, 800); wait(10)
            mouseMove(root, 196, 740); wait(10)
            mouseMove(root, 196, 640); wait(10)
            // 1:1: 200 px of finger travel is exactly 200 px of layer travel
            fuzzyCompare(layer.y, -200, 2)
            fuzzyCompare(ShellState.lockProgress, 200 / root.height, 0.01)
            verify(ShellState.locked)
            // follows back down, too
            mouseMove(root, 196, 790); wait(10)
            fuzzyCompare(layer.y, -50, 2)
            mouseRelease(root, 196, 790)
            wait(150) // let the release velocity die: the fling must not unlock
            tryCompare(lock, "lift", 0, 3000)
            compare(ShellState.lockProgress, 0)
            verify(ShellState.locked)
        }

        function test_rubberBandWhenPulledDown() {
            var layer = findChild(lock, "lockLayer")
            const y = middleY() - 100
            mousePress(root, 196, y)
            mouseMove(root, 196, y + 20); wait(10)
            mouseMove(root, 196, y + 80); wait(10)
            mouseMove(root, 196, y + 300); wait(10)
            // pulled 300 px down: moves, but far less than the finger
            verify(layer.y > 20)
            verify(layer.y < 150)
            compare(ShellState.lockProgress, 0)
            mouseRelease(root, 196, y + 300)
            tryCompare(lock, "lift", 0, 3000)
            verify(ShellState.locked)
        }

        function test_lockProgressReachesOneOnUnlock() {
            var seen = 0
            swipeUp(800, 300, 8)
            mouseRelease(root, 196, 300)
            // wallpaper zoom follows lockProgress while the layer leaves
            tryVerify(function() { seen = Math.max(seen, ShellState.lockProgress); return !ShellState.locked })
            verify(seen > 0.5)
        }

        // ---------------------------------------------------- passcode ---
        function test_passcodeSwipeShowsPadNotUnlock() {
            openPad()
            verify(ShellState.locked)
            verify(findChild(lock, "passcodePad").visible)
            compare(lock.lift, 0)
            // the cover went all the way up and off; the wallpaper never moved
            tryVerify(function() { return Math.abs(lock.coverLift - root.height) < 1 }, 3000 * Session.timeoutScale)
            fuzzyCompare(findChild(lock, "lockLayer").y, -root.height, 1)
            verify(!findChild(lock, "lockLayer").visible)
            compare(findChild(lock, "lockWallpaperLayer").y, 0)
            compare(ShellState.lockProgress, 0)
        }

        // One quiet success haptic (biometrics 4.4 / 7.5), no key ticks by default.
        function test_correctCodeUnlocks() {
            openPad()
            const ticks = Haptics.eventCount
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(Haptics.eventCount, ticks + 1)
            compare(Haptics.lastEvent, "notification-success")
            compare(LockAuth.failedAttempts, 0)
        }

        // Reduce Motion: the wrong-code shake is a 6 pt nudge, never the 22 pt springy overshoot.
        function test_reduceMotionNudgesInsteadOfShaking() {
            ShellState.reduceMotion = true
            openPad()
            var pad = findChild(lock, "passcodePad")
            typeCode("111111")
            tryCompare(LockAuth, "failedAttempts", 1)
            var maxOffset = 0
            for (var i = 0; i < 40; ++i) {
                maxOffset = Math.max(maxOffset, Math.abs(pad.shakeOffset))
                wait(10)
            }
            verify(maxOffset > 1, "no nudge at all")
            verify(maxOffset <= 6.01, "overshoot of " + maxOffset)
            tryVerify(function() { return pad.shakeOffset === 0 }, 1000)
            ShellState.reduceMotion = false
        }

        function test_accessibleNames() {
            var clock = findChild(lock, "lockClock")
            compare(clock.Accessible.name, Clock.time + ", " + findChild(lock, "lockDate").text)
            var flash = findChild(lock, "flashlightButton")
            compare(flash.Accessible.role, Accessible.Button)
            verify(flash.Accessible.name.indexOf("Flashlight, off") === 0, flash.Accessible.name)
            verify(findChild(lock, "cameraButton").Accessible.name.indexOf("Camera") === 0)
            compare(findChild(lock, "unlockGesture").Accessible.name, "Unlock")
            var media = findChild(lock, "lockMedia")
            compare(findChild(media, "lockMediaNext").Accessible.name, "Next")
            openPad()
            var pad = findChild(lock, "passcodePad")
            compare(findChild(pad, "key2").Accessible.name, "2, ABC")
            compare(findChild(pad, "key0").Accessible.name, "0")
            compare(findChild(pad, "passcodeCancel").Accessible.name, "Cancel")
            tapKey("1"); tapKey("2"); tapKey("3")
            compare(findChild(pad, "passcodeDots").Accessible.name, "3 of 6 digits entered")
            compare(findChild(pad, "passcodeCancel").Accessible.name, "Delete")
        }

        function test_wrongCodeShakesAndClears() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            typeCode("111111")
            tryCompare(LockAuth, "failedAttempts", 1)
            compare(Haptics.lastEvent, "notification-error")
            verify(ShellState.locked)
            // the dots shake...
            var moved = false
            for (var i = 0; i < 20 && !moved; ++i) {
                moved = Math.abs(pad.shakeOffset) > 1
                wait(10)
            }
            verify(moved)
            // ...then the entry clears and the pad settles
            tryCompare(pad, "entered", "")
            tryVerify(function() { return Math.abs(pad.shakeOffset) < 0.5 }, 3000 * Session.timeoutScale)
            // and a right code still works afterwards
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
        }

        // PAM: the code is the account password, length unknown. No auto-submit
        // at 6 digits; an OK key submits whatever was typed.
        function test_variableLengthNeedsOk() {
            LockAuth.variableLength = true
            openPad()
            var pad = findChild(lock, "passcodePad")
            typeCode("123456")
            wait(100)
            verify(ShellState.locked)
            compare(LockAuth.failedAttempts, 0)
            compare(pad.entered, "123456")
            typeCode("78")
            compare(pad.entered, "12345678") // beyond 6 digits
            var ok = center(findChild(lock, "passcodeOk"))
            mouseClick(root, ok.x, ok.y)
            tryCompare(LockAuth, "failedAttempts", 1) // mock code is 123456: 8 digits wrong
            LockAuth.variableLength = false
        }
        function test_variableLengthOkSubmitsCorrectCode() {
            LockAuth.variableLength = true
            openPad()
            typeCode("123456")
            var ok = center(findChild(lock, "passcodeOk"))
            mouseClick(root, ok.x, ok.y)
            tryVerify(function() { return !ShellState.locked })
            LockAuth.variableLength = false
        }

        function test_deleteKeyAndDots() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            tapKey(1); tapKey(2); tapKey(3)
            compare(pad.entered, "123")
            var cancel = findChild(lock, "passcodeCancel")
            compare(cancel.text, qsTr("Delete"))
            var p = center(cancel)
            mouseClick(root, p.x, p.y)
            compare(pad.entered, "12")
        }

        // Key ticks follow keyboard.haptics (what Settings writes), off by default.
        function test_padHapticsFollowKeyboardHaptics() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            compare(pad.keyHaptics, false)
            var n = Haptics.eventCount
            tapKey(1)
            compare(Haptics.eventCount, n)               // default: no tick
            SettingsStore.setValue("keyboard.haptics", true)
            compare(pad.keyHaptics, true)
            n = Haptics.eventCount
            tapKey(2)
            verify(Haptics.eventCount > n, "tick after enabling keyboard.haptics")
            SettingsStore.setValue("keyboard.haptics", false)
            n = Haptics.eventCount
            tapKey(3)
            compare(Haptics.eventCount, n)
        }
        // The old key counts only while keyboard.haptics was never set.
        function test_padHapticsLegacyKeyFallback() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            SettingsStore.setValue("sound.keyboardHaptics", true)
            compare(pad.keyHaptics, true)
            SettingsStore.setValue("keyboard.haptics", false)    // explicit choice wins
            compare(pad.keyHaptics, false)
        }

        // White or pastel wallpapers: clock, date and hints switch to dark ink, the dark scrims go.
        function test_inkFlipsOnLightWallpaper() {
            const before = WallpaperStore.lockId
            const clock = findChild(lock, "lockClock")
            WallpaperStore.setLock("graphite")
            tryCompare(lock, "lightWallpaper", false)
            compare(clock.color.r, 1)
            WallpaperStore.setLock("white")
            tryCompare(lock, "lightWallpaper", true)
            verify(clock.color.r < 0.3, "dark clock " + clock.color)
            verify(findChild(lock, "lockDate").color.r < 0.3, "dark date")
            WallpaperStore.setLock(before)
            tryCompare(lock, "lightWallpaper", false)
        }

        // Layout of 4.3: Cancel / Delete in the bottom row, 78 pt keys from y 328 (one key lower than the reference, for thumbs).
        function test_cancelSitsInBottomRow() {
            openPad()
            tryVerify(function() { return Math.abs(lock.lift) < 0.5 && Math.abs(lock.padShown - 1) < 0.002 }, 3000)
            var cancel = findChild(lock, "passcodeCancel")
            var c = center(cancel)
            verify(c.y > 750, "cancel at " + c.y)
            verify(c.x > 300)
            var k1 = findChild(lock, "key1")
            compare(k1.width, 78)
            var p1 = k1.mapToItem(root, 0, 0)
            verify(Math.abs(p1.y - 328) < 1, "keypad top " + p1.y)
            var k2 = findChild(lock, "key2").mapToItem(root, 0, 0)
            compare(k2.x - p1.x, 78 + 24)
            var k4 = findChild(lock, "key4").mapToItem(root, 0, 0)
            compare(k4.y - p1.y, 78 + 16)
            // the grid is centred
            var k3 = findChild(lock, "key3").mapToItem(root, 78, 0)
            verify(Math.abs((p1.x + k3.x) / 2 - root.width / 2) < 1)
            // title, dots, message lines
            verify(Math.abs(findChild(lock, "passcodeTitle").mapToItem(root, 0, 0).y - 118) < 1)
            verify(Math.abs(findChild(lock, "passcodeDots").mapToItem(root, 0, 0).y - 154) < 1)
            // no emergency dialer in the mock: no Emergency button
            verify(!findChild(lock, "passcodeEmergency").visible)
            verify(findChild(lock, "passcodeBackdrop").visible)
        }

        function test_lockoutTitle() {
            openPad()
            var title = findChild(lock, "passcodeTitle")
            compare(title.text, "Enter Passcode")
            var pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 5; ++n) {
                typeCode("000000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            verify(LockAuth.lockedOut)
            compare(title.text, "Phone Unavailable")
            verify(findChild(lock, "passcodeMessage").text.indexOf("Try again in") === 0)
            verify(findChild(lock, "passcodeKeypad").opacity < 1)
            LockAuth.reset()
            compare(title.text, "Enter Passcode")
        }

        function test_cancelReturnsToLock() {
            openPad()
            var p = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, p.x, p.y)
            verify(!lock.padOpen)
            tryCompare(lock, "padShown", 0, 3000)
            verify(ShellState.locked)
            // swiping works again
            swipeUp(840, 400, 10)
            mouseRelease(root, 196, 400)
            tryVerify(function() { return lock.padOpen })
        }

        function test_escalatingLockout() {
            // biometrics spec 4.6: 1-4 none, 5: 1 min, 6: 5 min, 7 and 8: 15 min, 9+: 1 h
            var table = [0, 0, 0, 0, 0, 60, 300, 900, 900, 3600, 3600]
            for (var f = 1; f < table.length; ++f)
                compare(LockAuth.lockoutSecondsFor(f), table[f], "failures " + f)
            compare(LockAuth.lockoutSecondsFor(40), 3600)

            openPad()
            var pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 5; ++n) {
                typeCode("000000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            verify(LockAuth.lockedOut)
            verify(LockAuth.lockoutRemaining > 0)
            verify(!pad.keysEnabled)
            // keys are dead, even with the right code
            tapKey(1)
            compare(pad.entered, "")
            LockAuth.verify("123456")
            wait(50)
            verify(ShellState.locked)
            LockAuth.reset()
            verify(!LockAuth.lockedOut)
            verify(pad.keysEnabled)
        }

        function test_failuresSurviveRelock() {
            openPad()
            typeCode("000000")
            tryCompare(LockAuth, "failedAttempts", 1)
            tryCompare(findChild(lock, "passcodePad"), "entered", "", 3000)
            // screen off, lock again, unlock request again: counters stay
            ShellState.screenOn = false
            ShellState.locked = false
            ShellState.locked = true
            ShellState.screenOn = true
            compare(LockAuth.failedAttempts, 1)
            LockAuth.passcodeSet = true
            swipeUp(840, 400, 10)
            mouseRelease(root, 196, 400)
            tryVerify(function() { return lock.padOpen })
            waitLanded()
            compare(LockAuth.failedAttempts, 1)
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(LockAuth.failedAttempts, 0)
        }

        // The cover (lock content) follows the finger 1:1 and, on a commit, keeps going to the top.
        function test_passcodeSwipeLiftsLayerAndFadesPad() {
            LockAuth.passcodeSet = true
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 840)
            mouseMove(root, 196, 820); wait(10)
            mouseMove(root, 196, 740); wait(10)
            mouseMove(root, 196, 640); wait(10)
            // 200 pt of finger is 200 pt of cover (no rubber band on the way up)
            fuzzyCompare(layer.y, -200, 2)
            compare(lock.lift, 0)
            verify(lock.padShown > 0.1 && lock.padShown < 1, "pad " + lock.padShown)
            mouseRelease(root, 196, 640)
            // it does not drop back down: it continues up and off
            tryVerify(function() { return lock.padOpen && lock.padShown > 0.99 }, 3000 * Session.timeoutScale)
            verify(layer.y < -root.height * 0.99, "cover at " + layer.y)
            compare(lock.lift, 0)
        }

        function test_dragDownClosesPad() {
            openPad()
            // pull down on empty space between header and keys
            mousePress(root, 196, 60)
            for (var i = 1; i <= 12; ++i) { mouseMove(root, 196, 60 + i * 30); wait(5) }
            mouseRelease(root, 196, 420)
            tryVerify(function() { return !lock.padOpen })
            tryCompare(lock, "padShown", 0, 3000)
            verify(ShellState.locked)
        }

        function test_smallDownDragKeepsPad() {
            openPad()
            mousePress(root, 196, 60)
            for (var i = 1; i <= 4; ++i) { mouseMove(root, 196, 60 + i * 8); wait(60) }
            wait(200)
            mouseRelease(root, 196, 92)
            wait(100)
            verify(lock.padOpen)
            tryVerify(function() { return lock.padShown > 0.99 })
        }

        // ------------------------ swipe up to the passcode (docs/specs/lock-swipe-to-passcode.md) ---
        // A finger path with real event times: press at pts[0], one move per later point `stepMs`
        // apart, release `releaseMs` after the last move.
        function trace(pts, stepMs, releaseMs) {
            // Finger speed decides these cases; a slow host (QEMU in the package check) cannot
            // deliver the events on time, so they only run in real time.
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity); not run with TESSERA_TEST_TIMEOUT_SCALE > 1")
            mousePress(root, pts[0][0], pts[0][1])
            for (var i = 1; i < pts.length; ++i)
                mouseMove(root, pts[i][0], pts[i][1], stepMs)
            var r = pts[pts.length - 1]
            if (releaseMs > 0)
                wait(releaseMs)
            mouseRelease(root, r[0], r[1])
        }
        function line(x0, y0, dx, dy, steps) {
            var pts = [[x0, y0]]
            for (var i = 1; i <= steps; ++i)
                pts.push([x0 + dx * i / steps, y0 + dy * i / steps])
            return pts
        }
        function expectRest(msg) {
            tryVerify(function() { return Math.abs(lock.coverLift) < 0.5 && !lock.padOpen }, 3000 * Session.timeoutScale,
                      msg + ": back at rest (cover " + lock.coverLift + ")")
            verify(ShellState.locked, msg)
            compare(ShellState.lockProgress, 0, msg)
        }

        function test_passcodeDragFollowsFinger1to1() {
            LockAuth.passcodeSet = true
            var layer = findChild(lock, "lockLayer")
            var wall = findChild(lock, "lockWallpaperLayer")
            var pad = findChild(lock, "passcodePad")
            mousePress(root, 196, 840)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 840 - i * 30)
                wait(5)
            }
            // the point touched stays under the finger
            fuzzyCompare(layer.y, -300, 2)
            fuzzyCompare(lock.coverLift, 300, 2)
            compare(ShellState.lockProgress, 0)
            compare(wall.y, 0)
            verify(pad.opacity > 0 && pad.opacity < 1, "keypad fading in: " + pad.opacity)
            verify(!pad.keysEnabled, "no input before the page is in place")
            // and back down with it
            mouseMove(root, 196, 700); wait(10)
            fuzzyCompare(layer.y, -140, 2)
            mouseRelease(root, 196, 700, Qt.LeftButton, Qt.NoModifier, 150)
            expectRest("slow release low")
        }

        // Nothing of the home screen (or the last app) shows before the code is accepted.
        function test_passcodeDragKeepsHomeCovered() {
            LockAuth.passcodeSet = true
            var wall = findChild(lock, "lockWallpaperLayer")
            function covered(msg) {
                compare(ShellState.lockProgress, 0, msg)
                verify(wall.visible, msg)
                compare(wall.opacity, 1, msg)
                compare(wall.y, 0, msg)
                compare(wall.width, root.width, msg)
                compare(wall.height, root.height, msg)
            }
            mousePress(root, 196, 845)
            for (var i = 1; i <= 16; ++i) {
                mouseMove(root, 196, 845 - i * 40)
                wait(5)
                covered("step " + i)
            }
            mouseRelease(root, 196, 845 - 16 * 40)
            for (var t = 0; t < 30 && !lock.padLanded; ++t) {
                covered("flight " + t)
                wait(20)
            }
            waitLanded()
            covered("landed")
            // pulling the cover back in from the top keeps it covered as well
            mousePress(root, 196, 70)
            for (i = 1; i <= 8; ++i) {
                mouseMove(root, 196, 70 + i * 40)
                wait(5)
                covered("pull " + i)
            }
            mouseRelease(root, 196, 390)
            expectRest("pulled down")
        }

        function test_shortFlickRevealsPad() {
            LockAuth.passcodeSet = true
            // 60 pt in 60 ms from the home indicator
            trace(line(196, 845, 0, -60, 4), 15, 0)
            verify(lock.padOpen, "committed")
            verify(ShellState.locked)
            tryVerify(function() { return lock.coverLift >= root.height - 1 }, 3000, "cover gone")
            tryVerify(function() { return lock.padShown > 0.99 }, 3000)
            waitLanded()
            verify(findChild(lock, "passcodePad").keysEnabled)
            compare(ShellState.lockProgress, 0)
        }

        function test_slowShortDragFallsBack() {
            LockAuth.passcodeSet = true
            trace(line(196, 840, 0, -120, 8), 20, 150)
            expectRest("120 pt, held")
        }

        function test_slowLongDragCommits() {
            LockAuth.passcodeSet = true
            trace(line(196, 840, 0, -200, 10), 20, 150)
            verify(lock.padOpen, "200 pt is past a fifth of the screen")
            waitLanded()
        }

        function test_downFlickCancels() {
            LockAuth.passcodeSet = true
            var pts = line(196, 840, 0, -300, 10)
            var back = line(196, 540, 0, 60, 4)
            for (var i = 1; i < back.length; ++i)
                pts.push(back[i])
            trace(pts, 10, 0)
            verify(!lock.padOpen, "a finger moving down at release cancels")
            expectRest("down flick")
        }

        // A tiny jiggle (below Theme.edge.grazeMinDistance) never commits, however fast; neither
        // does a short slow drag (below the commit travel, no graze speed). A fast 20 pt flick from
        // the bezel is a graze now (the home gesture's rule): test_grazeFromBottomOpensPad.
        function test_twitchNeverCommits() {
            LockAuth.passcodeSet = true
            trace(line(196, 845, 0, -7, 1), 8, 0)
            expectRest("7 pt twitch")
            trace(line(196, 845, 0, -20, 4), 40, 150)
            expectRest("20 pt, slow")
        }

        // A light fast graze from the very bottom (inside the Theme.edge.bottom strip): the cover goes
        // (gestures-home-bar.md 7.5).
        function test_grazeFromBottomOpensPad() {
            LockAuth.passcodeSet = true
            trace(line(196, 848, 0, -16, 2), 8, 0)
            verify(lock.padOpen, "a 16 pt graze at ~1000 pt/s opens the passcode page")
            waitLanded()
            lock._resetState()
            LockAuth.passcodeSet = false
            trace(line(196, 848, 6, -16, 2), 8, 0)
            tryVerify(function() { return !ShellState.locked }, 3000, "and unlocks without a passcode")
        }

        function test_cancelSlidesCoverDown() {
            openPad()
            ShellState.pendingLaunchAppId = "org.tessera.mock.camera"
            var p = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, p.x, p.y)
            verify(!lock.padOpen)
            compare(ShellState.pendingLaunchAppId, "")
            // the cover comes back down from the top, no overshoot past its rest
            var last = lock.coverLift
            var moved = false
            for (var i = 0; i < 200 && lock.coverLift > 0.5; ++i) {
                wait(10)
                verify(lock.coverLift <= last + 0.01, "monotonic: " + lock.coverLift + " after " + last)
                moved = moved || lock.coverLift < root.height - 20
                last = lock.coverLift
            }
            verify(moved)
            expectRest("cancel")
            for (i = 0; i < 20; ++i) {
                verify(lock.coverLift > -0.5, "no overshoot: " + lock.coverLift)
                wait(10)
            }
            fuzzyCompare(findChild(lock, "lockLayer").y, 0, 0.5)
        }

        function test_padIdleTimeoutReturns() {
            openPad()
            lock.padIdleTimeout = 300
            tapKey("1")
            var pad = findChild(lock, "passcodePad")
            compare(pad.entered, "1")
            // every touch starts the wait over
            wait(200)
            tapKey("2")
            wait(200)
            verify(lock.padOpen, "a key restarted the timeout")
            tryVerify(function() { return !lock.padOpen }, 2000 * Session.timeoutScale)
            compare(pad.entered, "")
            expectRest("idle")
        }

        function test_screenOffSnapsBack() {
            openPad()
            tapKey("4")
            ShellState.screenOn = false
            verify(!lock.padOpen)
            compare(lock.coverLift, 0)
            compare(lock.padShown, 0)
            compare(findChild(lock, "passcodePad").entered, "")
            ShellState.screenOn = true
            compare(lock.coverLift, 0)
        }

        function test_swipeDownPullsCoverFromTop() {
            openPad()
            waitLanded()
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 60)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 60 + i * 20)
                wait(5)
            }
            // 200 pt down: the cover hangs 200 pt into the screen from the top
            fuzzyCompare(layer.y, -(root.height - 200), 2)
            verify(layer.visible)
            compare(ShellState.lockProgress, 0)
            mouseRelease(root, 196, 260, Qt.LeftButton, Qt.NoModifier, 150)
            expectRest("pulled 200 pt")
        }

        function test_catchCoverInFlight() {
            LockAuth.passcodeSet = true
            lock.requestUnlock(0)           // finger-less: the cover slides up from rest
            verify(lock.padOpen)
            tryVerify(function() { return lock.coverLift > 60 }, 2000 * Session.timeoutScale)
            verify(!lock.padLanded)
            // a new touch at the bottom grabs it where it is
            mousePress(root, 196, 845)
            mouseMove(root, 196, 835); wait(5)
            mouseMove(root, 196, 825); wait(5)
            const held = lock.coverLift
            wait(100)
            fuzzyCompare(lock.coverLift, held, 0.5)
            verify(held < root.height * 0.9, "caught at " + held)
            // pushed on up and let go: it lands
            for (var i = 1; i <= 8; ++i) {
                mouseMove(root, 196, 825 - i * 20)
                wait(5)
            }
            mouseRelease(root, 196, 665)
            verify(lock.padOpen)
            waitLanded()
        }

        function test_keysWaitForTheLanding() {
            LockAuth.passcodeSet = true
            var pad = findChild(lock, "passcodePad")
            lock.requestUnlock(0)
            verify(lock.padOpen)
            verify(!pad.keysEnabled, "not while the cover is still low")
            waitLanded()
            verify(pad.keysEnabled)
            tapKey("7")
            compare(pad.entered, "7")
        }

        function test_rescanAtDragStart() {
            faceOn(2000)
            LockFace.mockResult = "nomatch"
            const before = LockFace.scanCount
            mousePress(root, 196, 840)
            for (var i = 1; i <= 12; ++i) {
                mouseMove(root, 196, 840 - i * 20)
                wait(5)
            }
            compare(LockFace.scanCount, before + 1, "the swipe started a face attempt")
            compare(LockFace.lastReason, "pad")
            verify(!lock.padOpen)
            mouseRelease(root, 196, 600)
            verify(lock.padOpen)
            compare(LockFace.scanCount, before + 1, "one attempt per opening")
            LockFace.cancel()
        }

        function test_matchDuringDragCommitUnlocks() {
            faceOn(150)
            var layer = findChild(lock, "lockLayer")
            var pad = findChild(lock, "passcodePad")
            var y = 840
            mousePress(root, 196, y)
            // past the drag threshold first (the cover then catches up with the finger once)
            y -= 30
            mouseMove(root, 196, y + 15)
            mouseMove(root, 196, y)
            wait(10)
            fuzzyCompare(layer.y, -30, 2)
            var lastY = layer.y
            function step() {
                y -= 15
                mouseMove(root, 196, y)
                wait(10)
                verify(Math.abs(layer.y - lastY) < 20, "no jump under the finger: " + lastY + " -> " + layer.y)
                lastY = layer.y
                verify(!pad.keysEnabled)
                compare(ShellState.lockProgress, 0)
            }
            for (var i = 0; i < 6; ++i)
                step()
            // the attempt the swipe started matches while the finger is still down
            tryVerify(function() { return LockFace.matched }, 3000 * Session.timeoutScale)
            verify(ShellState.locked)
            for (i = 0; i < 10; ++i)
                step()
            fuzzyCompare(layer.y, -(840 - y), 2)
            mouseRelease(root, 196, y)
            // straight home: the keys never take input
            var keys = false
            tryVerify(function() { keys = keys || pad.keysEnabled; return !ShellState.locked }, 3000 * Session.timeoutScale)
            verify(!keys, "the keypad never took input")
            compare(LockFace.state, "FaceIdle")
            compare(LockAuth.failedAttempts, 0)
        }

        function test_matchDuringDragCancelShowsOpenPadlock() {
            faceOn(150)
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 840)
            // slow (125 pt/s): never a flick, whatever the host
            for (var i = 1; i <= 8; ++i) {
                mouseMove(root, 196, 840 - i * 5)
                wait(40)
            }
            tryVerify(function() { return LockFace.matched }, 3000 * Session.timeoutScale)
            fuzzyCompare(layer.y, -40, 2)
            mouseRelease(root, 196, 800, Qt.LeftButton, Qt.NoModifier, 150)
            expectRest("released low")
            verify(findChild(lock, "lockGlyph").open, "open padlock")
            verify(ShellState.locked)
            // and the next swipe unlocks without the pad
            swipeUp(840, 500, 10)
            mouseRelease(root, 196, 500)
            verify(!lock.padOpen)
            tryVerify(function() { return !ShellState.locked }, 3000 * Session.timeoutScale)
        }

        function test_correctCodeFadesPadAndZoomsHome() {
            openPad()
            waitLanded()
            var page = findChild(lock, "lockPadPage")
            var wall = findChild(lock, "lockWallpaperLayer")
            typeCode("12345")
            compare(ShellState.lockProgress, 0, "nothing before the code")
            tapKey("6")
            var maxProgress = 0, minPage = 1, minWall = 1
            tryVerify(function() {
                maxProgress = Math.max(maxProgress, ShellState.lockProgress)
                minPage = Math.min(minPage, page.opacity)
                minWall = Math.min(minWall, wall.opacity)
                return !ShellState.locked
            }, 3000 * Session.timeoutScale)
            verify(maxProgress > 0.5, "home zoom followed: " + maxProgress)
            verify(minPage < 0.5, "the page faded: " + minPage)
            verify(minWall < 0.5, "the wallpaper faded: " + minWall)
            compare(ShellState.lockProgress, 0)
            compare(lock.coverLift, 0)
            compare(lock.padUnlock, 0)
        }

        function test_reduceMotionCancelCrossfades() {
            ShellState.reduceMotion = true
            openPad()
            waitLanded()
            var layer = findChild(lock, "lockLayer")
            var p = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, p.x, p.y)
            // no slide: the cover is in place at once and fades in there
            compare(layer.y, 0)
            compare(lock.coverLift, 0)
            verify(layer.opacity < 0.5, "fading in: " + layer.opacity)
            var maxY = 0
            tryVerify(function() { maxY = Math.max(maxY, Math.abs(layer.y)); return layer.opacity > 0.999 }, 2000 * Session.timeoutScale)
            compare(maxY, 0)
            expectRest("crossfade")
            // the finger-less reveal crossfades as well
            lock.requestUnlock(0)
            compare(layer.y, 0)
            tryVerify(function() { return lock.padLanded }, 2000 * Session.timeoutScale)
            compare(findChild(lock, "passcodePad").y, 0, "no drift with Reduce Motion")
        }

        function test_cameraPicksExactApp() {
            compare(lock._cameraAppId(), "org.tessera.mock.camera")
        }

        function test_screenOffClosesPad() {
            openPad()
            tapKey(4)
            ShellState.screenOn = false
            verify(!lock.padOpen)
            compare(findChild(lock, "passcodePad").entered, "")
            ShellState.screenOn = true
        }

        // ---------------------------------------------- quick buttons ---
        function test_flashlightButtonHidesWithoutATorch() {
            var b = findChild(lock, "flashlightButton")
            verify(b.visible)
            Flashlight.available = false
            verify(!b.visible)
            verify(findChild(lock, "cameraButton").visible, "the camera button is independent")
            Flashlight.available = true
            verify(b.visible)
        }
        function test_flashlightNeedsHold() {
            var b = findChild(lock, "flashlightButton")
            var p = center(b)
            // a tap does nothing
            mouseClick(root, p.x, p.y)
            compare(Flashlight.on, false)
            // press and hold: grows under the finger, fires after the hold
            mousePress(root, p.x, p.y)
            tryVerify(function() { return b.scaleValue > 1.05 })
            verify(!Flashlight.on)
            tryVerify(function() { return Flashlight.on }, 2000)
            compare(Haptics.lastEvent, "impact-heavy")
            mouseRelease(root, p.x, p.y)
            verify(ShellState.locked)
            // hold again turns it off
            mousePress(root, p.x, p.y)
            tryVerify(function() { return !Flashlight.on }, 2000)
            mouseRelease(root, p.x, p.y)
        }

        function test_cameraHoldUnlocksAndLaunches() {
            var p = center(findChild(lock, "cameraButton"))
            mousePress(root, p.x, p.y)
            wait(700)
            mouseRelease(root, p.x, p.y)
            tryVerify(function() { return !ShellState.locked })
            tryVerify(function() { return AppWindowModel.count > 0 })
        }

        function test_cameraWithPasscodeAsksFirst() {
            LockAuth.passcodeSet = true
            var p = center(findChild(lock, "cameraButton"))
            mousePress(root, p.x, p.y)
            wait(700)
            mouseRelease(root, p.x, p.y)
            tryVerify(function() { return lock.padOpen })
            verify(ShellState.locked)
            compare(AppWindowModel.count, 0)
            waitLanded()
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            tryVerify(function() { return AppWindowModel.count > 0 })
        }

        SignalSpy { id: transportSpy; signalName: "transportInvoked" }

        function mediaSettled() {
            var card = findChild(lock, "lockMedia")
            if (NotificationStore.recentCount >= 3)
                NotificationStore.clear()
            tryVerify(function() { return Math.abs(card.height - (card.compact ? 72 : 148)) < 0.5 }, 3000)
            wait(50)
            return card
        }

        function test_nowPlayingTransport() {
            var card = mediaSettled()
            verify(!card.compact)
            fuzzyCompare(card.height, 148, 0.5)
            transportSpy.target = card
            transportSpy.clear()
            var p = center(findChild(card, "lockMediaPrevious"))
            mouseClick(root, p.x, p.y)
            wait(400)
            p = center(findChild(card, "lockMediaNext"))
            mouseClick(root, p.x, p.y)
            compare(transportSpy.count, 2)
            compare(transportSpy.signalArguments[0][0], "previous")
            compare(transportSpy.signalArguments[1][0], "next")
            var before = Media.playing
            wait(400)
            p = center(findChild(card, "lockMediaPlay"))
            mouseClick(root, p.x, p.y)
            compare(Media.playing, !before)
            Media.playPause()   // restore
            verify(ShellState.locked, "a transport key unlocked")
        }

        // The platter reads Media.position only while it is on screen (each change renders a frame).
        function test_nowPlayingPositionOnlyWhileShown() {
            var card = mediaSettled()
            compare(card.shownPosition, Media.position)
            ShellState.locked = false
            tryVerify(function() { return !card.visible }, 3000)
            compare(card.shownPosition, 0)
            ShellState.locked = true
            tryVerify(function() { return card.visible }, 3000)
            compare(card.shownPosition, Media.position)
        }

        function test_nowPlayingScrubberSeeks() {
            var card = mediaSettled()
            var saved = Media.position
            var bar = findChild(card, "lockMediaScrubber")
            var a = bar.mapToItem(root, bar.width * 0.2, bar.height / 2)
            var b = bar.mapToItem(root, bar.width * 0.75, bar.height / 2)
            mousePress(root, a.x, a.y)
            for (var i = 1; i <= 8; ++i) {
                mouseMove(root, a.x + (b.x - a.x) * i / 8, a.y)
                wait(10)
            }
            verify(card.scrubbing)
            // the knob follows the finger; the player is asked only on release
            verify(Math.abs(card.shownPosition - 0.75 * Media.length) < 2)
            compare(Media.position, saved)
            mouseRelease(root, b.x, b.y)
            verify(!card.scrubbing)
            verify(Math.abs(Media.position - 0.75 * Media.length) < 2)
            compare(findChild(card, "lockMediaElapsed").text, card.format(Media.position))
            verify(ShellState.locked)
            Media.seek(saved)
        }

        function test_nowPlayingCompactWithManyNotifications() {
            for (var k = 0; k < 3; ++k)
                NotificationStore.post({ appName: "App" + k, appId: "org.example.app" + k, summary: "n" + k })
            var card = findChild(lock, "lockMedia")
            verify(card.compact)
            tryVerify(function() { return Math.abs(card.height - 72) < 0.5 }, 3000)
            verify(!findChild(card, "lockMediaScrubber").visible)
            verify(findChild(card, "lockMediaPlay").visible)
            NotificationStore.clear()
        }

        function test_nowPlayingCard() {
            var card = findChild(lock, "lockMedia")
            verify(card.visible)
            compare(findChild(lock, "lockMediaTitle").text, Media.title)
            var before = Media.playing
            tryVerify(function() { return Math.abs(card.height - (card.compact ? 72 : 148)) < 0.5 }, 3000)   // done resizing
            wait(50)
            var p = center(findChild(lock, "lockMediaPlay"))
            mouseClick(root, p.x, p.y)
            compare(Media.playing, !before)
            mouseClick(root, p.x, p.y)
            compare(Media.playing, before)
            // sits above the notification list, never over the buttons
            var list = findChild(lock, "lockNotifications")
            verify(card.y + card.height <= list.y)
            verify(card.y > findChild(lock, "lockClock").y + findChild(lock, "lockClock").height)
        }

        // The player's cover art (MPRIS artUrl, a percent-escaped file URI) shows on the card;
        // odd schemes are dropped and the placeholder glyph comes back.
        function test_nowPlayingArt() {
            const img = findChild(lock, "lockMediaArt")
            verify(img)
            const saved = Media.artUrl
            const url = Qt.resolvedUrl("../screens/lock-dark.png").toString()
            const i = url.lastIndexOf("lock-dark.png")
            Media.artUrl = url.substring(0, i) + "%6cock-dark.png"   // %6c = "l"
            tryCompare(img, "status", Image.Ready, 5000)
            verify(img.visible)
            Media.artUrl = "data:image/png;base64,AAAA"
            tryCompare(img, "source", "", 1000)
            verify(!img.visible)
            Media.artUrl = saved
        }

        function postDeletable() {
            return NotificationStore.post({ appName: "Messages", appId: "org.example.chat", summary: "Alex",
                                            actions: [{ key: "delete", label: "Delete" }] })
        }
        function tapAction() {
            var list = findChild(lock, "lockNotifications")
            list.showExpanded(NotificationStore.get(list.expandedNotification ? list.expandedNotification.id : actionId), null)
            tryVerify(function() { return list.expandedCardItem.expansion > 0.9 })
            var p = center(findChild(list.expandedCardItem, "action.delete"))
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return !list.expandedOpen }, 3000)
        }
        property int actionId: 0

        function test_lockedActionNeedsPasscode() {
            LockAuth.passcodeSet = true
            actionId = postDeletable()
            actionSpy.clear()
            tapAction()
            wait(100)
            compare(actionSpy.count, 0)
            verify(lock.padOpen)
            verify(ShellState.locked)
            waitLanded()
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            tryCompare(actionSpy, "count", 1)
            compare(actionSpy.signalArguments[0][1], "delete")
        }

        // The Settings app sets, changes and removes the device passcode in settings.json (`passcode`
        // record); the lock screen guards the unlock with it right away, with the record's own length.
        function test_settingsAppPasscodeRecordGuardsUnlockLive() {
            verify(ExternalSettings.begin())
            verify(Passcode.set("2468"))
            const record = ExternalSettings.readJson("passcode")
            Passcode.clear()
            tryVerify(function() { return !LockAuth.passcodeSet }, 3000 * Session.timeoutScale)
            compare(LockAuth.digits, 6)

            ExternalSettings.writeJson("passcode", record)
            tryCompare(LockAuth, "passcodeSet", true, 3000 * Session.timeoutScale)
            compare(LockAuth.digits, 4)
            compare(LockAuth.variableLength, false)

            actionId = postDeletable()
            actionSpy.clear()
            tapAction()
            wait(100)
            compare(actionSpy.count, 0)
            verify(lock.padOpen)
            waitLanded()
            typeCode("1111")                                  // wrong: stays locked
            tryCompare(LockAuth, "failedAttempts", 1, 3000 * Session.timeoutScale)
            verify(ShellState.locked)
            var pad = findChild(lock, "passcodePad")
            tryCompare(pad, "entered", "")
            tryVerify(function() { return Math.abs(pad.shakeOffset) < 0.5 }, 3000 * Session.timeoutScale)
            typeCode("2468")
            tryVerify(function() { return !ShellState.locked }, 3000 * Session.timeoutScale)
            tryCompare(actionSpy, "count", 1, 3000 * Session.timeoutScale)
            compare(LockAuth.failedAttempts, 0)

            // Removed in Settings: no code is asked any more.
            ExternalSettings.removeJson("passcode")
            tryCompare(LockAuth, "passcodeSet", false, 3000 * Session.timeoutScale)
            compare(LockAuth.digits, 6)
            ExternalSettings.end()
        }

        function test_lockedActionDroppedWhenPadCancelled() {
            LockAuth.passcodeSet = true
            actionId = postDeletable()
            actionSpy.clear()
            tapAction()
            verify(lock.padOpen)
            var p = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return !lock.padOpen })
            ShellState.locked = false
            wait(50)
            compare(actionSpy.count, 0)
        }

        function test_lockedActionWithoutPasscodeStillWorks() {
            actionId = postDeletable()
            actionSpy.clear()
            tapAction()
            tryCompare(actionSpy, "count", 1)
        }

        // ------------------------------------------- unlock and continue ---
        readonly property string chatApp: "org.tessera.mock.messages"
        function postChat(summary) {
            NotificationStore.clearGroup(chatApp)   // a single card: a tap opens it (a stack would expand)
            return NotificationStore.post({ appName: "Messages", appId: chatApp, summary: summary || "Alex",
                                            body: "See you at 8?", iconName: "mail-unread" })
        }
        // The swipeable row of the newest notification of `key`'s group in the lock list.
        function rowOf(key) {
            const list = findChild(lock, "lockNotifications")
            let row = null
            tryVerify(function() {
                for (let i = 0; i < list.count; ++i) {
                    const cell = list.itemAtIndex(i)
                    if (cell && cell.children[0].group && cell.children[0].group.key === key) {
                        row = findChild(cell.children[0], "notificationRow")
                        return row !== null && row.height > 0
                    }
                }
                return false
            }, 3000)
            listSettled(list)
            return row
        }
        // The list height follows its content one event later (a delayed Binding): wait for it
        // before touching the list, as no finger could within the same event.
        function listSettled(list) {
            tryVerify(function() {
                const want = lock.historyShown ? list.avail : Math.min(list.contentHeight, list.avail)
                return Math.abs(list.height - want) < 0.5
            }, 3000, "the list height follows its content")
        }

        function test_tapNotificationUnlocksAndLaunches() {
            const id = postChat()
            const row = rowOf(chatApp)
            const p = center(row)
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return !ShellState.locked }, 3000)
            tryCompare(ShellState, "foregroundAppId", chatApp, 3000)
            compare(ShellState.pendingLaunchAppId, "")
            // the tap ran after the launch: the notification is handled
            compare(NotificationStore.get(id).id, undefined)
        }

        function test_tapNotificationWithPasscodeShowsPadThenLaunches() {
            LockAuth.passcodeSet = true
            const id = postChat()
            const p = center(rowOf(chatApp))
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return lock.padOpen })
            verify(ShellState.locked)
            compare(ShellState.pendingLaunchAppId, chatApp)
            compare(NotificationStore.pendingId, id)
            compare(AppWindowModel.count, 0)
            tryVerify(function() { return lock.padShown > 0.99 })
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked }, 3000)
            tryCompare(ShellState, "foregroundAppId", chatApp, 3000)
            compare(NotificationStore.pendingId, 0)
        }

        function test_cancelClearsPendingLaunch() {
            LockAuth.passcodeSet = true
            const id = postChat()
            const p = center(rowOf(chatApp))
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return lock.padOpen && lock.padShown > 0.99 })
            compare(ShellState.pendingLaunchAppId, chatApp)
            const c = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, c.x, c.y)
            tryVerify(function() { return !lock.padOpen })
            compare(ShellState.pendingLaunchAppId, "")
            compare(NotificationStore.pendingId, 0)
            // a plain unlock afterwards opens nothing
            LockAuth.passcodeSet = false
            swipeUp(840, 400, 10)
            mouseRelease(root, 196, 400)
            tryVerify(function() { return !ShellState.locked })
            wait(100)
            compare(AppWindowModel.count, 0)
            verify(NotificationStore.get(id).id === id)
        }

        // A sideways drag on a card belongs to the row (reveal), never to the unlock.
        function test_horizontalSwipeOnCardDoesNotUnlock() {
            postChat()
            const row = rowOf(chatApp)
            const p = center(row)
            mousePress(root, p.x + 100, p.y)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, p.x + 100 - i * 10, p.y + (i % 2)); wait(5) }
            verify(row.offset < -50, "row follows the finger: " + row.offset)
            compare(ShellState.lockProgress, 0)
            compare(lock.lift, 0)
            mouseRelease(root, p.x, p.y)
            verify(ShellState.locked)
            row.close()
        }

        // ---- the unlock zone is a sheet (gestures-home-bar.md 7.5): any stroke that starts there is
        // claimed, the cover follows its upward component 1:1 (only vertically), the release decides.

        // A sideways drag in the zone is claimed too: the layer follows its small upward part and
        // settles back on release (was: axis lock, nothing moved).
        function test_sidewaysDragInUnlockZoneFollowsAndSettles() {
            mousePress(root, 120, 820)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, 120 + i * 15, 820 - i); wait(5) }
            verify(findChild(lock, "unlockGesture").active, "claimed")
            fuzzyCompare(lock.lift, 10, 1.5)
            mouseRelease(root, 270, 810, Qt.LeftButton, Qt.NoModifier, 100)
            tryCompare(lock, "lift", 0, 3000)
            verify(ShellState.locked)
        }

        // One stroke from (x0, y0), `len` pt long, `deg` off vertical towards `side` (+1 right, -1
        // left), ~2800 pt/s along the stroke (480 pt/s up at 80 degrees: the commit rule needs ~280 from
        // above the graze strip). Checks the cover (or layer) under the finger mid-way, then the outcome.
        function angleStroke(x0, y0, deg, side, len, pad) {
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity)")
            const a = deg * Math.PI / 180, steps = 8
            const dx = side * len * Math.sin(a), dy = -len * Math.cos(a)
            const tag = (pad ? "pad " : "open ") + deg + " deg from " + x0
            mousePress(root, x0, y0)
            for (let i = 1; i <= steps; ++i) {
                mouseMove(root, x0 + dx * i / steps, y0 + dy * i / steps, 8)
                if (i === steps / 2) {
                    const up = -dy / 2
                    fuzzyCompare(pad ? lock.coverLift : lock.lift, up, 2, tag + ": follows the finger")
                    compare(pad ? lock.lift : lock.coverLift, 0, tag)
                }
            }
            mouseRelease(root, x0 + dx, y0 + dy)
            if (pad) {
                verify(lock.padOpen, tag + ": opens the passcode page")
                waitLanded()
            } else {
                tryVerify(function() { return !ShellState.locked }, 3000, tag + ": unlocks")
            }
            lock._resetState()
            ShellState.locked = true
        }
        // 10 to 80 degrees off vertical, from both corners (starting on the flashlight and camera
        // buttons) and the middle of the strip: every flick unlocks (or opens the passcode page).
        function test_anyAngleFromAnywhereInTheZone() {
            const fl = center(findChild(lock, "flashlightButton"))
            const cam = center(findChild(lock, "cameraButton"))
            const starts = [[fl.x, fl.y, 1], [cam.x, cam.y, -1], [196, 840, 1]]
            for (const pad of [false, true]) {
                LockAuth.passcodeSet = pad
                for (const st of starts)
                    for (const deg of [10, 30, 45, 60, 80])
                        angleStroke(st[0], st[1], deg, st[2], 180, pad)
            }
            verify(!Flashlight.on, "the flashlight was never switched")
            compare(AppWindowModel.count, 0, "the camera never opened")
        }

        // A graze counts only from the bottom strip (Theme.edge.bottom, the home gesture's): the same
        // light flick 80 pt up in the zone settles back, with and without a passcode; a real flick
        // from there (any angle) still commits by the commit rule.
        function test_grazeAboveTheStripDoesNotUnlock() {
            const y = root.height - 80
            verify(y > lock.listBottom, "inside the unlock zone")
            verify(root.height - y > Theme.edge.bottom, "above the strip")
            for (const pad of [false, true]) {
                LockAuth.passcodeSet = pad
                trace(line(196, y, 0, -16, 2), 8, 0)
                verify(!lock.padOpen, "pad " + pad + ": no page")
                tryCompare(lock, "lift", 0, 3000)
                expectRest("graze 80 pt up, pad " + pad)
                trace(line(196, y, 6, -16, 2), 8, 0)
                tryCompare(lock, "lift", 0, 3000)
                expectRest("angled graze 80 pt up, pad " + pad)
                angleStroke(196, y, 60, 1, 180, pad)
                angleStroke(300, y, 30, -1, 180, pad)
            }
        }

        // Sideways first, then up: the release counts, not the start (the face attempt starts too).
        function test_sidewaysThenUpUnlocks() {
            faceOn(2000)
            LockFace.mockResult = "nomatch"
            const before = LockFace.scanCount
            mousePress(root, 120, 840)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, 120 + i * 20, 840 - i * 0.5, 10) }
            compare(LockFace.scanCount, before + 1, "a sideways start starts the face attempt")
            fuzzyCompare(lock.coverLift, 3, 1.5)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, 240, 837 - i * 30, 10) }
            fuzzyCompare(lock.coverLift, 243, 2)
            mouseRelease(root, 240, 597)
            verify(lock.padOpen, "opens the passcode page")
            LockFace.cancel()
            waitLanded()
            lock._resetState()
            LockAuth.passcodeSet = false
            LockFace.resetForTesting()
            ShellState.locked = true
            mousePress(root, 300, 840)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, 300 - i * 25, 840, 10) }
            for (let i = 1; i <= 8; ++i) { mouseMove(root, 150, 840 - i * 30, 10) }
            mouseRelease(root, 150, 600)
            tryVerify(function() { return !ShellState.locked }, 3000, "unlocks")
        }

        // Up a little, then sideways along the bottom: low and not moving up when it lifts.
        function test_upThenSidewaysLowSettles() {
            for (const pad of [false, true]) {
                LockAuth.passcodeSet = pad
                mousePress(root, 100, 845)
                for (let i = 1; i <= 4; ++i) { mouseMove(root, 100, 845 - i * 10, 10) }
                for (let i = 1; i <= 8; ++i) { mouseMove(root, 100 + i * 25, 805, 10) }
                fuzzyCompare(pad ? lock.coverLift : lock.lift, 40, 2, "follows while sideways")
                mouseRelease(root, 300, 805)
                verify(!lock.padOpen)
                tryVerify(function() { return Math.abs(lock.coverLift) < 0.5 && Math.abs(lock.lift) < 0.5 }, 3000)
                verify(ShellState.locked, "pad " + pad)
            }
        }

        // A drag on the notification list scrolls it, never the cover (the zone starts below it).
        // Clearing the list while it is scrolled (or still coasting) must not loop its height.
        function test_listScrollIsNotTheUnlock() {
            NotificationStore.clear()
            for (let i = 0; i < 10; ++i)
                NotificationStore.post({ appName: "App " + i, appId: "org.tessera.mock.app" + i,
                                         summary: "Note " + i, body: "Body " + i, iconName: "mail-unread" })
            const list = findChild(lock, "lockNotifications")
            tryVerify(function() { return list.interactive }, 3000, "the list scrolls")
            listSettled(list)
            const y0 = lock.listBottom - 20
            const top = list.contentY
            mousePress(root, 196, y0)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, 196 - i * 6, y0 - i * 15, 20) }
            mouseRelease(root, 136, y0 - 150, Qt.LeftButton, Qt.NoModifier, 100)
            verify(list.contentY !== top, "the list moved: " + list.contentY)
            compare(lock.lift, 0)
            compare(lock.coverLift, 0)
            compare(ShellState.lockProgress, 0)
            verify(!findChild(lock, "unlockGesture").active)
            verify(ShellState.locked)
            NotificationStore.clear()
            tryCompare(list, "count", 0)
        }

        // ------------------------------------------------------ charging ---
        function test_chargingLineOnConnect() {
            const saved = Battery.charging
            const savedLevel = Battery.level
            Battery.charging = false
            lock.chargingDwell = 400
            Battery.level = 0.82
            const line = findChild(lock, "lockCharging")
            tryCompare(line, "visible", false, 2000)
            Battery.charging = true
            tryCompare(line, "visible", true, 1000)
            verify(findChild(lock, "lockChargingText").text.indexOf("82") >= 0)
            // ...and back to the date after the dwell
            tryCompare(line, "visible", false, 3000)
            tryVerify(function() { return findChild(lock, "lockDate").opacity > 0.99 }, 2000)
            // a tap on the clock while charging shows it again
            const c = center(findChild(lock, "lockClock"))
            mouseClick(root, c.x, c.y)
            tryCompare(line, "visible", true, 1000)
            verify(ShellState.locked)
            Battery.charging = false
            tryCompare(line, "visible", false, 2000)
            lock.chargingDwell = 4000
            Battery.level = 1
            Battery.charging = true
            tryCompare(findChild(lock, "lockChargingText"), "text", "Charged")
            Battery.charging = saved
            Battery.level = savedLevel
        }

        function test_notificationsListPresent() {
            var list = findChild(lock, "lockNotifications")
            verify(list !== null)
            verify(list.y + list.height <= root.height - 100)
        }

        // ------------------------------------- passcode entry (biometrics spec 4) ---
        function test_autoSubmitSixDigits() {
            openPad()
            verify(!findChild(lock, "passcodeOk").visible, "no OK key in digits mode")
            var spy = createTemporaryObject(spyComponent, root, { target: LockAuth, signalName: "verified" })
            typeCode("12345")
            wait(50)
            compare(spy.count, 0)
            tapKey("6")
            // nothing else typed or tapped: the code goes in on its own
            tryCompare(spy, "count", 1)
            tryVerify(function() { return !ShellState.locked })
        }
        function test_autoSubmitFourDigits() {
            LockAuth.passcodeSet = true
            LockAuth.chooseFormat("digits", 4)
            openPad()
            var pad = findChild(lock, "passcodePad")
            compare(pad.digits, 4)
            compare(findChild(pad, "passcodeDots").children.length - 1, 4)   // 4 dots (+ the Repeater)
            typeCode("1234")
            // 4 digits are a whole code: submitted (and wrong for the mock's 123456)
            tryCompare(LockAuth, "failedAttempts", 1)
            tryCompare(pad, "entered", "", 3000)
        }
        // A 4-digit code set in Settings (Auth1 -> services' PasscodeAuth.changeCode, which stores
        // the format): the pad shows 4 dots, a wrong 4-digit code shakes and counts, and the right
        // one opens on the 4th digit with nothing else tapped. Delays still apply after 5 failures.
        function test_fourDigitCodeFromSettings() {
            verify(LockAuth.delegated, "LockAuth forwards to PasscodeAuth")
            var change = createTemporaryObject(spyComponent, root, { target: PasscodeAuth, signalName: "changeFinished" })
            PasscodeAuth.changeCode(PasscodeAuth.mockCode, "2580", "digits")
            tryCompare(change, "count", 1)
            compare(change.signalArguments[0][0], true)
            compare(LockAuth.kind, "digits")
            compare(LockAuth.digits, 4)
            verify(LockAuth.formatKnown)

            openPad()
            var pad = findChild(lock, "passcodePad")
            compare(pad.digits, 4)
            verify(!pad.variableLength)
            compare(findChild(pad, "passcodeDots").children.length - 1, 4)   // 4 dots (+ the Repeater)
            verify(!findChild(lock, "passcodeOk").visible, "no OK key")
            // wrong: shake, error haptic, all dots empty together
            typeCode("1111")
            tryCompare(LockAuth, "failedAttempts", 1)
            compare(Haptics.lastEvent, "notification-error")
            var moved = false
            for (var i = 0; i < 20 && !moved; ++i) {
                moved = Math.abs(pad.shakeOffset) > 1
                wait(10)
            }
            verify(moved, "the dots shake")
            tryCompare(pad, "entered", "", 3000)
            verify(ShellState.locked)
            // right: three digits do nothing, the fourth opens
            var verified = createTemporaryObject(spyComponent, root, { target: LockAuth, signalName: "verified" })
            typeCode("258")
            wait(50)
            compare(verified.count, 0)
            verify(ShellState.locked)
            tapKey("0")
            tryCompare(verified, "count", 1)
            tryVerify(function() { return !ShellState.locked })
            compare(Haptics.lastEvent, "notification-success")
            compare(LockAuth.failedAttempts, 0)

            // the escalating delays apply to 4-digit codes too
            ShellState.locked = true
            lock._resetState()
            openPad()
            pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 5; ++n) {
                typeCode("0000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            verify(LockAuth.lockedOut)
            compare(LockAuth.lockoutRemaining, 60)
            compare(findChild(lock, "passcodeTitle").text, "Phone Unavailable")
            tapKey(2)
            compare(pad.entered, "")
        }

        // Custom format: OK sits in the keypad grid right of 0, above Cancel; disabled while empty.
        function test_customModeShowsOkInGrid() {
            LockAuth.variableLength = true
            openPad()
            var ok = findChild(lock, "passcodeOk")
            verify(ok.visible)
            var okc = center(ok)
            var zero = center(findChild(lock, "key0"))
            var cancel = center(findChild(lock, "passcodeCancel"))
            verify(okc.x > zero.x + 78, "right of 0: " + okc.x + " vs " + zero.x)
            verify(Math.abs(okc.y - zero.y) < 1, "same row as 0")
            verify(okc.y < cancel.y, "above Cancel")
            // the cell left of 0 is empty (face key only when face unlock is allowed)
            verify(!findChild(lock, "passcodeFaceKey").visible)
        }
        function test_okDisabledWhenEmpty() {
            LockAuth.variableLength = true
            openPad()
            var ok = findChild(lock, "passcodeOk")
            compare(ok.opacity, 0.3)
            var spy = createTemporaryObject(spyComponent, root, { target: LockAuth, signalName: "verified" })
            var p = center(ok)
            mouseClick(root, p.x, p.y)
            wait(50)
            compare(spy.count, 0)
            tapKey("1")
            tryCompare(ok, "opacity", 1)
        }
        function test_inputIgnoredWhileVerifying() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            typeCode("12345")
            // a check is running (another code): taps are dropped, not queued
            LockAuth.verify("000000")
            verify(LockAuth.busy)
            verify(!pad.accepting)
            tapKey("9")
            compare(pad.entered, "12345")
            tryVerify(function() { return !LockAuth.busy })
            // that code was wrong: the pad shook and emptied, then takes input again
            tryVerify(function() { return pad.accepting }, 3000)
            compare(pad.entered, "")
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
        }
        // Wrong code: shake under way at 50 ms, every dot empties together at 380 ms.
        function test_wrongCodeClearsAll() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            typeCode("111111")
            tryCompare(LockAuth, "failedAttempts", 1)
            const t0 = Date.now()
            compare(Haptics.lastEvent, "notification-error")
            wait(50)
            verify(Math.abs(pad.shakeOffset) > 0.5, "shaking: " + pad.shakeOffset)
            compare(pad.entered, "111111", "dots stay filled during the shake")
            // input is not taken while the dots shake
            tapKey("4")
            compare(pad.entered, "111111")
            tryCompare(pad, "entered", "", 2000)
            verify(Date.now() - t0 >= 300, "cleared after " + (Date.now() - t0) + " ms")
            tryVerify(function() { return pad.accepting })
            tapKey("4")
            compare(pad.entered, "4")
        }
        // Assumed format: two wrong codes turn the message line into "Passcode Options".
        function test_passcodeOptionsAfterTwoFailuresWhenAssumed() {
            LockAuth.formatKnown = false
            openPad()
            var pad = findChild(lock, "passcodePad")
            var options = findChild(lock, "passcodeOptions")
            verify(!options.visible)
            typeCode("000000")
            tryCompare(LockAuth, "failedAttempts", 1)
            tryCompare(pad, "entered", "", 3000)
            verify(!options.visible)
            compare(findChild(lock, "passcodeMessage").text, "1 Failed Passcode Attempt")
            typeCode("000000")
            tryCompare(LockAuth, "failedAttempts", 2)
            tryVerify(function() { return options.visible })
            compare(options.text, "Passcode Options")
            compare(options.Accessible.role, Accessible.Button)
            verify(!findChild(lock, "passcodeMessage").visible)
        }
        function test_noPasscodeOptionsWhenFormatKnown() {
            openPad()
            var pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 3; ++n) {
                typeCode("000000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            verify(!findChild(lock, "passcodeOptions").visible)
            compare(findChild(lock, "passcodeMessage").text, "3 Failed Passcode Attempts")
        }
        function test_optionsSwitchToCustom() {
            LockAuth.formatKnown = false
            openPad()
            var pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 2; ++n) {
                typeCode("000000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            var options = findChild(lock, "passcodeOptions")
            tryVerify(function() { return options.visible })
            var p = center(options)
            mouseClick(root, p.x, p.y)
            var sheet = findChild(lock, "passcodeOptionsSheet")
            tryVerify(function() { return sheet.visible && pad.optionsOpen })
            verify(findChild(sheet, "passcodeOption4").visible)
            verify(findChild(sheet, "passcodeOption6").visible)
            var custom = findChild(sheet, "passcodeOptionCustom")
            tryVerify(function() { var c = center(custom); return c.y < root.height - 40 && c.y > 400 }, 3000)
            p = center(custom)
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return !pad.optionsOpen })
            verify(LockAuth.variableLength)
            compare(LockAuth.sessionFormat, "custom")
            var ok = findChild(lock, "passcodeOk")
            verify(ok.visible)
            // a custom-length code: no auto-submit at 6, OK sends it; the format is learned
            typeCode("123456")
            wait(50)
            verify(ShellState.locked)
            p = center(ok)
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return !ShellState.locked })
            verify(LockAuth.formatKnown)
            compare(LockAuth.sessionFormat, "")
            // 6 digits typed: learned as digits / 6 (only the length is stored)
            compare(LockAuth.kind, "digits")
            compare(LockAuth.digits, 6)
        }
        function test_optionsSheetCancel() {
            LockAuth.formatKnown = false
            openPad()
            var pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 2; ++n) {
                typeCode("000000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            var p = center(findChild(lock, "passcodeOptions"))
            mouseClick(root, p.x, p.y)
            var cancel = findChild(lock, "passcodeOptionsCancel")
            tryVerify(function() { var c = center(cancel); return c.y < root.height - 20 }, 3000)
            wait(400)
            p = center(cancel)
            mouseClick(root, p.x, p.y)
            tryVerify(function() { return !pad.optionsOpen })
            compare(LockAuth.sessionFormat, "")
            compare(LockAuth.digits, 6)
        }
        // Delays: "Phone Unavailable", "Try again in N minutes", keypad at 40 %.
        function test_lockoutTitleAndMinutes() {
            compare(lock._lockoutText(59), "Try again in 1 minute")
            compare(lock._lockoutText(61), "Try again in 2 minutes")
            compare(lock._lockoutText(300), "Try again in 5 minutes")
            compare(lock._lockoutText(899), "Try again in 15 minutes")
            compare(lock._lockoutText(3600), "Try again in 1 hour")
            compare(lock._lockoutText(3601), "Try again in 1 hour")
            LockAuth.lockoutScale = 0.05   // 5th failure: 3 s instead of 1 min
            openPad()
            var pad = findChild(lock, "passcodePad")
            for (var n = 1; n <= 5; ++n) {
                typeCode("000000")
                tryCompare(LockAuth, "failedAttempts", n)
                tryCompare(pad, "entered", "", 3000)
            }
            verify(LockAuth.lockedOut)
            compare(findChild(lock, "passcodeTitle").text, "Phone Unavailable")
            compare(findChild(lock, "passcodeMessage").text, "Try again in 1 minute")
            tryCompare(findChild(lock, "passcodeKeypad"), "opacity", 0.4, 2000)
            // the delay ends on its own; the count stays until a right code
            tryVerify(function() { return !LockAuth.lockedOut }, 8000)
            tryCompare(findChild(lock, "passcodeTitle"), "text", "Enter Passcode", 2000)
            compare(findChild(lock, "passcodeMessage").text, "5 Failed Passcode Attempts")
            tryCompare(findChild(lock, "passcodeKeypad"), "opacity", 1, 2000)
        }
        // Quick answers never dim the keypad (no flicker): it only fades after 150 ms of checking.
        function test_quickVerifyDoesNotDim() {
            openPad()
            var keypad = findChild(lock, "passcodeKeypad")
            var minOpacity = 1
            typeCode("111111")
            for (var i = 0; i < 20; ++i) {
                minOpacity = Math.min(minOpacity, keypad.opacity)
                wait(10)
            }
            verify(minOpacity > 0.99, "dimmed to " + minOpacity)
        }

        // --------------------------------- keyboard entry (custom, task LS-4) ---
        function test_keyboardEntryForLetterPasswords() {
            LockAuth.variableLength = true
            openPad()
            var pad = findChild(lock, "passcodePad")
            var link = findChild(lock, "passcodeUseKeyboard")
            verify(link.visible)
            compare(link.text, "Use Keyboard")
            var p = center(link)
            mouseClick(root, p.x, p.y)
            verify(pad.keyboardMode)
            var field = findChild(lock, "passcodeField")
            verify(field.visible && field.activeFocus)
            verify(!findChild(lock, "passcodeKeypad").visible)
            compare(field.echoMode, TextInput.Password)
            // letters reach the check (the mock's code is 123456: wrong)
            keyClick(Qt.Key_A)
            keyClick(Qt.Key_B)
            keyClick(Qt.Key_7)
            compare(field.text, "ab7")
            keyClick(Qt.Key_Return)
            tryCompare(LockAuth, "failedAttempts", 1)
            tryCompare(field, "text", "", 3000)
            for (var i = 1; i <= 6; ++i)
                keyClick(Qt.Key_0 + i)
            keyClick(Qt.Key_Return)
            tryVerify(function() { return !ShellState.locked })
            verify(!pad.keyboardMode)
        }
        function test_keyboardModeBackToKeypad() {
            LockAuth.variableLength = true
            openPad()
            var pad = findChild(lock, "passcodePad")
            var link = findChild(lock, "passcodeUseKeyboard")
            var p = center(link)
            mouseClick(root, p.x, p.y)
            verify(pad.keyboardMode)
            compare(link.text, "Use Keypad")
            p = center(link)
            mouseClick(root, p.x, p.y)
            verify(!pad.keyboardMode)
            verify(findChild(lock, "passcodeKeypad").visible)
            verify(!findChild(lock, "passcodeField").activeFocus)
            // not offered in digits mode
            LockAuth.variableLength = false
            verify(!link.visible)
        }

        // ---------------------------------------- face unlock (biometrics 7) ---
        function faceOn(latency) {
            LockAuth.passcodeSet = true
            LockFace.mockEnrolled = true
            LockFace.enabled = true
            LockFace.mockLatencyMs = latency === undefined ? 100 : latency
            // The owner already unlocked with the passcode this boot: services' FaceAuth otherwise
            // requires the passcode after a restart (biometrics 5.1).
            LockFace.noteUnlock("passcode")
            verify(LockFace.allowed, "face unlock allowed (" + LockFace.requireReason + ")")
        }
        function wake() {
            ShellState.screenOn = false
            ShellState.screenOn = true
        }
        function test_noPadlockWhenFaceOff() {
            LockAuth.passcodeSet = true
            verify(!findChild(lock, "lockGlyph").visible)
            faceOn()
            verify(findChild(lock, "lockGlyph").visible)
            compare(findChild(lock, "lockGlyph").Accessible.name, "Locked")
            var g = findChild(lock, "lockGlyph").mapToItem(root, 0, 0)
            compare(g.y, 50)
            verify(Math.abs(g.x + 11 - root.width / 2) < 1)
        }
        function test_wakeScansAndMatchOpensPadlock() {
            faceOn()
            var glyph = findChild(lock, "lockGlyph")
            wake()
            compare(LockFace.state, "FaceScanning")
            compare(LockFace.lastReason, "wake")
            tryVerify(function() { return LockFace.matched })
            verify(glyph.open)
            tryVerify(function() { return glyph.openAmount > 0.9 })
            compare(glyph.Accessible.name, "Unlocked")
            var hint = findChild(lock, "lockOpenHint")
            tryVerify(function() { return hint.visible && hint.opacity > 0.9 })
            compare(hint.text, "Swipe up to open")
            verify(!findChild(lock, "lockHint").visible)
            verify(ShellState.locked, "a match alone never unlocks (Open on Match off)")
            // the screen going off ends the match; the padlock closes without animation
            ShellState.screenOn = false
            verify(!LockFace.matched)
            compare(glyph.openAmount, 0)
        }
        function test_swipeUnlocksWithoutPadWhenMatched() {
            faceOn()
            wake()
            tryVerify(function() { return LockFace.matched })
            // the layer follows the finger 1:1 like a phone without passcode
            mousePress(root, 196, 840)
            for (var i = 1; i <= 5; ++i) {
                mouseMove(root, 196, 840 - i * 30)
                wait(5)
            }
            verify(Math.abs(lock.lift - 150) < 20, "lift " + lock.lift)
            compare(lock.padShown, 0)
            for (i = 6; i <= 10; ++i) {
                mouseMove(root, 196, 840 - i * 30)
                wait(5)
            }
            mouseRelease(root, 196, 540)
            verify(!lock.padOpen)
            tryVerify(function() { return !ShellState.locked })
            compare(LockFace.state, "FaceIdle")
        }
        function test_matchWhilePadOpenUnlocks() {
            faceOn(400)
            openPad()
            var pad = findChild(lock, "passcodePad")
            // the swipe up started a rescan ("pad"); the user types meanwhile
            compare(LockFace.lastReason, "pad")
            tapKey("1"); tapKey("2")
            compare(pad.entered, "12")
            const haptics = Haptics.eventCount
            tryVerify(function() { return LockFace.matched || !ShellState.locked }, 3000)
            // the digits are dropped and the layer leaves from the pad, no haptic
            tryVerify(function() { return !ShellState.locked })
            compare(Haptics.eventCount, haptics)
            compare(LockAuth.failedAttempts, 0)
        }
        function test_padRescansOnlyOnce() {
            faceOn(100)
            LockFace.mockResult = "nomatch"
            openPad()
            tryCompare(LockFace, "state", "FaceFailed")
            compare(LockFace.scanCount, 1)
            var p = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, p.x, p.y)
            tryCompare(lock, "padShown", 0, 3000)
            openPad()
            wait(50)
            compare(LockFace.scanCount, 2, "reopening the pad rescans once more")
            tryCompare(LockFace, "state", "FaceFailed")
            compare(LockFace.failedAttempts, 2)
        }
        function test_faceKeyOnlyWhenAllowed() {
            LockAuth.passcodeSet = true
            openPad()
            var key = findChild(lock, "passcodeFaceKey")
            verify(!key.visible, "face off")
            faceOn(150)
            verify(key.visible)
            compare(key.Accessible.name, "Try face unlock again")
            // left of 0, same row
            var k = center(key), zero = center(findChild(lock, "key0"))
            verify(k.x < zero.x - 78 && Math.abs(k.y - zero.y) < 1)
            // tapping it scans ("pad")
            LockFace.mockResult = "nomatch"
            var p = center(key)
            mouseClick(root, p.x, p.y)
            compare(LockFace.state, "FaceScanning")
            tryCompare(LockFace, "state", "FaceFailed")
            // the policy wants the passcode: no face key
            LockFace.mockRequireReason = "boot"
            verify(!key.visible)
        }
        function test_requireReasonMessage() {
            faceOn()
            LockFace.mockRequireReason = "boot"
            openPad()
            var msg = findChild(lock, "passcodeMessage")
            compare(msg.text, "Your passcode is required after a restart")
            LockFace.mockRequireReason = "idle"
            compare(msg.text, "Your passcode is required after 48 hours")
            LockFace.mockRequireReason = "faceFailures"
            compare(msg.text, "Face not recognized. Enter your passcode.")
            LockFace.mockRequireReason = "lockdown"
            compare(msg.text, "Your passcode is required")
            // failures win over the reason (4.7)
            typeCode("000000")
            tryCompare(LockAuth, "failedAttempts", 1)
            compare(msg.text, "1 Failed Passcode Attempt")
            // and the resting screen stays quiet: padlock closed, no scan
            verify(!findChild(lock, "passcodeFaceKey").visible)
        }
        function test_powerMenuForcesPasscode() {
            faceOn()
            ShellState.powerMenuOpen = true
            ShellState.powerMenuOpen = false
            compare(LockFace.requireReason, "lockdown")
            verify(!LockFace.allowed)
            wake()
            compare(LockFace.state, "FaceIdle", "no scan while the passcode is required")
            // a right passcode clears it
            openPad()
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(LockFace.requireReason, "")
        }
        function test_noScanArcBefore500ms() {
            faceOn(1200)
            var glyph = findChild(lock, "lockGlyph")
            var arc = findChild(lock, "lockScanArc")
            wake()
            verify(LockFace.scanning)
            wait(300)
            verify(!arc.visible, "no arc for quick results")
            tryVerify(function() { return arc.visible }, 1500)
            tryVerify(function() { return LockFace.matched }, 3000)
            tryVerify(function() { return !arc.visible }, 1000)
        }
        // Automatic (wake) failures are silent; a scan the user asked for buzzes. The padlock shakes either way.
        function test_autoFailNoHaptic() {
            faceOn(100)
            LockFace.mockResult = "nomatch"
            var glyph = findChild(lock, "lockGlyph")
            const before = Haptics.eventCount
            wake()
            tryCompare(LockFace, "state", "FaceFailed")
            var moved = false
            for (var i = 0; i < 20 && !moved; ++i) {
                moved = Math.abs(glyph.shakeOffset) > 0.5
                wait(10)
            }
            verify(moved, "padlock shakes")
            wait(100)
            compare(Haptics.eventCount, before)
        }
        function test_tapRetryFailHaptic() {
            faceOn(100)
            LockFace.mockResult = "nomatch"
            wake()
            tryCompare(LockFace, "state", "FaceFailed")
            const before = Haptics.eventCount
            var p = center(findChild(lock, "lockGlyph"))
            mouseClick(root, p.x, p.y)
            compare(LockFace.state, "FaceScanning")
            compare(LockFace.lastReason, "tap")
            tryCompare(LockFace, "state", "FaceFailed")
            tryCompare(Haptics, "lastEvent", "notification-error")
            compare(Haptics.eventCount, before + 1)
            verify(ShellState.locked)
            verify(!lock.hintShown, "the padlock tap is not a wallpaper tap")
        }
        function test_cameraBusyShowsUnavailableOnPad() {
            faceOn(50)
            LockFace.mockResult = "busy"
            openPad()
            tryCompare(LockFace, "state", "FaceCameraBusy")
            var msg = findChild(lock, "passcodeMessage")
            compare(msg.text, "Face unlock unavailable")
            var key = findChild(lock, "passcodeFaceKey")
            verify(key.visible)
            verify(key.children[0].opacity < 0.5, "face key dimmed")
            tryCompare(msg, "text", "", 5000)
        }
        function test_blinkHint() {
            // The mock blink resolves latency / 2 after the face: longer than the 1 s hint delay.
            faceOn(2400)
            LockFace.requireBlink = true
            wake()
            tryCompare(LockFace, "state", "FaceAwaitingBlink", 4000)
            var hint = findChild(lock, "lockOpenHint")
            verify(!hint.visible)
            tryVerify(function() { return hint.visible && hint.text === "Blink to unlock" }, 2500)
            tryVerify(function() { return LockFace.matched }, 3000)
            compare(hint.text, "Swipe up to open")
        }
        // Open on Match (LS-3): the match alone unlocks, no drag.
        function test_openOnMatchUnlocks() {
            faceOn(100)
            LockFace.openOnMatch = true
            // Turning Open on Match on is a settings change: the passcode is due once more (5.1 rule 6).
            LockFace.noteUnlock("passcode")
            verify(LockFace.allowed)
            wake()
            tryVerify(function() { return !ShellState.locked }, 3000)
            compare(LockFace.state, "FaceIdle")
        }
        // A match reveals "When Unlocked" previews on the lock screen (7.4, NT-1).
        function test_matchRevealsPreviews() {
            NotificationStore.clear()
            SettingsStore.setValue("notifications.previews", "whenUnlocked")
            NotificationStore.notify("Messages", "Alex", "See you at eight", "", "org.tessera.mock.messages")
            var list = findChild(lock, "lockNotifications")
            tryCompare(list, "count", 1)
            verify(NotificationStore.previewsHidden)
            var body = null
            tryVerify(function() { body = findChild(list, "cardBody"); return body !== null })
            compare(body.text, "Notification")
            faceOn(100)
            wake()
            tryVerify(function() { return LockFace.matched })
            verify(ShellState.lockAuthenticated)
            verify(NotificationStore.lockAuthenticated)
            verify(!NotificationStore.previewsHidden)
            tryCompare(body, "text", "See you at eight")
            ShellState.screenOn = false
            verify(!ShellState.lockAuthenticated)
            verify(NotificationStore.previewsHidden)
            compare(body.text, "Notification")
            NotificationStore.clear()
        }
        function test_reduceMotionCrossfadesPadlock() {
            ShellState.reduceMotion = true
            faceOn(100)
            var glyph = findChild(lock, "lockGlyph")
            wake()
            tryVerify(function() { return LockFace.matched })
            // no swing, no bump: the open shackle crossfades in
            compare(glyph.openAmount, 1)
            var shackle = findChild(glyph, "lockGlyphShackle")
            tryCompare(shackle, "opacity", 1, 1000)
        }
    }

    Component { id: spyComponent; SignalSpy {} }
}
