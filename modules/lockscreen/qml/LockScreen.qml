// Tessera.LockScreen / LockScreen - date and big clock, notifications stacked
// from the bottom, flashlight/camera buttons, swipe up anywhere to unlock.
//
// Three stacked parts (docs/specs/lock-swipe-to-passcode.md 2.1), bottom to top:
//   lockWallpaperLayer  the lock wallpaper, scrims and dark veil (opaque, full screen)
//   lockPadPage         the blurred backdrop and the passcode keypad (never moves)
//   lockLayer           the cover: clock, notifications, media, buttons, hints
//
// Without a passcode (or after a face match) an upward drag moves the wallpaper
// and the cover together 1:1 (`lift`, rubber band when pulled down); on release
// the projected travel decides between unlocking (they fly off on a spring that
// inherits the finger velocity) and springing back.
// With a passcode the same drag pushes only the cover up 1:1 (`coverLift`): the
// wallpaper stays and blurs in place, the keypad fades in under it. On a commit
// the cover keeps travelling to the top on a spring, else it falls back.
//
// ShellState.lockProgress follows `lift` (0 covering .. 1 gone) so the wallpaper
// can zoom the home screen into place; on the passcode path it stays 0 until the
// code (or a face match) is accepted, then follows `padUnlock`. `locked` flips to
// false once the lock screen has left, so that zoom is not cut short.
import QtQuick
import QtQuick.Effects
import Tessera.Core
import Tessera.Services
import Tessera.Wallpaper
import Tessera.Notifications

Item {
    id: root

    // The lock screen is still on screen while it leaves after a successful unlock.
    property bool exiting: false
    // The passcode page is up or on its way (passcode mode only): from the commit until it has
    // gone back to the lock screen or the unlock finished.
    property bool padOpen: false
    // How far the cover (lock content) is pushed up on the passcode path, pt (0 = resting,
    // height = gone, the passcode page fully shown). Negative: pulled below its rest.
    readonly property real coverLift: coverSpring.value
    // 0..1 progress of the passcode page (finger driven while dragging); the cover position,
    // the blur and the keypad all derive from it.
    readonly property real padProgress: _xfading ? xfade.value : Motion.clamp(coverLift / Math.max(1, height), 0, 1)
    // 0..1 unlock that leaves from the passcode page (fade of the page, zoom of home).
    readonly property real padUnlock: Motion.clamp(padUnlockSpring.value, 0, 1)
    // 0..1 keypad shown (0 again while an unlock fades the page out).
    readonly property real padShown: padProgress * (1 - padUnlock)
    // The page is in place: the keys take input.
    readonly property bool padLanded: padOpen && !_xfading && coverLift >= height * padLandedAt
    // How long the passcode page waits untouched before it goes back to the lock screen (ms).
    property int padIdleTimeout: 10000
    // How far wallpaper and cover are lifted, pt (0 = resting, height = gone): the "allowed in" path.
    readonly property real lift: layerLift.value

    // Ink for text and marks drawn directly on the lock wallpaper (clock, date, hints, home
    // indicator, padlock): white on dark art, dark on light art (the wallpaper's own known
    // luminance, no sampling). The dark legibility scrims are dropped on light art.
    // Local until core has an adaptive Theme.onWallpaper (docs/core-requests/lockscreen.md).
    readonly property bool lightWallpaper: lockWallpaper.lightArt
    readonly property color ink: lightWallpaper ? Qt.rgba(0.11, 0.11, 0.12, 0.92) : Theme.onWallpaper
    readonly property color inkSecondary: lightWallpaper ? Qt.rgba(0.11, 0.11, 0.12, 0.62) : Theme.onWallpaperSecondary
    readonly property real travel: height * 0.4

    // ---- passcode path tuning (lock-swipe-to-passcode.md 2.3 / 2.4, est., tune on the FP4)
    // Release: commit when the finger is not moving down faster than this (pt/s)...
    readonly property real commitMinVelocity: Theme.edge.backVelocity
    // ...has moved at least this far (pt)...
    readonly property real commitMinTravel: Theme.edge.flickMinTravel
    // ...and the projected travel reaches this fraction of the height (0.2 x 851 = 170 pt).
    readonly property real commitFraction: 0.2
    // The keys take input from this fraction of the cover travel on.
    readonly property real padLandedAt: 0.9
    // The keypad rises this far into place (parallax, ~1/13 of the finger speed).
    readonly property real padDrift: 48

    // Bottom strip where an upward drag unlocks (spec: 80 pt, quick controls and home indicator).
    readonly property real unlockZone: 80
    // Bottom edge of the content list (live activities, now playing, notifications).
    readonly property real listBottom: height - 128
    // How long the charging line replaces the date (on connect, on wake, on a tap on the clock).
    property int chargingDwell: 4000
    // Top of the content block (now playing / notifications); above it is empty wallpaper.
    readonly property real contentTop: mediaCard.visible ? mediaCard.y : notificationsTop
    readonly property real notificationsTop: pile.visible ? pile.y : (notifications.visible ? notifications.y : listBottom)

    // ---- layout grid (spec lockscreen.md 3.1, FP4 points)
    // On a screen shorter than 760 pt (the reference is 851) the date/clock block rides up to 20 pt
    // higher, so the notifications and the media card get the room back.
    readonly property real blockShift: Math.round(Motion.clamp((760 - height) / 6, 0, 20))
    readonly property real dateTop: 76 - blockShift
    readonly property real clockTop: 98 - blockShift
    // The clock block ends here; the content may grow up to `freeTop` (24 pt below it).
    readonly property real clockBottom: 190 - blockShift
    readonly property real freeTop: clockBottom + 24
    // 108 pt clock (Theme.lockClock is 96 pt: local token, see docs/core-requests/lockscreen.md).
    readonly property font clockFont: Qt.font({ family: Theme.lockClock.family, pixelSize: 108,
                                                weight: Theme.lockClock.weight, letterSpacing: Theme.lockClock.letterSpacing })

    // ---- recent notifications: display modes and history (3.7, 11.3)
    // Settings notifications.lockDisplay: "count" | "stack" (default) | "list".
    readonly property string displayMode: {
        // (the revision is used, so the compiled binding keeps the dependency)
        var m = SettingsStore.revision >= 0 ? SettingsStore.value("notifications.lockDisplay", "stack") : ""
        return m === "count" || m === "list" ? m : "stack"
    }
    // A tap on the pile / the count shows the list until the next lock.
    property bool listForced: false
    // History revealed by an upward drag on the middle of the screen or the list.
    property bool historyShown: false
    readonly property string effectiveMode: historyShown || listForced ? "list"
                                          : (displayMode === "stack" && NotificationStore.recentCount <= 1 ? "list" : displayMode)
    // "Swipe up to unlock" after a tap on empty wallpaper (4.5).
    property bool hintShown: false

    function showHistory(on: var): void {
        if (historyShown === on)
            return
        historyShown = on
        if (on)
            notifications.positionViewAtBeginning()
    }
    function showHint(): void {
        hintShown = true
        hintTimer.restart()
        hintBounce.snapTo(0)
        hintBounce.animateTo(12)
        hintDrop.restart()
    }
    Timer { id: hintTimer; interval: 2500; onTriggered: root.hintShown = false }
    Timer { id: hintDrop; interval: 120; onTriggered: hintBounce.animateTo(0) }
    SpringValue { id: hintBounce; response: 0.40; dampingFraction: 0.55 }
    SpringValue { id: hintFade; preset: Motion.snappy }
    onHintShownChanged: hintFade.animateTo(hintShown ? 1 : 0)

    // The newest recent notification (top of the pile).
    property var _newest: ({})
    function _refreshNewest(): void {
        var m = NotificationStore.recentModel
        _newest = m.count > 0 && m.get(0).items && m.get(0).items.length > 0 ? m.get(0).items[0] : ({})
    }
    Connections {
        target: NotificationStore
        function onSeenChanged() { Qt.callLater(root._refreshNewest) }
    }

    // The camera button fired (after the unlock, if one is needed).
    signal cameraRequested()

    visible: ShellState.locked || exiting

    // ---- face unlock (biometrics spec 7)
    // Face unlock is on (the padlock shows; closed while the passcode is required).
    readonly property bool faceOn: LockFace.available && LockFace.enabled && LockFace.enrolled && LockAuth.passcodeSet
    readonly property bool faceMatched: faceOn && LockFace.matched
    // Unlocking needs the pad: a passcode is set, no face match is waiting and the phone is not
    // within its "Require Passcode" grace period.
    readonly property bool needsPasscode: LockAuth.passcodeSet && !faceMatched && !inGracePeriod

    // ---- Require Passcode after (settings.json lock.requirePasscodeAfter, seconds; kit-settings
    // request 27). Locked for less than that, the swipe opens without the pad. Never after a
    // restart (an unlock in this session comes first), never while locked out or after the power
    // menu's lockdown, and the wall clock (it runs on in suspend) as well as a timer (it cannot be
    // set back) must both still be inside the period.
    readonly property int requirePasscodeAfter: {
        const v = SettingsStore.revision >= 0 ? Number(SettingsStore.value("lock.requirePasscodeAfter", 0)) : 0
        return isFinite(v) && v > 0 ? Math.min(v, 3600) : 0
    }
    property bool _unlockedThisSession: false
    property bool _graceRunning: false
    property real _graceUntil: 0
    readonly property bool inGracePeriod: _graceRunning && requirePasscodeAfter > 0 && !LockAuth.lockedOut
                                          && LockFace.requireReason !== "lockdown"
    Timer { id: graceTimer; onTriggered: root._graceRunning = false }
    function _startGrace(): void {
        graceTimer.stop()
        _graceRunning = _unlockedThisSession && requirePasscodeAfter > 0
        if (!_graceRunning)
            return
        _graceUntil = Date.now() + requirePasscodeAfter * 1000
        graceTimer.interval = requirePasscodeAfter * 1000
        graceTimer.start()
    }
    function _checkGrace(): void {
        if (_graceRunning && Date.now() >= _graceUntil) {
            graceTimer.stop()
            _graceRunning = false
        }
    }
    // How the current unlock was earned ("passcode" | "face" | "none").
    property string _unlockMethod: "none"
    // The running scan was started by the user (padlock tap, pad face key): a failure buzzes.
    property bool _userScan: false
    // The pad rescans once per opening (swipe up).
    property bool _padRescanned: false
    // "Face unlock unavailable" on the pad for 3 s after a scan hit a busy camera / darkness.
    property bool faceUnavailableShown: false
    Timer { id: faceUnavailableTimer; interval: 3000; onTriggered: root.faceUnavailableShown = false }
    // A match reveals "When Unlocked" notification previews (7.4): NotificationStore follows
    // ShellState.lockAuthenticated, which core clears on unlock and screen off.
    Binding {
        target: ShellState
        property: "lockAuthenticated"
        value: root.faceMatched && ShellState.locked && ShellState.screenOn
    }
    // "Blink to unlock" after 1 s of waiting for a blink.
    property bool blinkHintShown: false
    Timer { id: blinkHintTimer; interval: 1000; onTriggered: root.blinkHintShown = LockFace.state === "FaceAwaitingBlink" }

    function faceScan(reason: var): void {
        if (!LockFace.allowed || LockFace.scanning || faceMatched)
            return
        _userScan = reason === "tap" || reason === "pad"
        LockFace.scan(reason)
    }
    // Pad message line text for a face policy reason (5.3).
    function faceReasonText(reason: var): var {
        switch (reason) {
        case "boot": return qsTr("Your passcode is required after a restart")
        case "idle": return qsTr("Your passcode is required after 48 hours")
        case "passcodeAge": return qsTr("Your passcode is required to keep face unlock on")
        case "faceFailures": return qsTr("Face not recognized. Enter your passcode.")
        case "lockdown": return qsTr("Your passcode is required")
        case "settings": return qsTr("Your passcode is required to use face unlock")
        case "model": return qsTr("Set up face unlock again in Settings")
        default: return ""
        }
    }
    function failedText(n: var): var {
        return n === 1 ? qsTr("1 Failed Passcode Attempt") : qsTr("%1 Failed Passcode Attempts").arg(n)
    }
    // Pad message line, by precedence: delay > failures > face reason > face unavailable (4.7).
    readonly property string padMessage: {
        if (LockAuth.lockedOut)
            return _lockoutText(LockAuth.lockoutRemaining)
        if (LockAuth.failedAttempts > 0)
            return failedText(LockAuth.failedAttempts)
        if (faceOn && LockFace.passcodeRequired)
            return faceReasonText(LockFace.requireReason)
        if (faceUnavailableShown)
            return qsTr("Face unlock unavailable")
        return ""
    }
    // The format is assumed and two codes were wrong: "Passcode Options" replaces the count (4.1).
    readonly property bool padOptionsAvailable: !LockAuth.lockedOut && !LockAuth.formatKnown && LockAuth.failedAttempts >= 2

    Connections {
        target: LockFace
        function onMatchedChanged() {
            // Read LockFace directly: this handler can run before the faceMatched binding has
            // seen the same notification (services' FaceAuth signals a match only once).
            if (!(root.faceOn && LockFace.matched) || root.exiting || !ShellState.locked)
                return
            if (root._dragActive && root._padPath) {
                // Matched while the finger pushes the cover: nothing jumps under the finger, the
                // release decides (straight home on a commit, open padlock on a cancel).
                return
            }
            if (root.padOpen) {
                // Matched while the page is up or flying in: the digits go, the page fades and
                // home settles in (lock-swipe 2.6).
                keypad.clear()
                root._unlockMethod = "face"
                root._unlockFromPad()
            } else if (root._closing) {
                // The user backed out of the page: no automatic unlock, the padlock opens.
                return
            } else if (LockFace.openOnMatch) {
                // Open on Match (LS-3): unlock from rest at once.
                root._unlockMethod = "face"
                root.unlock(0)
            } else {
                // Open padlock, "Swipe up to open" and one bounce of the home indicator.
                root.hintShown = false
                hintBounce.snapTo(0)
                hintBounce.animateTo(12)
                hintDrop.restart()
            }
        }
        function onStateChanged() {
            if (LockFace.state === "FaceAwaitingBlink") {
                blinkHintTimer.restart()
            } else {
                blinkHintTimer.stop()
                root.blinkHintShown = false
            }
        }
        function onScanFinished(result) {
            const user = root._userScan
            root._userScan = false
            if (result === "failed") {
                lockGlyph.shake()
                // Only a scan the user asked for buzzes (the phone may lie on a table, 7.5).
                if (user)
                    Haptics.notification(Haptics.Error)
            } else if (result === "cameraBusy" || result === "tooDark") {
                root.faceUnavailableShown = true
                faceUnavailableTimer.restart()
            }
        }
    }

    // ------------------------------------------------------------ state ---
    SpringValue {
        id: layerLift
        preset: Motion.snappy
        onValueChanged: {
            if (root._padExit)
                return
            ShellState.lockProgress = Motion.clamp(value / Math.max(1, root.height), 0, 1)
            if (root.exiting && value >= root.height)
                root._finishUnlock()
        }
    }
    // The cover on the passcode path (one spring: cover position, blur and keypad move together).
    SpringValue {
        id: coverSpring
        preset: Motion.snappy
        onValueChanged: {
            // Back at rest after the page went away: the next opening rescans again.
            if (root._closing && !root.padOpen && !root._xfading && Math.abs(value) < 0.5) {
                root._closing = false
                root._padRescanned = false
            }
        }
    }
    // Reduce Motion: finger-less moves of the page crossfade in place (2.9). While `_xfading`,
    // `xfade` (0 lock screen .. 1 page) stands in for coverLift / height.
    property bool _xfading: false
    SpringValue {
        id: xfade
        preset: Motion.fade
        epsilon: 0.001
        onSettled: if (root._xfading) root._endCrossfade()
    }
    // The unlock that leaves from the page: page and wallpaper fade, home zooms in (2.6).
    property bool _padExit: false
    SpringValue {
        id: padUnlockSpring
        preset: Motion.snappy
        epsilon: 0.001
        onValueChanged: {
            if (!root._padExit)
                return
            ShellState.lockProgress = Motion.clamp(value, 0, 1)
            if (root.exiting && value >= 1)
                root._finishUnlock()
        }
    }
    // The page goes back to the lock screen when nobody touches it for a while.
    Timer {
        id: padIdle
        interval: root.padIdleTimeout
        onTriggered: {
            if (!root.padOpen || root.exiting)
                return
            if (LockAuth.busy || dismissDrag.active) {
                restart()
                return
            }
            root.closePad()
        }
    }
    // A press on the page or a key: the idle timer starts over.
    function _padTouched(): void {
        if (padOpen && !exiting)
            padIdle.restart()
    }
    // Returning to the lock screen (Cancel, swipe down, timeout) until the cover is back at rest.
    property bool _closing: false

    function _resetState(): void {
        exiting = false
        padOpen = false
        listForced = false
        historyShown = false
        hintShown = false
        _padExit = false
        _closing = false
        _dragActive = false
        _xfading = false
        padIdle.stop()
        xfade.snapTo(0)
        layerLift.snapTo(0)
        coverSpring.snapTo(0)
        padUnlockSpring.snapTo(0)
        ShellState.lockProgress = 0   // the lock screen covers the screen (snapTo(0) may not have changed it)
        keypad.resetMode()
        ShellState.pendingLaunchAppId = ""
        NotificationStore.dropPending()
        _unlockMethod = "none"
        _userScan = false
        _padRescanned = false
        faceUnavailableShown = false
        // Failures and lockout deliberately survive a re-lock; only a correct code clears them.
    }

    // Move the cover to `target` (0 rest, height gone) on `preset`, starting at `velocity` pt/s
    // (positive = upwards).
    function _flyCover(target: var, preset: var, velocity: var): void {
        _stopCrossfade()
        coverSpring.preset = preset
        coverSpring.animateTo(target, velocity === undefined ? 0 : velocity)
    }
    // Reduce Motion, no finger: crossfade between the lock screen (0) and the page (1) in place.
    function _crossfadeTo(shown: var): void {
        const from = padProgress
        if (Math.abs(from - shown) < 0.001 || Session.instantAnimations) {
            coverSpring.stop()
            coverSpring.snapTo(shown ? height : 0)
            _endCrossfade()
            return
        }
        // Crossfade first, then move the (now unused) cover position: nothing flashes in between.
        xfade.snapTo(from)
        _xfading = true
        coverSpring.stop()
        coverSpring.snapTo(shown ? height : 0)
        xfade.animateTo(shown)
    }
    function _stopCrossfade(): void {
        if (!_xfading)
            return
        const p = xfade.value
        xfade.stop()
        _xfading = false
        coverSpring.snapTo(p * height)
    }
    function _endCrossfade(): void {
        _xfading = false
        if (!padOpen && _closing) {
            _closing = false
            _padRescanned = false
        }
    }
    // Swiping up rescans once per opening (no automatic scan otherwise: 5.4), as the swipe starts.
    function _rescanOnce(): void {
        if (_padRescanned || !LockFace.allowed || LockFace.scanning)
            return
        _padRescanned = true
        faceScan("pad")
        _userScan = false
    }

    // Reveal the passcode page without a finger (camera button, notification tap, accessibility):
    // the cover slides up from rest (a crossfade with Reduce Motion).
    function openPad(): void {
        if (exiting)
            return
        padOpen = true
        _closing = false
        padIdle.restart()
        _rescanOnce()
        if (ShellState.reduceMotion)
            _crossfadeTo(1)
        else
            _flyCover(height, Motion.push, 0)
    }
    // A finger released a passcode drag past the threshold: the cover keeps going to the top on
    // a spring that starts at the finger's speed.
    function _commitPad(velocity: var): void {
        padOpen = true
        _closing = false
        padIdle.restart()
        _rescanOnce()
        _flyCover(height, Motion.snappy, velocity)
        // Matched during the drag or before: straight home, the keys never take input.
        if (faceOn && LockFace.matched) {
            keypad.clear()
            _unlockMethod = "face"
            _unlockFromPad()
        }
    }
    // Back to the lock screen: whatever waited for the unlock (an app to open, a notification tap
    // or action) is dropped. `velocity` (pt/s, upwards positive): a finger let go; none: Cancel or
    // the idle timeout (slides down, crossfades with Reduce Motion).
    function closePad(velocity: var): void {
        padOpen = false
        _closing = true
        _padRescanned = false
        padIdle.stop()
        keypad.resetMode()
        ShellState.pendingLaunchAppId = ""
        NotificationStore.dropPending()
        if (velocity !== undefined)
            _flyCover(0, Motion.snappy, velocity)
        else if (ShellState.reduceMotion)
            _crossfadeTo(0)
        else
            _flyCover(0, Motion.push, 0)
    }
    // Screen off: everything at once, no animation (it happens in the dark).
    function _closePadNow(): void {
        closePad(0)
        _stopCrossfade()
        coverSpring.stop()
        coverSpring.snapTo(0)
        _closing = false
    }

    // Unlock now (the "allowed in" path): wallpaper and cover leave on a spring, then `locked`
    // turns false.
    function unlock(velocity: var): void {
        if (exiting || !ShellState.locked)
            return
        exiting = true
        layerLift.animateTo(height + 80, velocity === undefined ? 0 : velocity)
    }
    // Unlock from the passcode page (right code, face match while the page is up or flying in):
    // the page and the wallpaper fade, home zooms in through lockProgress; a cover still on its
    // way up simply keeps going.
    function _unlockFromPad(): void {
        if (exiting || !ShellState.locked)
            return
        exiting = true
        _padExit = true
        padIdle.stop()
        padUnlockSpring.preset = ShellState.reduceMotion ? Motion.fade : Motion.snappy
        padUnlockSpring.animateTo(1, 0)
    }
    // The lock screen has left: unlocked. Then whatever asked for the unlock continues: the pending
    // app opens (launch zoom from where it was tapped), then the pending notification tap / action runs.
    function _finishUnlock(): void {
        exiting = false
        const app = ShellState.pendingLaunchAppId
        ShellState.pendingLaunchAppId = ""
        padOpen = false
        // The passcode path already reported itself (notePasscodeUnlock on the right code).
        if (_unlockMethod !== "passcode")
            LockFace.noteUnlock(_unlockMethod)
        _unlockMethod = "none"
        ShellState.locked = false
        _padExit = false
        ShellState.lockProgress = 0
        layerLift.snapTo(0)
        _xfading = false
        coverSpring.snapTo(0)
        padUnlockSpring.snapTo(0)
        padIdle.stop()
        _closing = false
        keypad.resetMode()
        // Everything the lock screen listed has been seen: it moves to the history section.
        NotificationStore.markAllSeen()
        if (app.length > 0 && AppModel.indexOf(app) >= 0) {
            ShellState.beginLaunch(app, ShellState.launchOrigin)
            AppModel.launch(app)
        }
        NotificationStore.runPending()
    }

    // Unlock entry point without a drag: with a passcode the keypad comes first.
    function requestUnlock(velocity: var): void {
        _checkGrace()
        if (needsPasscode) {
            openPad()
        } else {
            // A face match unlocks with no pad (the "no passcode" path, 7.1).
            _unlockMethod = faceMatched ? "face" : "none"
            unlock(velocity)
        }
    }

    function _cameraAppId(): var {
        // Exact id / name first, then a Camera-named app; never an arbitrary search hit.
        const hits = AppModel.search("camera", 12)
        let best = ""
        for (let i = 0; i < hits.length; ++i) {
            const id = String(hits[i].appId).toLowerCase()
            const name = String(hits[i].name).toLowerCase()
            if (id === "camera" || id.endsWith(".camera") || name === "camera")
                return hits[i].appId
            if (best === "" && (name.indexOf("camera") >= 0 || id.indexOf("camera") >= 0))
                best = hits[i].appId
        }
        return best
    }
    // The app behind the playing player (by its name), opened after the unlock.
    function _mediaAppId(): var {
        const name = String(Media.playerName || "").toLowerCase()
        if (name.length === 0)
            return ""
        const hits = AppModel.search(name, 12)
        for (let i = 0; i < hits.length; ++i) {
            if (String(hits[i].name).toLowerCase() === name || String(hits[i].appId).toLowerCase().endsWith("." + name))
                return hits[i].appId
        }
        return hits.length > 0 ? hits[0].appId : ""
    }
    function openMediaApp(): void {
        const id = _mediaAppId()
        if (id.length === 0)
            return
        ShellState.pendingLaunchAppId = id
        requestUnlock(0)
    }
    function openCamera(): void {
        cameraRequested()
        ShellState.pendingLaunchAppId = _cameraAppId()
        requestUnlock(0)
    }
    function toggleFlashlight(): void {
        if (!Flashlight.available)
            return
        Flashlight.on = !Flashlight.on
    }

    Connections {
        target: ShellState
        function onLockedChanged() {
            if (ShellState.locked) {
                root._resetState()
                root._startGrace()
            } else {
                root._unlockedThisSession = true
                graceTimer.stop()
                root._graceRunning = false
            }
        }
        function onScreenOnChanged() {
            // A blanked screen forgets a half-typed code; the next wake shows the resting lock screen.
            if (!ShellState.screenOn && !root.exiting && (root.padOpen || root.coverLift !== 0 || root._xfading))
                root._closePadNow()
            root._checkGrace()
        }
    }
    // A notification on the lock screen was tapped (or acted on): unlock, then continue.
    Connections {
        target: NotificationStore
        function onUnlockRequested(id) {
            if (ShellState.locked && !root.exiting)
                root.requestUnlock(0)
        }
    }
    Connections {
        target: LockAuth
        function onVerified(ok) {
            if (!root.padOpen || root.exiting)
                return
            if (ok) {
                // Quiet success haptic, the dots stay filled while the page fades (4.4).
                keypad.accept()
                // Teach the format (only its length is stored) when it was assumed or chosen (4.1).
                if (!LockAuth.formatKnown || LockAuth.sessionFormat !== "")
                    LockAuth.learnFormat(keypad.lastSubmitted)
                LockFace.notePasscodeUnlock()
                root._unlockMethod = "passcode"
                root._unlockFromPad()
            } else {
                keypad.reject()
            }
        }
        function onPasscodeSetChanged() {
            if (!LockAuth.passcodeSet && root.padOpen)
                root.closePad()
        }
    }

    // Swallow touches so nothing underneath reacts while locked (the parts above have their own).
    MouseArea {
        anchors.fill: parent
        enabled: !root.exiting
    }

    // ------------------------------------------------- 1. lock wallpaper ---
    // Opaque and full screen whenever locked: nothing of the home screen or the last app shows
    // before the unlock. Moves only on the "allowed in" path; fades during an unlock from the page.
    Item {
        id: wallpaperLayer
        objectName: "lockWallpaperLayer"
        width: parent.width
        height: parent.height
        y: -root.lift
        opacity: 1 - root.padUnlock
        visible: opacity > 0.001

        Wallpaper {
            id: lockWallpaper
            anchors.fill: parent
            variant: "lock"
        }
        // Legibility scrims for the white clock and cards on any wallpaper, and an extra veil in
        // dark mode; the keypad's dim replaces them as the page comes in.
        Item {
            anchors.fill: parent
            opacity: 1 - Motion.map(root.padProgress, 0, 0.5, 0, 1)
            visible: opacity > 0.001
            Rectangle {
                anchors.top: parent.top
                width: parent.width
                height: 300
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(0, 0, 0, root.lightWallpaper ? 0 : ShellState.darkMode ? 0.42 : 0.26) }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 320
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, root.lightWallpaper ? 0 : ShellState.darkMode ? 0.5 : 0.3) }
                }
            }
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: ShellState.darkMode ? 0.12 : 0
            }
        }
    }

    // ------------------------------------------------- 2. passcode page ---
    // Static: the cover moves over it. Blur, dim and keypad follow `padProgress`.
    Item {
        id: padPage
        objectName: "lockPadPage"
        width: parent.width
        height: parent.height
        opacity: 1 - root.padUnlock
        // A little depth while the page leaves for home (none with Reduce Motion).
        scale: ShellState.reduceMotion ? 1 : 1 + 0.04 * root.padUnlock
        visible: opacity > 0.001 && (root.padProgress > 0.002 || root.padOpen)

        // Behind the keypad: the lock wallpaper blurred and darkened (38 % light / 50 % dark),
        // ramping in with the cover's travel (4.3). A local blur of the wallpaper item: the lock
        // screen is not part of Backdrops.underlay. The software renderer shows the flat tint.
        Material {
            objectName: "passcodeBackdrop"
            anchors.fill: parent
            source: lockWallpaper
            kind: "overlay"
            tint: Qt.rgba(0, 0, 0, ShellState.darkMode ? 0.50 : 0.38)
            strength: root._xfading ? root.padProgress : Motion.map(root.padProgress, 0, 0.5, 0, 1)
            visible: strength > 0.002
        }

        // Any press on the page restarts the idle timeout (passive: keys keep their touches).
        PointHandler {
            onActiveChanged: if (active) root._padTouched()
        }

        // With the page up, a downward drag on empty space (keys keep their touch-down, the top
        // system strip is left alone) pulls the cover back in from the top 1:1; on release it
        // either returns to the lock screen or springs back up.
        Item {
            y: Theme.statusBarHeight
            width: parent.width
            height: parent.height - y
            VelocityTracker {
                id: dismissVelocity
                eventTime: true
                reversalThreshold: 4
                minSamples: 3
            }
            DragHandler {
                id: dismissDrag
                objectName: "padDismissDrag"
                target: null
                xAxis.enabled: false
                enabled: root.padOpen && !root.exiting && !keypad.optionsOpen && (active || root.padLanded)
                dragThreshold: Theme.edge.dragThreshold
                property real _dy: 0
                onTranslationChanged: {
                    if (!active)
                        return
                    _dy = Math.max(0, translation.y)
                    dismissVelocity.addSample(0, translation.y)
                    coverSpring.snapTo(root.height - _dy)
                }
                onActiveChanged: {
                    if (active) {
                        root._stopCrossfade()
                        coverSpring.stop()
                        dismissVelocity.reset()
                        _dy = 0
                        root._padTouched()
                        return
                    }
                    const dy = _dy
                    const vDown = dismissVelocity.releaseVelocity().y
                    if (vDown >= -root.commitMinVelocity
                            || (dy >= root.commitMinTravel && Motion.project(dy, vDown, 0.998) >= root.height * root.commitFraction)) {
                        root.closePad(-vDown)
                    } else {
                        root._flyCover(root.height, Motion.snappy, -vDown)
                        root._padTouched()
                    }
                }
            }
        }

        PasscodePad {
            id: keypad
            objectName: "passcodePad"
            width: parent.width
            height: parent.height
            // Fades in over the middle of the travel and rises 48 pt into place (no drift with
            // Reduce Motion).
            y: ShellState.reduceMotion ? 0 : root.padDrift * (1 - Motion.map(root.padProgress, 0.25, 1, 0, 1))
            opacity: root._xfading ? root.padProgress : Motion.map(root.padProgress, 0.25, 0.85, 0, 1)
            visible: opacity > 0.01
            enabled: root.padOpen && !root.exiting
            digits: LockAuth.digits
            variableLength: LockAuth.variableLength
            keysEnabled: root.padLanded && !LockAuth.lockedOut && !root.exiting
            busy: LockAuth.busy
            dimmed: LockAuth.lockedOut
            title: LockAuth.lockedOut ? qsTr("Phone Unavailable") : qsTr("Enter Passcode")
            message: root.padMessage
            optionsAvailable: root.padOptionsAvailable
            backdropSource: lockWallpaper
            // Face key: when face unlock may be tried now; hidden during a passcode delay (4.7, 7.6).
            faceKeyVisible: LockFace.allowed && !LockAuth.lockedOut
            faceScanning: LockFace.scanning
            faceDimmed: LockFace.state === "FaceCameraBusy" || LockFace.state === "FaceTooDark"
            onEnteredChanged: root._padTouched()
            onCompleted: (code) => LockAuth.verify(code)
            onCancelled: root.closePad()
            onFaceRequested: root.faceScan("pad")
            onFormatChosen: (kind, length) => LockAuth.chooseFormat(kind, length)
        }
    }

    // ---------------------------------------------------------- 3. cover ---
    // Everything else: pushed up 1:1 by a passcode drag, fading over the upper part of its travel
    // (opaque for the first fifth, gone by four fifths).
    Item {
        id: layer
        objectName: "lockLayer"
        width: parent.width
        height: parent.height
        y: -root.lift - (root._xfading ? 0 : root.coverLift)
        opacity: (root._xfading ? 1 - root.padProgress : 1 - Motion.map(root.padProgress, 0.2, 0.8, 0, 1))
                 * (1 - root.padUnlock)
        visible: opacity > 0.002

        // Swallow touches so nothing underneath (the passcode page) reacts through the cover.
        MouseArea { anchors.fill: parent }

        // ---- date + clock (date line top 76, clock top 98, 108 pt)
        FontMetrics { id: clockMetrics; font: root.clockFont }
        Item {
            id: clockBlock
            width: parent.width
            height: root.clockBottom
            // Date line; the charging line takes its place for a few seconds (crossfade).
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.dateTop
                width: Math.max(dateText.implicitWidth, chargingLine.implicitWidth)
                height: 26
                ShellText {
                    id: dateText
                    objectName: "lockDate"
                    anchors.centerIn: parent
                    text: Clock.longDate
                    font: Theme.lockDate
                    color: root.inkSecondary
                    opacity: 1 - chargingFade.value
                }
                ChargingLine {
                    id: chargingLine
                    objectName: "lockCharging"
                    color: root.inkSecondary
                    anchors.centerIn: parent
                    level: Battery.level
                    opacity: chargingFade.value
                    visible: opacity > 0.01
                }
            }
            ShellText {
                objectName: "lockClock"
                Accessible.role: Accessible.StaticText
                Accessible.name: Clock.time + ", " + dateText.text
                anchors.horizontalCenter: parent.horizontalCenter
                // The digits' cap top sits at clockTop.
                y: root.clockTop - Math.max(0, clockMetrics.ascent + clockMetrics.tightBoundingRect("0").y)
                text: Clock.time
                font: root.clockFont
                color: root.ink
                // A tap on the clock while charging shows the charging line again.
                TapHandler {
                    objectName: "lockClockTap"
                    enabled: Battery.charging
                    onTapped: root.showCharging()
                }
            }
        }

        // ---- notifications, stacked from the bottom edge upwards
        // Recent notifications only; with the history revealed, everything (recent, then the
        // "Notification Center" header and the history groups) fills the free area.
        LockScreenNotifications {
            id: notifications
            objectName: "lockNotifications"
            x: 0
            width: parent.width
            backdropSource: lockWallpaper
            readonly property real avail: root.listBottom - root.freeTop - (mediaCard.visible ? mediaCard.height + Theme.spacing.m : 0)
            model: root.historyShown ? NotificationStore.lockModel : NotificationStore.recentModel
            // The height follows the content after the event that changed it (delayed): laying out a
            // new height makes the ListView re-estimate contentHeight, which a direct binding would
            // feed straight back into the height (a binding loop when a scrolled list is cleared).
            Binding {
                target: notifications
                property: "height"
                value: root.historyShown ? notifications.avail : Math.min(notifications.contentHeight, notifications.avail)
                delayed: true
            }
            y: root.listBottom - height
            visible: count > 0 && root.effectiveMode === "list"
            interactive: root.historyShown || contentHeight > avail
            // Scrolling down past the top of the history hides it again.
            onContentYChanged: if (root.historyShown && dragging && contentY < originY - 60) root.showHistory(false)
            // Content scrolled under the top edge fades out over 24 pt (GL only: the software
            // renderer has no shader effects, it clips).
            readonly property bool fadeTop: contentY > originY + 1 && GraphicsInfo.api !== GraphicsInfo.Software
            layer.enabled: fadeTop
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: fadeMask
            }
            // Acting on a notification needs the same authentication as unlocking.
            onLockedActionRequested: (id, key) => {
                if (root.needsPasscode)
                    NotificationStore.requestUnlock(id, key)
                else
                    NotificationStore.invokeAction(id, key)
            }
        }

        Item {
            id: fadeMask
            width: notifications.width
            height: notifications.height
            visible: false
            layer.enabled: notifications.fadeTop
            Rectangle {
                width: parent.width
                height: 24
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: "black" }
                }
            }
            Rectangle { y: 24; width: parent.width; height: parent.height - 24; color: "black" }
        }

        // "No Older Notifications" while the (empty) history is revealed.
        ShellText {
            objectName: "lockNoHistory"
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.freeTop + Theme.spacing.xl
            visible: root.historyShown && NotificationStore.historyCount === 0
            text: qsTr("No Older Notifications")
            font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
            color: root.inkSecondary
        }

        // ---- stack / count display modes of the recent notifications
        LockNotificationPile {
            id: pile
            objectName: "lockPile"
            backdropSource: lockWallpaper
            width: parent.width
            y: root.listBottom - height
            mode: root.effectiveMode === "count" ? "count" : "stack"
            count: NotificationStore.recentCount
            notification: root._newest
            visible: count > 0 && root.effectiveMode !== "list"
            onTapped: root.listForced = true
        }

        // ---- Do Not Disturb pill: 8 pt above the content, or at 691 when there is none
        Item {
            id: focusPill
            objectName: "lockFocusPill"
            anchors.horizontalCenter: parent.horizontalCenter
            y: (root.contentTop < root.listBottom ? root.contentTop - 8 : root.listBottom - 32) - height
            visible: ShellState.doNotDisturb
            width: pillRow.implicitWidth + 2 * Theme.spacing.m
            height: 30
            Material { anchors.fill: parent; kind: "ultraThin"; radius: height / 2; source: lockWallpaper }
            Row {
                id: pillRow
                anchors.centerIn: parent
                spacing: Theme.spacing.xs
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "weather-clear-night-symbolic"
                    size: 14
                    color: Theme.label
                }
                ShellText {
                    objectName: "lockFocusText"
                    anchors.verticalCenter: parent.verticalCenter
                    text: NotificationStore.silencedCount > 0
                          ? qsTr("Do Not Disturb · %1 silenced").arg(NotificationStore.silencedCount)
                          : qsTr("Do Not Disturb")
                    font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
                    color: Theme.label
                }
            }
        }

        // ---- now playing, sits on top of the notification stack (3.6)
        LockMediaPlatter {
            id: mediaCard
            x: NotificationActions.platterInset
            width: layer.width - 2 * NotificationActions.platterInset
            y: (root.notificationsTop < root.listBottom ? root.notificationsTop - Theme.spacing.m : root.listBottom) - height
            // Compact while the list is busy.
            compact: NotificationStore.recentCount >= 3 || root.historyShown
            backdropSource: lockWallpaper
            visible: Media.hasPlayer
            onOpenRequested: root.openMediaApp()
        }

        // ---- quick buttons
        LockQuickButton {
            id: flashlightButton
            objectName: "flashlightButton"
            glyph: "flashlight"
            active: Flashlight.on
            label: qsTr("Flashlight")
            visible: Flashlight.available // no torch LED, no button (like the camera button)
            stateText: Flashlight.on ? qsTr("on") : qsTr("off")
            x: 46
            y: layer.height - 50 - 52
            onActivated: root.toggleFlashlight()
        }
        LockQuickButton {
            id: cameraButton
            objectName: "cameraButton"
            glyph: "camera-photo-symbolic"
            label: qsTr("Camera")
            visible: DeviceCapabilities.hasCamera // a phone without a camera sensor gets no button
            x: layer.width - 46 - width
            y: layer.height - 50 - 52
            onActivated: root.openCamera()
        }

        // ---- padlock (face unlock on): closed, scanning, open on a match (7.2)
        LockGlyph {
            id: lockGlyph
            objectName: "lockGlyph"
            color: root.ink
            anchors.horizontalCenter: parent.horizontalCenter
            y: 50
            visible: root.faceOn
            open: root.faceMatched
            scanning: LockFace.scanning
            Accessible.role: Accessible.Button
            Accessible.name: open ? qsTr("Unlocked") : qsTr("Locked")
            Accessible.onPressAction: root.faceScan("tap")
            onTapped: {
                if (root._atRest && !root.faceMatched)
                    root.faceScan("tap")
            }
        }

        // ---- "Swipe up to open" (matched) / "Blink to unlock" (waiting for a blink), 7.3
        ShellText {
            objectName: "lockOpenHint"
            anchors.horizontalCenter: parent.horizontalCenter
            y: homeIndicator.y - 16 - height
            text: root.faceMatched ? qsTr("Swipe up to open") : qsTr("Blink to unlock")
            Accessible.role: Accessible.StaticText
            Accessible.name: root.faceMatched ? qsTr("Unlocked. Swipe up to open.") : text
            font: Theme.subheadline
            color: root.inkSecondary
            opacity: openHintFade.value
            visible: opacity > 0.01
            readonly property bool wanted: root.faceMatched || (root.faceOn && root.blinkHintShown)
            onWantedChanged: openHintFade.animateTo(wanted ? 1 : 0)
            SpringValue { id: openHintFade; preset: Motion.fade }
        }

        // ---- "Swipe up to unlock" hint (tap on empty wallpaper)
        ShellText {
            objectName: "lockHint"
            anchors.horizontalCenter: parent.horizontalCenter
            y: homeIndicator.y - 16 - height
            text: qsTr("Swipe up to unlock")
            font: Theme.subheadline
            color: root.inkSecondary
            opacity: hintFade.value * (root.faceMatched ? 0 : 1)
            visible: opacity > 0.01
        }

        // ---- home indicator
        Rectangle {
            id: homeIndicator
            objectName: "lockHomeIndicator"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8 + hintBounce.value
            width: 134
            height: 5
            radius: 2.5
            color: root.ink
            opacity: 0.85
        }
    }

    // ------------------------------------------------------- charging ---
    // "Charging, 82%" replaces the date for `chargingDwell` ms when the charger is connected,
    // when the screen wakes while charging and on a tap on the clock.
    property bool chargingShown: false
    SpringValue { id: chargingFade; preset: Motion.snappy }
    onChargingShownChanged: chargingFade.animateTo(chargingShown ? 1 : 0)
    Timer {
        id: chargingTimer
        interval: root.chargingDwell
        onTriggered: root.chargingShown = false
    }
    function showCharging(): void {
        if (!Battery.charging)
            return
        chargingShown = true
        chargingTimer.restart()
    }
    Connections {
        target: Battery
        function onChargingChanged() {
            if (Battery.charging) {
                root.showCharging()
            } else {
                chargingTimer.stop()
                root.chargingShown = false
            }
        }
    }
    Connections {
        target: ShellState
        function onScreenOnChanged() { if (ShellState.screenOn && ShellState.locked) root.showCharging() }
    }
    Component.onCompleted: {
        _refreshNewest()
        if (ShellState.locked) {
            ShellState.lockProgress = 0
            showCharging()
        }
    }

    // "Try again in 1 minute" / "... N minutes" / "... 1 hour": rounded up, minutes below an hour (4.7).
    function _lockoutText(seconds: var): var {
        const minutes = Math.max(1, Math.ceil(seconds / 60))
        if (minutes >= 60)
            return qsTr("Try again in 1 hour")
        return minutes === 1 ? qsTr("Try again in 1 minute") : qsTr("Try again in %1 minutes").arg(minutes)
    }

    // ---------------------------------------------------------- gesture ---
    // The bottom zone (quick controls, home indicator, the wallpaper below the content list: an
    // EdgeSwipeArea, so it takes part in the shell's gesture arbitration) is a sheet
    // (gestures-home-bar.md 7.5): a drag that starts there in any direction, at any angle, is the
    // unlock swipe; the cover follows its upward component 1:1 from the first frame (it only moves
    // vertically) and only the release decides (UnlockRule: the commit rule or a graze). A drag
    // that starts on the list belongs to the list (row swipes, scrolling); the empty middle
    // reveals the history.
    //
    // Which path a drag takes is decided when it starts and holds for the whole drag
    // (lock-swipe 2.8): the passcode path pushes the cover (`coverLift`), the "allowed in" path
    // lifts wallpaper and cover together (`lift`). Travel counts from touch-down, so the point
    // touched stays under the finger.
    property real _base: 0
    property bool _dragActive: false
    property bool _padPath: false
    // The unlock needs the passcode page (sampled at drag start with the path).
    property bool _needsPad: false
    function _dragStarted(distance: var, lateral: var, history: var): var {
        _checkGrace()
        _dragActive = true
        _needsPad = padOpen || needsPasscode
        // A cover that is up or on its way (a commit flight, a return) is caught where it is.
        _padPath = _needsPad || Math.abs(coverLift) > 0.5 || _xfading
        layerLift.stop()
        if (_padPath) {
            _stopCrossfade()
            coverSpring.stop()
            _base = coverSpring.value
            if (!padOpen && Math.abs(_base) < 0.5)
                _padRescanned = false
            // The face attempt starts with the swipe (any direction), so the page may already know
            // the answer.
            if (!history)
                _rescanOnce()
        } else {
            _base = layerLift.value
        }
    }
    function _dragMoved(distance: var): void {
        const raw = _base + distance
        // Pulling up is 1:1; pulling below the resting place rubber-bands.
        const v = raw >= 0 ? raw : -Motion.rubberBand(-raw, root.height * 0.2, 0.55)
        if (_padPath)
            coverSpring.snapTo(Math.min(v, root.height))
        else
            layerLift.snapTo(v)
    }
    // Release (both paths, 2.4, gestures-home-bar.md 7.5): momentum, not position, and not the
    // direction the stroke started in. A finger clearly moving down cancels, a twitch never
    // commits, otherwise the projected travel must reach a fifth of the screen; a light fast graze
    // from the bezel commits too (the home gesture's rule), but only when it was pressed in the
    // bottom strip. A stroke that ends sideways and low settles back.
    UnlockRule {
        id: unlockRule
        height: root.height
        commitMinVelocity: root.commitMinVelocity
        commitMinTravel: root.commitMinTravel
        commitFraction: root.commitFraction
        grazeMinDistance: Theme.edge.grazeMinDistance
        grazeMinVelocity: Theme.edge.grazeMinVelocity
        sideCone: Theme.edge.sideCone
        // A graze counts only from the bottom strip (the home gesture's): higher up in the zone a
        // light brush (pocket, handling) must make the full commit.
        grazeStrip: Theme.edge.bottom
    }
    function _dragReleased(distance: var, lateral: var, velocity: var, startY: var): void {
        const commit = unlockRule.releases(_base + distance, distance, lateral, velocity, startY)
        const padPath = _padPath
        _dragActive = false
        if (!padPath) {
            if (commit) {
                _unlockMethod = faceMatched ? "face" : "none"
                unlock(velocity)
            } else {
                layerLift.animateTo(0, velocity)
            }
            return
        }
        if (commit && !_needsPad) {
            // A returning cover caught while no passcode is needed any more: unlock.
            _unlockMethod = faceMatched ? "face" : "none"
            unlock(velocity)
            return
        }
        if (commit) {
            _commitPad(velocity)
            return
        }
        if (padOpen)
            closePad(velocity)        // a flight caught and let go low: back to the lock screen
        else
            _flyCover(0, Motion.snappy, velocity)
        // Matched while the finger was down: the resting screen shows the open padlock.
        if (faceOn && LockFace.matched && !exiting) {
            if (LockFace.openOnMatch) {
                _unlockMethod = "face"
                unlock(0)
            } else {
                hintBounce.snapTo(0)
                hintBounce.animateTo(12)
                hintDrop.restart()
            }
        }
    }
    function _dragCanceled(): void {
        _dragActive = false
        layerLift.animateTo(0)
        if (padOpen)
            _flyCover(height, Motion.snappy)   // the page was on its way: let it land
        else
            _flyCover(0, Motion.snappy)
    }
    // The bottom zone also catches the cover while it flies (until the page has landed).
    readonly property bool _gestureEnabled: root.visible && ShellState.locked && !root.exiting && !root._xfading
                                            && (!root.padOpen || !root.padLanded)
    // The resting lock screen (padlock tap, history drag, hint tap).
    readonly property bool _atRest: root.visible && ShellState.locked && !root.exiting && !root.padOpen
                                    && !root._xfading && Math.abs(root.coverLift) < 0.5

    // Bottom zone: the unlock strip plus the empty wallpaper between it and the list.
    EdgeSwipeArea {
        id: swipe
        objectName: "unlockGesture"
        name: "unlock"
        // Unlock without the swipe (screen readers, switch access).
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Unlock")
        Accessible.onPressAction: root.requestUnlock(0)
        edge: EdgeSwipeArea.BottomEdge
        thickness: Math.max(root.unlockZone, root.height - root.listBottom)
        // Any direction (the zone is deeper than the 30 pt strip, which would turn the axis lock on).
        axisLock: false
        travel: root.travel
        enabled: root._gestureEnabled
        onStarted: root._dragStarted(distance, lateral)
        onMoved: root._dragMoved(distance)
        onReleased: (velocity) => root._dragReleased(distance, lateral, velocity, startPosition.y)
        onCanceled: root._dragCanceled()
    }
    // Empty wallpaper between the clock and the top of the content list: an upward drag reveals the
    // notification history (11.3), it never unlocks; a downward drag rubber-bands the cover (or hides
    // the history again); a tap shows the "Swipe up to unlock" hint.
    Item {
        id: middleZone
        objectName: "lockMiddleZone"
        // Starts under the padlock (and its 44 pt hit area) while face unlock is on.
        y: root.faceOn ? lockGlyph.y + lockGlyph.height + 11 : Theme.safeArea.top
        width: root.width
        height: Math.max(0, root.contentTop - y)
        TapHandler {
            enabled: root._atRest
            onTapped: root.showHint()
        }
        EdgeSwipeArea {
            id: middleSwipe
            objectName: "historyGesture"
            name: "lock-history"
            edge: EdgeSwipeArea.BottomEdge
            thickness: middleZone.height
            travel: root.travel
            enabled: root._atRest && middleZone.height > 0
            property bool _down: false
            onStarted: {
                root._dragStarted(distance, lateral, true)
                _down = distance < 0
            }
            onMoved: {
                if (distance < 0 && !root.historyShown)
                    root._dragMoved(distance)
            }
            onReleased: (velocity) => {
                const sideways = Math.abs(lateral) > middleSwipe.axisCone * Math.abs(distance)
                root._dragCanceled()
                if (sideways)
                    return
                if (distance > 40 || velocity > 300)
                    root.showHistory(true)
                else if (distance < -40 || velocity < -300)
                    root.showHistory(false)
            }
            onCanceled: root._dragCanceled()
        }
    }
}
