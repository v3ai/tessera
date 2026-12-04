# Tessera.AppSwitcher (appswitcher)

Hosts client surfaces, the home indicator and the swipe-up-to-home / swipe-and-hold switcher / horizontal app flick gestures, and the app open/close zoom.

Status: **implemented** - home gesture, card switcher, quick switch, launch/close zooms, interruptible springs. See "How it works".

## Owner scope

The agent owning this module may edit only:

- `modules/appswitcher/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/appswitcher.md` (requests for changes in core, the shell or other modules)

Shell slot: `appwindows` (z 20, AppWindowLayer) and `appswitcher` (z 30, AppSwitcher).

## Public QML API (`import Tessera.AppSwitcher`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **AppWindowLayer**
  - shows AppWindowModel windows (AppSurfaceView, objectName `appWindowView`): every app window in a full-screen frame (Kit apps edge to edge; other clients in Theme.appArea with the status bar strip in their sampled top colour, sampled only while shown; `fullscreen` ones over the whole screen), dialogs (`parentWindowId >= 0`) centred over their app with a dim
  - sets `AppWindowModel.windowSize` / `fullscreenSize` (points; minus the keyboard while it serves an app) and `AppWindowModel.safeArea` (Theme.safeArea; bottom 0 while the keyboard is up)
  - `appAtRest`: an app window is on screen and not drawn as a card (shell/Main.qml takes the status bar style from it)
  - routes focus: the `focused` window gets `takeFocus()` only while unlocked and search is closed; otherwise focus leaves app surfaces (keep this when animating)
- **AppSwitcher**
  - child objectNames: `homeIndicator`, `homeGesture`, `noRecentApps`, `indicatorRevealZone`; per card
    `switcherCard`, `cardBody`, `cardLabel`, `cardDim`, `cardShadow` (tests rely on them)
  - cards: root windows only (`parentWindowId < 0`)
  - layout (readonly): `cardScale` (0.66), `cardW`/`cardH`, `cardRadius` (26), `focusX` (0.567 W), `cardCenterY`
    (0.49 H), `step`, `scrollPos`, `focusIndex` (= scrollPos / step), `fq(q)` / `fqInv(f)` (layout curve)
  - `appFullscreen` (defaults to `ShellState.appFullscreen`, overridable), `indicatorHideMs` (3000)

## ShellState

Reads: foregroundAppId, appVisible, appFullscreen, launchOrigin, launchingAppId, locked, searchOpen, keyboardVisible, keyboardHeight, reduceMotion

Writes: switcherOpen, switcherProgress; launchingAppId (cleared only, once the launch resolved: window attached, launch failed, splash timed out or swiped away); activeGesture via EdgeSwipeArea name "home"; calls ShellState.goHome(), AppWindowModel.activate/close; never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Sheet model (`docs/specs/gestures-home-bar.md` section 7): any drag that starts in the bottom 30 pt strip, edge to
  edge, in any direction, is the gesture; the card follows the finger 1:1 in x and y from the first report (the
  grabbed point stays under the finger at every scale), nothing is decided before the finger lifts, and the release
  (position + 2D velocity, `SheetGesture`) picks home / switcher / quick switch / back
- Late start: the home gesture also takes a fast stroke (>= `Theme.edge.lateMinDistance`, 30 pt up at
  `Theme.edge.lateMinSpeed`, 500 pt/s, i.e. within `lateWindowMs`, 60 ms of touch-down: a bezel swipe, not a scroll
  flick; up to 70 degrees off vertical, `Theme.edge.lateSideRatio` 2.75) that begins up to
  `Theme.edge.bottom + Theme.edge.lateZone` (54 pt) above the bottom (thumbs sliding up from the bezel are
  first reported there); slower, flatter or tap presses go to the app and never lose their touch (no cancel). Off while the keyboard is visible.
- Swipe up from bottom edge in an app goes home and keeps the window alive (test exists)
- Swipe up and pause -> card switcher; flick cards up to close; tap card to activate
- Swipe along the bottom (a release flatter than 63 degrees off vertical, low, or a sideways fling higher up) switches to
  the previous/next app; without an app on that side the card goes back
- App launch zooms from ShellState.launchOrigin; going home zooms back to `Registry.object("homescreen").iconRect(appId)`, falling back to a centred shrink when that rect is empty (app launched from search, a notification or the switcher, or icon on another page)
- Home indicator: 100 % in normal apps (no idle dimming); in full-screen apps shown on entry, hidden after 3 s
  without touches in the bottom 60 pt, back on any touch there; fades with the card during a gesture; hidden in the
  switcher and on the home screen; dark/light by the content's luminance with hysteresis (0.62 / 0.48)
- Bottom-edge gestures work on the home screen too (unlocked, setup done, no CC/NC/search/power sheet): swipe up and
  pause opens the switcher (cards rise from below, newest in focus; "No recent apps" without apps), a quick flick up
  calls `ShellState.goHome()` (closes a folder / app library / edit mode, else page 1), a swipe right brings the newest
  app in from the left with the finger; left and down follow (the waiting app, the veil) and settle back
- Switcher layout per spec 6.1: newest card rightmost and on top, focus at 0.567 W, asymmetric spacing (+0.76 / -0.26 /
  -0.10 card widths), same y, older cards slightly smaller and dimmed, 26 pt corners, shadows, labels above the top-left
  (fading for piled cards). Opened from an app the previous app is in focus and the current one peeks in at the right.
- Pause detection by deceleration (hard stop arms at once, < 60 pt/s for 100 ms arms gently); an up-then-sideways fling
  (arc) switches to the neighbour app
- Screens: `switcher.png`, `switcher-dark.png`, `switcher-from-home.png`, `app-open.png`, `app-open-other-client.png`,
  `home-gesture-mid.png`, `home-gesture-mid-dark.png`, `home-paused.png`, `quick-switch-mid.png`,
  `sheet-diagonal.png` (mid-drag of a diagonal swipe from the left corner: the corner of the card stays under the
  finger, the previous app comes in beside it)
- Cards and the launch/close zoom scale the full-screen frame (`SwitcherCard.cardW/cardH` = screen size)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L appswitcher` passes with no QML warnings
- Existing tests in `modules/appswitcher/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/appswitcher/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors

- [x] Window follows finger (scale + translate + corner radius) during the home gesture; the grabbed point 1:1 in x and y
- [x] Pause detection by deceleration (hard stop / gentle stop, haptic) -> switcher cards with spring layout
- [x] Velocity decides on release: moving up -> home, moving down -> back into the app, a nearly still
  finger (or the 150 ms pause) -> switcher; after the pause the card keeps following the finger and can be
  dragged back down into the app
- [x] Quick switch walks a frozen stack (snapshot at the first swipe, dropped after 3 s or by a home/switcher gesture)
- [x] A touch on a moving switcher row only stops it (no accidental tap)
- [x] The splash shows the app's launch snapshot (`LaunchSnapshots`, core) when there is one: the card grows out of the icon as the plain card and turns into the picture of the app's first screen above 45 % size; 1.5 s after a cold start that came through the splash settled (`snapshotDelayMs`, retried while still zooming) the app's surface is grabbed for the next time, only while it is still the app on screen
- [x] Tapping an icon during the close zoom launches with a zoom; a splash (window colour + icon) zooms
  from the tap until the client maps its first buffer (5 s timeout shrinks back)
- [x] The app keeps keyboard focus and its size during drags and quick switches
- [x] Switcher row: older apps pile up to the left, newer on top; previous app in focus when opened from an app
- [x] Indicator always shown in apps, auto-hides only in full screen, light/dark follows the content
- [x] Home screen: swipe up and hold opens the switcher, swipe right brings the newest app, flick = home again
- [x] Arc switch (up then sideways fling)
- [x] Quick app switching along the bottom edge (the neighbour comes in beside the card while it is dragged)
- [x] Flick a card up to close, tap a card to zoom it open, tap the background / swipe up to go home
- [x] Launch zoom from the icon rect, close zoom into the icon (centred fade when no icon rect)
- [x] Every spring interruptible: grab the card/row mid-flight and it continues from where it is
- [x] `reduceMotion`: all transitions snap

## How it works

`AppSwitcher` (z 30) draws the app as a **card** (`SwitcherCard`: the window at its own size, only
scaled/translated, so clients never relayout) whenever anything but `idle` happens, and sets
`SwitcherState.overlay`; `AppWindowLayer` (z 20) then hides its live window and only shows the app at rest.

- State: `mode` = `idle | drag | quick | switcher | opening | closing | resuming`.
- One **hero** (centre x/y, scale, radius, alpha = five `SpringValue`s) is the card under the finger or
  zooming. While dragging the springs are `snapTo`-ed (1:1); on release they `animateTo` with the finger
  velocity. In the switcher the hero flies to its row slot, then hands over to the row layout.
- The row: cards positioned from one scroll spring (`slots`, `layoutX/Y/S`), per-card vertical spring for
  the close flick, neighbours compress with parallax beyond one card away; labels are not scaled.
- Quick switch: the neighbour is derived from the hero spring (no extra springs) and from a frozen
  `quickStack`; app activation is deferred to the settle. Grabbing while a committed switch settles hands
  the hero over to the incoming app.
- Offscreen layers (rounded corners) exist only for the hero and cards within 1.5 slots, at on-screen
  resolution. The corners are cut in the layer's own shader (`shaders/roundedclip.frag`, a signed
  distance to the rounded rectangle with the old mask's hard edge), so a changing radius or the
  window-to-icon morph needs no second mask layer and pass: opening the switcher 2.15 -> 1.9 offscreen
  passes per frame, quick switch 1.24 -> 1.14 (xvfb/llvmpipe at 2.75x), one mask texture less per
  rounded card; screenshots differ only in single pixels on the corner arcs.
- Launch/close from outside (`AppWindowModel.activeChanged`, `ShellState.goHome()`, `switcherOpen = true`)
  go through the same card, so every route into or out of an app animates.
- Home bar travel follows `docs/specs/gestures-home-bar.md` section 7 (the sheet model). The gesture
  state machine and maths are C++: `SheetGesture` (`src/sheetgesture.*`) takes the edge area's samples
  and gives the card pose (`cx`, `cy`, `scale`, `radius`, `veil`), runs the pause detector
  (`pauseArmed` / `pauseDisarmed`) and decides at release (`release()` -> Back / Home / Switcher /
  Switch with `actionDirection`, spring velocities in both axes). Every threshold is a token on it
  (`AppSwitcher.sheet.<name>`, points, pt/s, ms). Release, not armed: quick switch if a neighbour is on
  that side, the projected offset passes 0.4 card steps (after 16 pt or at 300 pt/s) and the stroke ends
  mostly sideways (`|vl| >= 2 |v|`, slow: `|l| >= 2 d`) while low (`d < 50`) or as a sideways fling;
  back if `v <= -250`; home if `v >= 100`, `project(d, v) >= 120` and `d >= 24` (or a graze); switcher
  if `|v| < 100` and `d >= 110`; else back. Lift guard: released within 80 ms of arming (130 ms of the
  last touch report) after >= 600 pt/s is a flick home. The pause detector and the release velocity
  run on the edge area's event clock (touch report times, release point included, 4 pt reversal
  hysteresis).
- `ShellState` writes: `switcherOpen` (settled), `switcherProgress` (0..1 while dragging, 0 on release).

## Tests

- `tests/tst_sheetgesture.cpp`: `SheetGesture` with synthetic strokes (event times, VelocityTracker,
  the probe every 16 ms): 10-80 degrees from 2 %, 50 % and 98 % of the width follow 1:1 and flick
  home, pauses, lift guard, curves (sideways then up, up then sideways), arcs, home-screen strokes.
- `tests/tst_appswitcher.qml`: behavior tests (drags with timing, flick vs pause vs cancel, switcher
  scroll/close/tap, quick switch, interrupt mid-flight, launch origin, reduceMotion, lock).
- `tests/gestures/*.json`: scripted end-to-end gestures with `expect` steps through the whole shell
  (`appswitcher.gesture_*` ctests, run with `tessera-shot --backend software --strict`). The ones
  decided by release velocity or a pause shorter than 100 ms carry the ctest label `timing`
  (flick-home, medium-flick, home-flick, arc-right, close-card, hard-stop, relaunch, tap-stop,
  quick-grab, and the home bar travel set: lift-rollback, lift-gap, short-flick, steady-swipe,
  slow-short-drag, late-start, side-flick, diagonal-quick, and the sheet set: diagonal-left-corner,
  diagonal-right-corner, curve-up, curve-side): they need real-time event delivery and
  are left out (`-LE timing`) under emulation.

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L appswitcher --output-on-failure
build/bin/tessera-shot --windows phone,browser,notes,mail --state '{"switcherOpen":true}' --after-ms 1200 --out modules/appswitcher/screens/switcher.png
build/bin/tessera-shot --dark --windows phone,browser,notes,mail --state '{"switcherOpen":true}' --after-ms 1200 --out modules/appswitcher/screens/switcher-dark.png
build/bin/tessera-shot --windows phone,browser,notes --script '[{"js":"ShellState.goHome()"},{"wait":900},{"state":{"switcherOpen":true}},{"wait":1000}]' --out modules/appswitcher/screens/switcher-from-home.png
build/bin/tessera-shot --windows notes --out modules/appswitcher/screens/app-open.png
build/bin/tessera-shot --windows maps --out modules/appswitcher/screens/app-open-other-client.png
build/bin/tessera-shot --windows notes --script '[{"drag":{"from":[196,848],"to":[196,782],"ms":200,"release":false}},{"wait":300}]' --out modules/appswitcher/screens/home-gesture-mid.png
build/bin/tessera-shot --windows notes --script '[{"drag":{"from":[196,848],"to":[196,600],"ms":300,"release":false}},{"wait":700}]' --out modules/appswitcher/screens/home-paused.png
build/bin/tessera-shot --windows browser,notes --show-touches --script '[{"wait":600},{"press":[20,847]},{"move":[150,620],"ms":250,"steps":12},{"shot":"modules/appswitcher/screens/sheet-diagonal.png"},{"move":[160,600],"ms":30,"steps":2}]' --out /tmp/x.png
build/bin/tessera-shot --windows browser,notes --script modules/appswitcher/tests/gestures/pause-switcher.json --out /tmp/x.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```

## First-frame warm-up

A passive touch handler on the home-bar strip (`homeBarTouchZone`) sets `AppSwitcher.touching` on
touch-down. While `warm` (touching on idle, or `drag`/`homedrag`) the newest four cards enable their
clip layer and stay visible at opacity 0.001, so the offscreen textures exist before the finger has
moved and the first gesture frames only move them. The hero keeps a full-size texture while it is
larger than 0.45 so the zoom does not re-allocate it at every scale bucket. No effect on the software
renderer.

## Bottom swipe tuning (grazes and angles)

- Graze: a quick upward flick that lifts after >= `sheet.grazeMinDistance` (8 pt) at >= `sheet.grazeMinVelocity`
  (250 pt/s), inside the side cone, goes home (or "home again" on the home screen), even short of
  `homeMinDistance`. Slower short drags and taps resume the app.
- Angle: the card follows at any angle; only a release flatter than `sheet.sideCone` (2.0 = 63 degrees off vertical)
  toward an existing neighbour can be a quick switch; 10-60 degree flicks from either corner go home with apps on both
  sides (the late zone accepts 70 degrees off vertical, `Theme.edge.lateSideRatio` 2.75).
