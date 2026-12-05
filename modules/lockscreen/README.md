# Tessera.LockScreen (lockscreen)

Date and big clock, notifications, swipe-up to unlock, passcode pad, quick buttons.

Status: **implemented** - finger-following unlock, passcode pad (PAM / mock), quick buttons, now playing.

## Owner scope

The agent owning this module may edit only:

- `modules/lockscreen/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/lockscreen.md` (requests for changes in core, the shell or other modules)

Shell slot: `lockscreen` (z 40).

## Public QML API (`import Tessera.LockScreen`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **LockScreen**
  - child objectNames: `lockDate`, `lockClock`, `unlockGesture`, `lockLayer`, `lockNotifications`, `lockMedia`,
    `flashlightButton`, `cameraButton`, `passcodePad` (`key0`..`key9`, `passcodeCancel`, `passcodeDots`), `lockHomeIndicator`
  - `lockCharging` (`lockChargingText`), `historyGesture` (in `lockMiddleZone`), `lockPile` (`pileCard`, `pileMore`,
    `pileCount`), `lockFocusPill` (`lockFocusText`), `lockHint`, `lockNoHistory`, `passcodeBackdrop`
  - `lockWallpaperLayer`, `lockPadPage` (the static parts under the `lockLayer` cover)
  - `padOpen`, `padShown`, `padLanded`, `padProgress`, `padUnlock`, `coverLift`, `padIdleTimeout`, `lift`, `exiting`, `contentTop`, `listBottom`, `freeTop`, `chargingDwell`, `chargingShown`,
    `displayMode`, `effectiveMode`, `listForced`, `historyShown`, `hintShown`; `unlock(velocity)`,
    `requestUnlock(velocity)`, `openPad()`, `closePad()`, `showCharging()`, `showHistory(on)`, `showHint()`
- **LockAuth (C++ singleton)**: `passcodeSet`, `backend` ("mock" | "pam" | "unavailable"), `verify(code)` -> `verified(ok)`,
  `failedAttempts`, `lockedOut`, `lockoutRemaining`, `lockoutSecondsFor(n)`, `reset()`, `mockCode` (123456);
  format (docs/specs/biometrics.md 4.1): `kind` ("digits" | "custom"), `digits` (4 | 6), `variableLength`, `formatKnown`
  (writable test hook), `sessionFormat` ("" | "digits4" | "digits6" | "custom"), `learnFormat(code)`,
  `chooseFormat(kind, length)`, `clearSessionFormat()`, `formatForLength(n)`; `lockoutScale` (test hook), `legacyRecord`,
  `delegated` (true while forwarding to services' `PasscodeAuth`, see below)
- **LockFace (C++ singleton)**: the lock screen's view of face unlock (spec 3.5). Forwards to services' `FaceAuth` when that
  singleton exists (`external` true, `source` = it), else to a built-in fake (`TESSERA_MOCK_FACE=1` enrols it). `backend`,
  `available`, `enrolled`, `enabled`, `passcodeRequired`, `requireReason` ("" | "boot" | "idle" | "faceFailures" | "lockdown"
  | "lockout" ...), `allowed`, `state` (the enum key as a string: "FaceIdle", "FaceScanning", "FaceAwaitingBlink",
  "FaceMatched", "FaceFailed", "FaceNoFace", "FaceTooDark", "FaceCameraBusy", "FaceError"), `scanning`, `matched`,
  `failedAttempts`, `requireBlink`, `openOnMatch`; `scan(reason)`, `cancel()`, `requirePasscode(reason)`,
  `notePasscodeUnlock()`, `noteUnlock(method)`, signal `scanFinished(result)`. Fake/test hooks: `mockEnrolled`,
  `mockAvailable`, `mockResult` ("match" | "nomatch" | "noface" | "dark" | "busy" | "hang"), `mockLatencyMs`, `mockState`,
  `mockRequireReason`, `resetForTesting()` (resets the fake or services' FaceAuth); `lastReason`, `scanCount` (scan starts, either source). Registers its source as Registry
  `"FaceAuth"` when nobody else did (power finds it there).
- **LockGlyph** (`lockGlyph`, original drawing): padlock at y 50, `open`, `scanning`, `arcShown`, `openAmount`,
  `shakeOffset`, `shake()`, signal `tapped()`; children `lockGlyphShackle`, `lockScanArc`. **FaceGlyph**: the face key icon.
- LockScreen face children: `lockOpenHint` ("Swipe up to open" / "Blink to unlock"); pad children `passcodeFaceKey`,
  `passcodeOk` (custom: right of 0), `passcodeMessage`, `passcodeTitle`, `passcodeKeypad`, `passcodeOptions`,
  `passcodeOptionsSheet` (`passcodeOption4`, `passcodeOption6`, `passcodeOptionCustom`, `passcodeOptionsCancel`),
  `passcodeUseKeyboard`, `passcodeField` / `passcodeFieldBox`
- **LockMediaPlatter** (`lockMedia`): `compact`, `scrubbing`, `shownPosition`, `backdropSource`; signals
  `openRequested()`, `outputRequested()`, `transportInvoked(action)`; children `lockMediaArt`, `lockMediaTitle`,
  `lockMediaArtist`, `lockMediaInfo`, `lockMediaOutput`, `lockMediaScrubber` (`lockMediaFill`), `lockMediaElapsed`,
  `lockMediaRemaining`, `lockMediaPrevious`, `lockMediaPlay` (the visible play button), `lockMediaNext`
- `PasscodePad`, `LockQuickButton`, `ChargingLine`, `LockNotificationPile`: building blocks

## How it works

- Layout (spec 3.1): date line at 76, 108 pt clock with its cap top at 98, content (now playing, notifications) anchored to
  the bottom at 723 and growing up to 24 pt under the clock block, quick buttons centred at (71, 774) / (322, 774). A Do Not
  Disturb pill ("Do Not Disturb · 3 silenced") sits 8 pt above the content.
- Recent notifications only (`NotificationStore.recentModel`); after every unlock everything listed becomes seen
  (`markAllSeen`). Display mode `notifications.lockDisplay`: `stack` (default: one pile, newest on top, "+N" past three),
  `count` ("3 Notifications" capsule) or `list` (app groups). A tap on the pile / capsule lists them until the next lock; a
  single notification is always a plain card. With the history revealed the list shows `lockModel` (recent, then the
  "Notification Center" header and the history groups) over the whole free area, fading out under its top edge (GL).

- Without a passcode (or after a face match) the wallpaper and the cover (clock, cards, buttons) follow an upward drag 1:1. The drag unlocks only from the bottom zone
  (`EdgeSwipeArea` `unlock`, at least 80 pt: quick buttons, home indicator and the empty wallpaper under the list). An upward
  drag on the empty wallpaper between the clock and the content (`lock-history`) reveals the notification history instead and
  never unlocks; a downward one hides it again (or rubber-bands the layer); a tap there shows "Swipe up to unlock" above the
  bouncing home indicator for 2.5 s. A drag that starts on a notification belongs to the list (row
  swipes, scrolling). The bottom zone is a sheet (docs/specs/gestures-home-bar.md 7.5): a drag that starts there in any
  direction is claimed (no axis lock; a press on the flashlight / camera button that does not move stays with the button),
  the layer / cover follows its upward component 1:1 from the first frame (never sideways) and only the release decides.
  Pulling down rubber-bands. On release (both paths, `UnlockRule`, C++) the drag commits when the finger is not moving down
  faster than `Theme.edge.backVelocity` (250 pt/s), the cover is at least `Theme.edge.flickMinTravel` (24 pt) up and
  the projected position reaches 0.2 x height (170 pt) (docs/specs/lock-swipe-to-passcode.md 2.4), or on a graze, the
  home gesture's rule: at least `Theme.edge.grazeMinDistance` (8 pt) up at `Theme.edge.grazeMinVelocity` (250 pt/s), no
  flatter than `Theme.edge.sideCone` (2.0), and only for a press in the bottom `Theme.edge.bottom` (30 pt) strip: higher
  up in the zone a light brush never unlocks. A commit unlocks (spring inherits the finger velocity), anything else springs
  back (also a stroke that ends sideways and low). The thresholds are shared with the home gesture through `Theme.edge`.
- Unlock and continue: tapping a notification (or an action that needs authentication) on the lock screen parks the app in
  `ShellState.pendingLaunchAppId` and the notification in `NotificationStore.requestUnlock(id, key)`; the lock screen hears
  `NotificationStore.unlockRequested`, asks for the passcode (if any), unlocks, launches the app with the launch zoom, then calls
  `NotificationStore.runPending()`. Cancelling the pad clears both (`dropPending()`).
- Charging: when the charger is connected, the screen wakes while charging, or the clock is tapped while charging, the date
  line crossfades to "Charging, 82%" (bolt glyph, own SVG; "Charged" when full) for `chargingDwell` ms (4000).
- Haptics: none while dragging, none on a successful unlock; wrong code `notification(Error)`; quick buttons `impact(Heavy)`.
  Passcode keys tick (`selection`) only with the future setting `sound.keyboardHaptics` on.
- `ShellState.lockProgress` = lift / height. `locked` turns false only after the layer has left, so the wallpaper's unlock zoom
  (1.1 -> 1.0, keyed on `locked && lockProgress`) is not cut short.
- Passcode set (docs/specs/lock-swipe-to-passcode.md): the lock screen is three parts, the static `lockWallpaperLayer`, the
  static `lockPadPage` and the moving cover `lockLayer`. The drag pushes the cover up 1:1 (`coverLift`); it stays opaque for
  the first fifth of the screen and fades out by four fifths, the wallpaper stays put and blurs and darkens in place
  (38 % / 50 % in dark mode through a `Material` sampling the wallpaper item, `passcodeBackdrop`), and the keypad fades in
  under it, rising 48 pt into place. On a commit the cover keeps going to the top on `Motion.snappy` from the finger's
  speed; the keys take input once it is 90 % up (`padLanded`). A touch at the bottom catches the cover while it flies.
  `lockProgress` stays 0 the whole time (home stays covered and apps throttled) until the code or a face match is accepted:
  then the page and wallpaper fade (`padUnlock`, which drives `lockProgress`) while home zooms in. Cancel and a 10 s idle
  timeout (`padIdleTimeout`) slide the cover back down (`Motion.push`); a downward drag on the pad pulls it in from the top
  1:1. Reduce Motion: finger moves stay 1:1, finger-less moves crossfade in place, no keypad drift. The pad fills the
  screen: title at 118, dots at 154, message at 178, 78 pt keys (24 / 16 pt gaps) from 328 (one key lower than the reference 250, for thumbs), bottom row centred at 790 with
  `passcodeEmergency` (hidden until an emergency dialer exists) and `passcodeCancel` (Cancel / Delete). Wrong code: error
  haptic, dots shake on a spring, entry clears. 5 failures lock the pad for 30 s, then 1 min, 5 min, 15 min, 60 min; the
  title reads "Phone Unavailable" and the keypad (`passcodeKeypad`) dims to 40 % meanwhile.
- Flashlight / camera: press-and-hold 0.4 s (circle grows under the finger, heavy haptic on completion). The camera button
  unlocks (asking for the passcode first when one is set) and then launches the camera app.
- Auto-lock and blanking belong to the power module; a blanked screen closes the pad.
- Now playing platter from `Media` (mock: always present), spec 3.6: 371 x 148 pt on a dark-tinted material over the
  lock wallpaper; 56 pt art, title / artist (15 pt), a "Play on" button (own speaker glyph, `assets/cast.svg`; the output
  picker is not there yet), a scrubber (6 pt track, 10 pt while dragged; the time follows the finger and `Media.seek`
  runs on release; a tap seeks too) with elapsed / remaining time (tabular figures), and previous / play-pause / next
  (44 pt targets). Compact (72 pt: art, titles, play) with 3+ recent notifications or the history shown. Tapping the
  art or titles opens the player's app (matched by `Media.playerName`) after the unlock.

## Passcode backend

**services' PasscodeAuth (when present).** `LockAuth` looks up `Tessera.Services/PasscodeAuth` when the engine creates it
(`QQmlEngine::singletonInstance`, no link dependency) and then forwards every property and call to it (`delegated` true); the
rest of this section describes the built-in fallback, which keeps working until services lands and in tests (the
`tst_lockauth` fake delegate covers the forwarding).

**Format and entry (spec 4).** 4 or 6 digits auto-submit on the last digit (no OK key); custom codes get an OK key in the cell
right of 0 (dimmed while empty) and a "Use Keyboard" link for letter passwords. The PAM format is stored in settings
`passcodeFormat` once learned from a correct code (only the length: 4/6 digits -> digits, else custom). Until then the pad
assumes 6 digits (`formatKnown` false) and after 2 failures the message line becomes "Passcode Options" (4 digits, 6 digits,
custom, for this session). Wrong code: error haptic, dots shake and all clear together at 380 ms; input is dropped while
verifying and the keypad dims to 40 % only if the check takes over 150 ms. Delays: none for 1-4 failures, then 1 min, 5 min,
15 min, 15 min, 1 h ("Phone Unavailable", "Try again in N minutes", keypad at 40 %).

**Face unlock (spec 7).** With face on, a padlock sits above the date; a wake scans once (power sends the intent on the key
press), a match opens the padlock, shows "Swipe up to open", reveals "When Unlocked" notification previews
(`ShellState.lockAuthenticated`, which NotificationStore follows) and lets the swipe unlock without the pad; "Open on Match" unlocks at once. Swiping up
opens the pad and rescans once (any claimed stroke, sideways starts included); a match while the pad is open unlocks from the pad. The face key (left of 0) retries. Failed
automatic scans are silent (padlock shake only); scans the user started also buzz. The pad shows why the passcode is needed
(`requireReason`).

**Device passcode record (wins when set).** When the shared record `passcode` in `settings.json` exists (written by the Settings app
or the setup assistant, core `Passcode`), `LockAuth.passcodeSet` is true, the pad takes the record's length (`LockAuth.digits`, no OK
key) and the code is checked by `Passcode.verifyAsync` (PBKDF2 off the GUI thread, its own back-off); setting, changing or removing
it in Settings applies at once. Only without a record do PAM / mock below decide.

Mock (`TESSERA_MOCK=1`): code `123456`; passcode off unless `TESSERA_MOCK_PASSCODE=1` (tests/shots set `LockAuth.passcodeSet`).
Real: PAM service `tessera` (`/etc/pam.d/tessera`, shipped as `packaging/pam.d/tessera` and installed by the build), the typed
code is the account password (format as above; letters through "Use Keyboard"), authenticated on a worker thread (the conversation answers password prompts, ignores
info/error text, fails on anything else; unit-tested in `tests/tst_lockauth.cpp`). The passcode is ON by default whenever the PAM service is usable; set `[lock] passcode=false` in
`~/.config/tessera/lockscreen.conf` to turn it off.

Failure counters and the lockout end (CLOCK_BOOTTIME + boot id, never wall-clock; a reboot restarts the current step) are persisted in the same file (`[state]`) and are cleared only by a correct code, never
by locking the screen.

Degraded mode: if libpam or the service file is missing, `LockAuth.backend` is `"unavailable"` and the passcode is NOT
enforced (a bad install cannot brick the phone). `LockAuth.unavailable` / `LockAuth.degraded` (passcode requested but not
enforceable) are exposed so a settings UI can warn, and a startup warning is logged.

Recovery: if the service exists but authentication always fails, switch to a text console / ssh and set `passcode=false` under
`[lock]` in `~/.config/tessera/lockscreen.conf` (and remove `[state]`), then restart the shell. Example service:

```
auth     required pam_unix.so
account  required pam_unix.so
```

## ShellState

Reads: locked, screenOn, darkMode, reduceMotion, powerMenuOpen; Services: Media, Flashlight, Battery (charging); AppModel (camera);
FaceAuth / PasscodeAuth when services provides them.

Writes: locked (false on successful unlock); lockProgress; lockAuthenticated (true while locked, lit and face-matched); pendingLaunchAppId (camera button sets it; cleared after the app was launched on unlock, or when the unlock is cancelled). Launches go through `ShellState.beginLaunch(appId, launchOrigin)`.

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Visible only when locked; swipe up unlocks, short slow swipe stays locked (tests exist)
- Optional passcode (PAM service `tessera`; mock accepts 123456) before unlocking
- lockProgress drives the lock layer up and the home wallpaper zoom
- Screens: `lock.png`, `lock-passcode.png`, `lock-charging.png` (+ `-light`/`-dark` variants, `lock-dragging.png`),
  `lock-stack.png`, `lock-history.png`, `lock-dnd.png`, `lock-media.png`, `lock-media-dark.png`; face/passcode:
  `lock-face-scanning.png`, `lock-face-matched.png` (+ `-dark`), `lock-face-failed.png`, `lock-pad-face.png`,
  `lock-pad-required.png`, `lock-pad-custom.png`, `lock-pad-lockout.png`, `lock-pad-options.png`,
  `lock-pad-4digit.png` (a 4-digit code set through PasscodeAuth, two digits typed); swipe to the passcode:
  `lock-passcode-dragging.png` (cover a fifth of the way up), `lock-pad-dragging.png` (+ `-dark`, cover 345 pt up, keypad
  fading in)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L lockscreen` passes with no QML warnings
- Existing tests in `modules/lockscreen/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/lockscreen/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Big thin clock with date above
- [x] Lock follows finger, spring finish
- [x] Passcode pad with dots and shake on error
- [x] Flashlight/camera buttons (long press)
- [x] Wake on power button (Power module flips screenOn)
- [x] Now playing on lock

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L lockscreen --output-on-failure
build/bin/tessera-shot --state '{"locked":true}' --out modules/lockscreen/screens/lock.png
build/bin/tessera-shot --state '{"locked":true}' --script '[{"drag":{"from":[196,845],"to":[196,300],"ms":250}},{"wait":500}]' --out modules/lockscreen/screens/lock-passcode.png   # with a mock passcode set
build/bin/tessera-shot --backend xvfb --state '{"locked":true}' --set '{"Tessera.LockScreen/LockAuth":{"passcodeSet":true}}' --script '[{"drag":{"from":[196,845],"to":[196,500],"ms":350,"release":false}},{"wait":80}]' --out modules/lockscreen/screens/lock-pad-dragging.png   # --dark: lock-pad-dragging-dark.png; to 680: lock-passcode-dragging.png
build/bin/tessera-shot --state '{"locked":true}' --set '{"Battery":{"charging":true}}' --out modules/lockscreen/screens/lock-charging.png
# face unlock (fake FaceAuth): scan arc, then open padlock after a match
FACE='"Tessera.LockScreen/LockAuth":{"passcodeSet":true},"Tessera.LockScreen/LockFace":{"mockEnrolled":true,"enabled":true'
WAKE='{"state":{"screenOn":false}},{"wait":100},{"state":{"screenOn":true}}'
build/bin/tessera-shot --state '{"locked":true}' --set "{$FACE,\"mockLatencyMs\":5000}}" --script "[$WAKE,{\"wait\":900}]" --out modules/lockscreen/screens/lock-face-scanning.png
build/bin/tessera-shot --state '{"locked":true}' --set "{$FACE,\"mockLatencyMs\":200}}" --script "[$WAKE,{\"wait\":1200}]" --out modules/lockscreen/screens/lock-face-matched.png
build/bin/tessera-shot --state '{"locked":true}' --set "{$FACE,\"mockRequireReason\":\"boot\"}}" --script '[{"drag":{"from":[196,845],"to":[196,300],"ms":250}},{"wait":700}]' --out modules/lockscreen/screens/lock-pad-required.png
build/bin/tessera-shot --state '{"locked":true}' --set '{"Tessera.LockScreen/LockAuth":{"passcodeSet":true}}' --script '[{"js":"PasscodeAuth.changeCode(\"123456\",\"2580\",\"digits\")"},{"drag":{"from":[196,845],"to":[196,300],"ms":250}},{"wait":700},{"tap":[196,289]},{"tap":[196,383]},{"wait":300}]' --out modules/lockscreen/screens/lock-pad-4digit.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
