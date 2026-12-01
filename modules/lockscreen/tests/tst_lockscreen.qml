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
            lock._resetState()
            ShellState.locked = true
        }
        function cleanup() {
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
        function tapKey(digit) {
            var p = center(findChild(lock, "key" + digit))
            mouseClick(root, p.x, p.y)
        }
        function typeCode(code) {
            for (var i = 0; i < code.length; ++i)
                tapKey(code[i])
        }
        function openPad() {
            LockAuth.passcodeSet = true
            swipeUp(700, 300, 10)
            mouseRelease(root, 196, 300)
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

        function test_swipeFromMiddleUnlocks() {
            swipeUp(500, 150, 10)
            mouseRelease(root, 196, 150)
            tryVerify(function() { return !ShellState.locked })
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
            mousePress(root, 196, 700)
            mouseMove(root, 196, 660); wait(10)
            mouseMove(root, 196, 600); wait(10)
            mouseMove(root, 196, 500); wait(10)
            // 1:1: 200 px of finger travel is exactly 200 px of layer travel
            fuzzyCompare(layer.y, -200, 2)
            fuzzyCompare(ShellState.lockProgress, 200 / root.height, 0.01)
            verify(ShellState.locked)
            // follows back down, too
            mouseMove(root, 196, 650); wait(10)
            fuzzyCompare(layer.y, -50, 2)
            mouseRelease(root, 196, 650)
            wait(150) // let the release velocity die: the fling must not unlock
            tryCompare(lock, "lift", 0, 3000)
            compare(ShellState.lockProgress, 0)
            verify(ShellState.locked)
        }

        function test_rubberBandWhenPulledDown() {
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 400)
            mouseMove(root, 196, 420); wait(10)
            mouseMove(root, 196, 480); wait(10)
            mouseMove(root, 196, 700); wait(10)
            // pulled 300 px down: moves, but far less than the finger
            verify(layer.y > 20)
            verify(layer.y < 150)
            compare(ShellState.lockProgress, 0)
            mouseRelease(root, 196, 700)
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

        function test_correctCodeUnlocks() {
            openPad()
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(Haptics.lastEvent, "notification-success")
            compare(LockAuth.failedAttempts, 0)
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

        function test_cancelReturnsToLock() {
            openPad()
            var p = center(findChild(lock, "passcodeCancel"))
            mouseClick(root, p.x, p.y)
            verify(!lock.padOpen)
            tryCompare(lock, "padShown", 0, 3000)
            verify(ShellState.locked)
            // swiping works again
            swipeUp(700, 300, 10)
            mouseRelease(root, 196, 300)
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
            swipeUp(700, 300, 10)
            mouseRelease(root, 196, 300)
            tryVerify(function() { return lock.padOpen })
            compare(LockAuth.failedAttempts, 1)
            typeCode("123456")
            tryVerify(function() { return !ShellState.locked })
            compare(LockAuth.failedAttempts, 0)
        }

        function test_passcodeSwipeLiftsLayerAndFadesPad() {
            LockAuth.passcodeSet = true
            var layer = findChild(lock, "lockLayer")
            mousePress(root, 196, 700)
            mouseMove(root, 196, 680); wait(10)
            mouseMove(root, 196, 600); wait(10)
            mouseMove(root, 196, 500); wait(10)
            // layer follows, but only a little (rubber band, < 15% of height)
            verify(layer.y < -10)
            verify(layer.y > -lock.height * 0.15)
            verify(lock.padShown > 0.1 && lock.padShown < 1)
            mouseRelease(root, 196, 500)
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

        function test_nowPlayingCard() {
            var card = findChild(lock, "lockMedia")
            verify(card.visible)
            compare(findChild(lock, "lockMediaTitle").text, Media.title)
            var before = Media.playing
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

        function test_notificationsListPresent() {
            var list = findChild(lock, "lockNotifications")
            verify(list !== null)
            verify(list.y + list.height <= root.height - 100)
        }
    }
}
