import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.LockScreen
import Tessera.Notifications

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
            Flashlight.on = false
            AppWindowModel.closeAll()
            // Most tests act on single cards: list mode (the default "stack" has tests of its own).
            SettingsStore.setValue("notifications.lockDisplay", "list")
            lock._resetState()
            ShellState.locked = true
        }
        function cleanup() {
            SettingsStore.remove("notifications.lockDisplay")
            ExternalSettings.end()
            Passcode.clear()
            LockAuth.reset()
            LockAuth.passcodeSet = false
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
            tryVerify(function() { return lock.padOpen && lock.padShown > 0.99 })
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
            tryCompare(lock, "lift", 0, 3000)
            compare(findChild(lock, "lockLayer").y, 0)
        }

        // No success haptic (the layer flying away is the feedback), no key ticks by default.
        function test_correctCodeUnlocks() {
            openPad()
            const ticks = Haptics.eventCount
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(Haptics.eventCount, ticks)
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

        // Layout of 4.3: Cancel / Delete in the bottom row, 78 pt keys from y 250.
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
            verify(Math.abs(p1.y - 250) < 1, "keypad top " + p1.y)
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
            compare(LockAuth.lockoutSecondsFor(4), 0)
            compare(LockAuth.lockoutSecondsFor(5), 30)
            compare(LockAuth.lockoutSecondsFor(6), 60)
            compare(LockAuth.lockoutSecondsFor(7), 300)
            compare(LockAuth.lockoutSecondsFor(8), 900)
            compare(LockAuth.lockoutSecondsFor(9), 3600)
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
            compare(LockAuth.failedAttempts, 1)
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(LockAuth.failedAttempts, 0)
        }

        function test_passcodeSwipeLiftsLayerAndFadesPad() {
            LockAuth.passcodeSet = true
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 840)
            mouseMove(root, 196, 820); wait(10)
            mouseMove(root, 196, 740); wait(10)
            mouseMove(root, 196, 640); wait(10)
            // layer follows, but only a little (rubber band, < 15% of height)
            verify(layer.y < -10)
            verify(layer.y > -lock.height * 0.15)
            verify(lock.padShown > 0.1 && lock.padShown < 1)
            mouseRelease(root, 196, 640)
            wait(100)
            tryVerify(function() { return lock.padOpen && lock.padShown > 0.99 })
            tryCompare(lock, "lift", 0, 3000)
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
            tryVerify(function() { return !LockAuth.passcodeSet }, 1000 * Session.timeoutScale)
            compare(LockAuth.digits, 6)

            ExternalSettings.writeJson("passcode", record)
            tryCompare(LockAuth, "passcodeSet", true, 1000 * Session.timeoutScale)
            compare(LockAuth.digits, 4)
            compare(LockAuth.variableLength, false)

            actionId = postDeletable()
            actionSpy.clear()
            tapAction()
            wait(100)
            compare(actionSpy.count, 0)
            verify(lock.padOpen)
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
            tryCompare(LockAuth, "passcodeSet", false, 1000 * Session.timeoutScale)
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
            return row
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

        // A sideways drag on empty wallpaper does not lift the layer either (axis lock).
        function test_horizontalDragInUnlockZoneDoesNothing() {
            mousePress(root, 120, 820)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, 120 + i * 15, 820 - i); wait(5) }
            compare(lock.lift, 0)
            mouseRelease(root, 270, 810)
            wait(100)
            verify(ShellState.locked)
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
    }
}
