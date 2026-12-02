# Lock screen: swipe up to the passcode

Status: clean-room spec addendum to `lockscreen.md` sections 3.8, 4.1, 4.2 and
4.4 and to `biometrics.md` section 7.1. Written after the report from the FP4
that on the reference phone a swipe up on a locked screen carries the lock
screen all the way up and off to reveal the passcode keypad, while Tessera's
lock content only lifts a little, fades in place and drops back down.
Where this document and those sections differ, this document wins.
Implementers work from this document; they do not need the reference
material.

Conventions as in `gestures-home-bar.md`: logical points (pt), FP4 screen
`W x H = 393 x 851 pt`, scale 2.75. `d` = upward finger travel from
touch-down, `v` = upward release velocity in pt/s (negative = moving down),
`project(d, v)` = `Motion.project(d, v, 0.998)` = `d + 0.499 x v`.
`map(x, a, b)` = `Motion.map(x, a, b, 0, 1)` (clamped). **(est.)** marks an
engineering value or an observation the reference material does not state;
tune those on hardware and keep each in one named place.

Reference material consulted (read-only, for reviewers): the 2018 session on
fluid interfaces (`wwdc2018-803-designing-fluid-interfaces`: 1:1 tracking,
momentum projection, redirection, "momentum earns overshoot"), the 2017
edge-to-edge design talk (`tech-talks-801-designing-for-iphone-x`), HIG
`gestures` and `motion`. The corpus has **no** published description of this
particular transition or its thresholds. Section 1 describes the reference
behaviour as observed on the device, in our words; everything numeric in it
is (est.).

---

## 1. What the reference does (behaviour, in our words)

### 1.1 Two paths, chosen when the finger starts

A swipe up that starts at the bottom of the lock screen has two outcomes:

- **Already allowed in** (no passcode, or face unlock matched before the
  swipe, or still inside the "require passcode after" grace period): the
  swipe is the unlock itself. The lock screen leaves upward under the finger
  and the home screen settles into place. This path is right in Tessera
  today and is not changed here.
- **Not yet allowed in:** the same swipe carries the lock screen away and
  reveals the passcode page underneath. This document is about this path.

Which path runs is decided when the drag starts and holds for that drag
(1.6 covers a face match that arrives mid-drag).

### 1.2 What moves with the finger

- **The lock content moves up 1:1.** Clock, date, notifications, the media
  card, widgets, the quick-control buttons, the bottom hint text and the
  home indicator are one sheet ("the cover") pinned under the finger: the
  point touched at touch-down stays under the fingertip for the whole drag,
  in both directions. There is no rubber band on the way up; a rubber band
  only appears if the finger pulls the cover *below* its resting place.
- **The wallpaper stays where it is.** It does not slide with the cover. As
  the cover rises the wallpaper progressively blurs and darkens in place
  (est.: on older releases the sharp wallpaper slid away with the cover and a
  blurred copy waited underneath; the newer behaviour is the one to copy, and
  it also avoids a visible seam between a sharp and a blurred copy).
- **The cover fades as it climbs.** It stays fully opaque for the first part
  of the travel, so it clearly reads as "being pushed up", and fades out over
  the upper part of the screen (est.). Most of it has left through the top
  edge by the time it is invisible.
- Nothing of the home screen or of the app that was in front ever shows
  during this path: the area under the cover is the passcode page, never the
  desktop.

### 1.3 What appears underneath

- **Backdrop:** the same lock wallpaper, blurred and dimmed, ramping with the
  cover's progress (0 blur at rest, full blur and dim by about half the
  screen height of travel, est.).
- **Keypad page:** title ("Enter Passcode"), the entry dots, the message
  line, the 3 x 4 round keys, and the bottom row (Emergency, Cancel/Delete).
  They fade in with progress and drift up a short distance into place, much
  slower than the finger (a parallax, est. about 1/15 of the finger's
  speed), so the page seems to rise from slightly below rather than slide in.
  They do not scale noticeably (est.).
- The page is not interactive until it is essentially in place (est.); a
  key tapped while the cover is still near the top of its flight does count,
  so fast users lose nothing.

### 1.4 Release decision

- The decision uses momentum, not position (fluid-interfaces principle): a
  short, light flick from the bottom is enough to send the cover up; a slow
  drag commits once it has gone a fair way (est. about a fifth of the
  screen); a slow drag released low falls back.
- A finger that is clearly moving **down** at release cancels, wherever the
  cover is (the user changed their mind; redirection always wins).
- A tiny jiggle (a few points) never commits.
- The cover can be caught again while it is still moving (either way): a new
  touch from the bottom grabs it where it is.

### 1.5 The cover keeps going to the top

- On commit the cover does **not** stop or fall back. It continues upward on
  a spring that starts at the finger's release speed, leaves through the top
  edge, and the keypad page settles under it. No timer, no fixed-duration
  slide: a hard flick arrives faster than a gentle one.
- Because the cover's momentum is in the direction of travel, a little
  overshoot is allowed, but it happens off screen; the keypad page itself
  settles without visible bounce.
- If nothing touches the screen, the page is "landed" when the cover is
  fully gone and the pad is fully shown.
- The same travel without a finger (a notification tapped on the lock
  screen, the camera button, an accessibility "unlock" action) plays the
  same motion from rest with zero starting velocity and no overshoot.

### 1.6 Face unlock interplay

- **Matched before the swipe:** the "allowed in" path (1.1): open padlock,
  "swipe up to open", the swipe unlocks straight to home, no keypad.
- **Swipe starts a face attempt.** When the swipe takes the passcode path
  and face unlock is allowed, a new attempt starts as the swipe begins
  (est.: the face indicator on the keypad page is already busy when the page
  appears), not after the page has landed.
- **Match while the finger is still down:** nothing jumps under the finger;
  the cover keeps tracking. On release, a commit goes **straight home**
  instead of landing on the keypad (the cover keeps flying up, the keypad
  page dissolves as the home screen settles in, the keys never become
  usable). A cancel lands back on the resting lock screen, now with the open
  padlock and "swipe up to open".
- **Match during the commit flight:** same as above: the flight continues and
  the unlock runs at once; the keypad is never usable.
- **Match after the page has landed** (typing or idle): any typed digits are
  dropped, the keypad page dissolves and the home screen settles in. No
  haptic.
- **Match while the page is going back down** (Cancel, swipe down, timeout):
  the return finishes; the lock screen rests with the open padlock. The user
  backed out deliberately, so no automatic unlock (est.).
- A failed attempt that the swipe started is quiet on the resting screen;
  the keypad page shows the reason in its message line (biometrics 5.3).

### 1.7 Going back to the lock screen

- **Cancel** (bottom row, shown while no digit is typed): the cover comes
  back down from the top and settles at rest; the keypad page fades out
  underneath it in step (it is the same progress run backwards). No
  overshoot (a tap has no momentum).
- **Swipe down on the page** (Tessera behaviour; the reference's own
  support for this is uncertain, est.): a downward drag on empty space of the
  page (not on a key, not in the top system strip) pulls the cover back in
  from the top, 1:1. Release uses the mirror of 1.4: a downward flick or a
  long enough pull returns to the lock screen, otherwise the cover springs
  back up and the page stays.
- **Idle timeout:** with no touch for about 10 s (est.) the page returns to
  the lock screen with the Cancel motion and forgets typed digits. Each touch
  restarts the timer. The display's own sleep timing is separate (power
  module).
- **Screen off:** the page and typed digits are dropped at once, no
  animation (it happens while dark); the next wake shows the resting lock
  screen.
- Whatever was waiting for the unlock (an app to open, a notification
  action) is dropped by every one of these returns (lockscreen 4.6).

### 1.8 Reduce motion

- Finger-driven motion stays 1:1: the cover still follows the finger up and
  down (it is direct manipulation, not decoration).
- The commit continuation after release still runs, on a spring without
  overshoot.
- Motion that no finger drives becomes a crossfade in place: Cancel,
  timeout, and the finger-less reveal (1.5 last bullet) fade the cover out /
  in over a short fade instead of sliding it. The keypad page drops its
  parallax drift and only fades. The unlock from the page is a plain
  crossfade to home (no zoom).
- The blur/dim ramp stays (it is not motion).

### 1.9 Haptics

- None when the drag starts, at commit, on landing, on cancel or return
  (est.: the reference is silent here, the motion is the feedback).
- Keys: silent unless the keyboard-feedback setting is on (existing).
- Wrong passcode: error notification haptic (existing). Correct passcode:
  Tessera keeps its quiet success haptic (existing choice).
- Face match: none. Failed attempt that the swipe started: none (biometrics
  7.5 treats it like an automatic attempt).

---

## 2. Target for Tessera

### 2.1 Structure

Today the lock screen is one moving `layer` that holds the wallpaper, all
content, the passcode backdrop and the keypad. Split it into three stacked
parts, bottom to top, all inside `LockScreen` (no change outside
`modules/lockscreen`):

1. **Lock wallpaper** (`lockWallpaperLayer`, full screen, opaque). The lock
   `Wallpaper` item plus the legibility scrims and the dark-mode veil. It
   moves only on the "allowed in" path (`y = -lift`, as today); on the
   passcode path it never moves.
2. **Passcode page** (`lockPadPage`, full screen, static). The blurred/dimmed
   backdrop (`passcodeBackdrop`, a `Material` sampling the static wallpaper
   item, as today) and the `PasscodePad`. Never translated by the cover.
3. **Cover** (`lockLayer`, keep this objectName: tests use it). Everything
   else: date/clock, padlock, notifications, pile, history, DND pill, media
   card, quick buttons, hints, home indicator, the touch swallower.
   `y = -(lift + coverLift)`.

`LockScreen` must cover the whole screen with opaque pixels whenever
`ShellState.locked && !exiting && lockProgress == 0`: part 1 guarantees it.

### 2.2 State

| Name | Meaning |
|---|---|
| `lift` (existing, pt) | "allowed in" path and unlock flights that move the wallpaper; unchanged |
| `coverLift` (new, pt, 0..H) | passcode path: how far the cover is pushed up. 0 = resting, H = gone, pad page fully shown |
| `padShown` (existing name) | now `clamp(coverLift / H, 0, 1)` while the cover is in play, times `1 - padUnlock` during an unlock from the page |
| `padOpen` (existing) | true from commit until the page has gone back (Cancel / swipe down / timeout / screen off) or the unlock finished |
| `padLanded` (new) | `padOpen && coverLift >= 0.9 H` (est.); gates the keys |
| `padUnlock` (new, 0..1) | spring for the unlock that leaves from the page (2.6) |

One spring (`coverLift`, `SpringValue`) is the single source for the cover
position, the blur ramp and the keypad page, so release, catch and every
flight move them together and stay interruptible.

### 2.3 Visual mapping (passcode path), `p = clamp(coverLift / H, 0, 1)`

| Part | Value |
|---|---|
| Cover translate | `y = -coverLift` (1:1 with the finger while dragging) |
| Cover opacity | `1 - map(p, 0.20, 0.80)` (est.; opaque for the first 170 pt) |
| Cover pulled below rest | `coverLift = -rubberBand(-raw, 0.2 H)` (same as the "allowed in" path) |
| Backdrop blur/dim (`passcodeBackdrop.strength`) | `map(p, 0.0, 0.5)` (est.); tint black 38 % light / 50 % dark (existing) |
| Scrims and dark veil (wallpaper layer) | opacity `1 - map(p, 0.0, 0.5)` (est.) (the pad dim replaces them) |
| Pad page opacity (title, dots, message, keys, bottom row) | `map(p, 0.25, 0.85)` (est.) |
| Pad page drift | `y = 48 x (1 - map(p, 0.25, 1.0))` pt (est.) (48 pt over 0.75 H = 1/13 of finger speed) |
| Keys enabled | `padLanded && !LockAuth.lockedOut && !exiting` |
| Cover `visible` | `p < 0.999` or a drag is active (skip drawing once gone) |

### 2.4 Release (both paths use the same rule)

| Item | Target |
|---|---|
| Start | upward drag in the `unlock` `EdgeSwipeArea` (thickness `max(80, H - listBottom)` = 128 pt, 6 pt slop, axis cone 1.2): unchanged. Travel counts from touch-down |
| Commit | `v > -250` **and** `d >= 24` **and** `project(d, v) >= 0.2 H` (170 pt) (est.) |
| Examples | 60 pt at 250 pt/s (185) commits; 40 pt at 300 pt/s (190) commits; 30 pt at 200 pt/s (130) falls back; a slow drag that stops at 180 pt commits; any drag ending in a 300 pt/s downward flick falls back; a 20 pt twitch at any speed falls back |
| Cancel | otherwise: `coverLift` springs to 0 with the finger velocity, `Motion.snappy` |
| Catch | a new drag from the bottom while `coverLift` is moving and `padLanded` is false grabs it at its current value (`base = coverLift.value`, as `_dragStarted` already does for `lift`) |

Velocity comes from `EdgeSwipeArea` as today (event-time least squares,
4 pt reversal hysteresis, explicit release sample, 80 ms rest rule); no core
change is needed.

### 2.5 Flights

| Flight | From -> to | Spring | Start velocity |
|---|---|---|---|
| Commit (finger) | current -> H | `Motion.snappy` (0.35, 0.90) | release `v` (pt/s) |
| Reveal without finger (`requestUnlock`, camera, notification tap, accessibility) | 0 -> H | `Motion.push` (0.42, 1.00) | 0 |
| Cancel on release | current -> 0 | `Motion.snappy` | release `v` |
| Cancel button / idle timeout | H -> 0 | `Motion.push` | 0 |
| Swipe-down release, back to the page | current -> H | `Motion.snappy` | finger velocity |
| Swipe-down release, to the lock screen | current -> 0 | `Motion.snappy` | finger velocity |

All flights are interruptible by a new drag (2.4 Catch, 2.7 swipe down).
`padOpen` becomes true at commit (as today); keys work from `padLanded`.

### 2.6 Unlock from the passcode page

Correct code, or a face match while `padOpen` or during a commit flight:

- `exiting = true`; `padUnlock` springs 0 -> 1 on `Motion.snappy`; it writes
  `ShellState.lockProgress = padUnlock` (so the wallpaper module zooms the
  home screen 1.1 -> 1.0 as today).
- The pad page and the static wallpaper layer fade with `1 - padUnlock`; the
  pad page may also grow `1.0 -> 1.04` (est.) for a sense of depth.
- If the cover is still flying up it simply continues (its own spring).
- At `padUnlock >= 1`: `_finishUnlock()` as today (`locked = false`,
  `lockProgress = 0`, pending launch, `markAllSeen`, `runPending`), and every
  spring snaps to 0.
- Digits typed are discarded on a face unlock (existing rule).

### 2.7 Back to the lock screen

| Trigger | Behaviour |
|---|---|
| Cancel (no digit typed) | `closePad()`: `padOpen = false`, pending dropped, `coverLift` H -> 0 (`Motion.push`) |
| Swipe down on the page | `DragHandler` on empty page space below `Theme.statusBarHeight` (keys keep their touch-down): `coverLift = H - max(0, dy)` 1:1. Release: to the lock screen if `vDown >= 250` or (`dy >= 24` and `project(dy, vDown) >= 0.2 H`), else back to H (2.5). Pulling up past the page does nothing |
| Idle timeout | `padIdleTimeout` (new local token, 10000 ms, est.), restarted by any press on the page and by every key; on expiry `closePad()` |
| Screen off | `closePad()` without animation: `coverLift.snapTo(0)` (today it animates while dark) |
| Passcode removed in Settings | `closePad()` (existing) |
| Face match while returning | return completes; resting lock screen shows the open padlock (no auto-unlock) |

### 2.8 Face unlock (changes to `biometrics.md` 7.1)

| When | Target |
|---|---|
| Path choice | `needsPasscode` is sampled once in `_dragStarted` and stored (`_padPath`); `_dragMoved` / `_dragReleased` use the stored value, never the live binding |
| Rescan | on `_dragStarted` of a passcode-path drag (once per pad opening: `_padRescanned`, reset when `coverLift` is back at 0 and `padOpen` is false), instead of in `openPad` |
| Match during drag | keep tracking; set `_matchPending`. Release commit -> unlock from page (2.6) concurrently with the commit flight; release cancel -> rest with open padlock |
| Match in flight / landed | unlock from page (2.6) |
| Match while closing | ignored for unlocking (state stays matched; padlock opens) |

### 2.9 Reduce motion (`ShellState.reduceMotion`)

| Part | Target |
|---|---|
| Finger drag (up and down) | unchanged, 1:1 |
| Commit / swipe-down continuation | same targets, spring damping clamped to 1 (SpringValue does it) |
| Cancel button, timeout, finger-less reveal | `coverLift` snaps to its target; the cover's opacity runs a `Motion.fade` crossfade instead (new `coverFade` value multiplied into the cover opacity), the pad page fades the other way |
| Pad page drift and the 1.04 growth | dropped (opacity only) |
| Unlock from page | crossfade (`padUnlock` on `Motion.fade`, no growth); the home screen's own reduce-motion fade applies |

### 2.10 Haptics

As 1.9: no new haptic calls. Keep `PasscodePad` error / success /
key-tick behaviour unchanged.

### 2.11 ShellState contract

- `lockProgress` stays **0** for the whole passcode path (drag, flights,
  landed page, swipe down, timeout) and moves only during an actual unlock
  (2.6 or the "allowed in" path). That keeps `shell/main.cpp` frame
  throttling on, `shell/Main.qml` `homeCovered` true and the wallpaper's
  unlock zoom idle until the user is authenticated.
- No new ShellState writes; the README `Writes:` line is unchanged.

---

## 3. Current Tessera vs target

Source as of trunk `dbfa8b1`. Paths are relative to the repository root.

| # | Where | Today | Target |
|---|---|---|---|
| 1 | `modules/lockscreen/qml/LockScreen.qml:888-896` (`_dragMoved`, passcode branch) | layer follows the finger through `Motion.rubberBand(d, 0.15 H)`: 38 pt of lift at 100 pt of finger, 76 pt at 340 pt, never more than 128 pt | cover follows 1:1 (`coverLift = base + d`) (2.3) |
| 2 | `LockScreen.qml:896`, `:31` | pad progress `d / (0.9 x travel)`, `travel = 0.4 H`: pad fully in after 306 pt of finger | pad and blur derived from `coverLift / H` (2.3) |
| 3 | `LockScreen.qml:537-539` and the `opacity: 1 - root.padShown` lines `:597, :656, :668, :703, :718, :729, :771, :793, :808` | clock block moves only 36 pt (`y: -36 x padShown`); every other piece of content fades **in place** | all content is on the cover and leaves upward with it; cover opacity per 2.3 |
| 4 | `LockScreen.qml:277-280` (`openPad`) | on commit `layerLift.animateTo(0)`: the layer drops **back down** while the pad cross-fades in. This is the reported "does not go all the way up" | `coverLift` continues to H on `Motion.snappy` with the release velocity (2.5) |
| 5 | `LockScreen.qml:247-251` (`layerLift.onValueChanged`) with `:895` | the passcode drag writes `lockProgress` (up to about 0.09); `shell/main.cpp:390` then resumes app frames, `shell/Main.qml:284-285` marks home uncovered, `modules/wallpaper/qml/Wallpaper.qml:55` and `modules/homescreen/qml/HomeScreen.qml:275` start the home unlock zoom | `lockProgress` stays 0 on the passcode path (2.11) |
| 6 | `LockScreen.qml:439-450`, `:480-488`, `:735-742` | wallpaper, `passcodeBackdrop` and `PasscodePad` are children of the moving `layer` (`y: -root.lift`); nothing else fills the lock slot, so the up-to-76 pt strip uncovered at the bottom during a passcode drag shows whatever lies under the lock slot (home screen or the app that was in front) **before authentication** | three parts (2.1); the lock slot is always opaque while locked |
| 7 | `LockScreen.qml:903-913` (`_dragReleased`) | commit = `d > 6` and (`project(d, v) > 170` or `v > 1000`); a 300 pt drag that ends moving down at 200 pt/s still commits; a 10 pt twitch at 400 pt/s commits | `v > -250`, `d >= 24`, `project >= 170` (2.4) |
| 8 | `LockScreen.qml:281-286` | face rescan starts only in `openPad`, i.e. after release | rescan at drag start (2.8) |
| 9 | `LockScreen.qml:106-110`, `:891` | `needsPasscode` is a live binding read on every move: a match that lands mid-drag switches `_dragMoved` to the 1:1 branch (`:898-900`), so the layer jumps from the rubber-band position to `_base + distance` under the finger and the pad cross-fade freezes half way; release then runs the no-passcode unlock | path stored at drag start (2.8) |
| 10 | `LockScreen.qml:201-210`, `:300-305` | match while `padOpen` calls `unlock(0)`: the whole layer, keypad included, flies up on `layerLift` | unlock from page: `padUnlock` fade + home zoom (2.6) |
| 11 | `LockScreen.qml:289-297` (`closePad`), `:758` | Cancel cross-fades the pad out while the layer stays at rest | cover slides back down from the top (`Motion.push`) (2.7) |
| 12 | `LockScreen.qml:496-530` (`dismissDrag`) | swipe down fades the pad (`1 - d / (0.9 x travel)`) and pushes the layer **down** with a rubber band (`0.08 H`); closes when `project > 170` and `d > 48` | cover pulled in from the top 1:1; release rule per 2.7 |
| 13 | `LockScreen.qml:399-404` | only screen-off closes the page (and it animates while dark); no idle timeout | 10 s idle timeout (est.); screen off snaps (2.7) |
| 14 | `LockScreen.qml:743-746` | keys enabled as soon as `padOpen` (set at commit) even while the pad is at low opacity | keys gated on `padLanded` (2.2) |
| 15 | `LockScreen.qml:331-341` (`requestUnlock` -> `openPad(0)`) | finger-less reveal is the same cross-fade | cover slides up from rest on `Motion.push` (2.5) |
| 16 | `LockScreen.qml` (no `reduceMotion` reads; `Motion.qml:10-12`) | reduce motion only clamps spring damping; the cross-fade is unchanged | 2.9 |
| 17 | `LockScreen.qml:919` (`_gestureEnabled`) | the unlock zone is disabled while `padOpen`; enabled again at once on Cancel (fine) | also enabled during a commit flight until `padLanded` so the cover can be caught (2.4) |
| 18 | `modules/core/qml/EdgeSwipeArea.qml:32-37, :57-58, :91-94, :151`, `modules/core/src/velocitytracker.h:20-26` | event-time velocity, 4 pt reversal hysteresis, release sample, 80 ms rest rule, axis lock for deep areas | matches; no change |
| 19 | Haptics (`LockScreen.qml:231-243`, `PasscodePad.qml:64, :140, :154`) | none on drag/commit; error / success / optional key tick | matches; no change |
| 20 | Docs: `docs/specs/lockscreen.md:269, :292-299, :346-347`; `modules/lockscreen/README.md:85-86` | describe the rubber band + cross-fade | update to this document when implemented |

---

## 4. Verification

### 4.1 QML tests (`modules/lockscreen/tests/tst_lockscreen.qml`)

Drags use `mousePress` + several `mouseMove` + `mouseRelease` on the test
root. Tests that depend on real-time finger velocity (flicks, "slow drag
stops") must `skip()` when `Session.timeoutScale > 1` (see `trace()` in
`modules/appswitcher/tests/tst_appswitcher.qml`); everything else waits with
timeouts multiplied by `Session.timeoutScale`.

| Test | Input | Expect |
|---|---|---|
| `test_passcodeDragFollowsFinger1to1` | passcode set; drag 0 -> 300 pt up in steps, finger held | `lockLayer.y` within 2 pt of -300; `ShellState.lockProgress == 0`; `lockWallpaperLayer.y == 0`; pad opacity between 0 and 1 |
| `test_passcodeDragKeepsHomeCovered` | same, sample every step | `lockProgress` stays 0; the static wallpaper layer is visible and full screen |
| `test_shortFlickRevealsPad` (real time) | 60 pt in 60 ms, release | `padOpen`; `coverLift` reaches H; `padShown` > 0.99; keys enabled after `padLanded`; `ShellState.locked` |
| `test_slowShortDragFallsBack` (real time) | 120 pt, hold 150 ms, release | `coverLift` back to 0, `!padOpen` |
| `test_slowLongDragCommits` (real time) | 200 pt, hold 150 ms, release | pad landed |
| `test_downFlickCancels` (real time) | 300 pt up, then 60 pt down fast, release | back to rest |
| `test_cancelSlidesCoverDown` | open pad, tap `passcodeCancel` | `coverLift` decreases monotonically to 0 (no overshoot past 0), `!padOpen`, pending launch cleared |
| `test_padIdleTimeoutReturns` | `padIdleTimeout = 300`; open pad; wait | back to rest; typed digits cleared |
| `test_screenOffSnapsBack` | open pad, `screenOn = false` | `coverLift == 0` at once |
| `test_swipeDownPullsCoverFromTop` | open pad, drag down 200 pt from y 60 | `lockLayer.y` within 2 pt of `-(H - 200)`; release -> rest |
| `test_rescanAtDragStart` | face on, not matched; start a passcode drag (do not release) | `LockFace.scanCount` increased before release |
| `test_matchDuringDragCommitUnlocks` | `mockLatencyMs` so the match lands mid-drag; commit | unlocks without the keys ever enabled; `lockLayer.y` never jumps (> 20 pt between two moves) |
| `test_matchDuringDragCancelShowsOpenPadlock` | same, cancel | resting, `lockGlyph.open`, still locked |
| `test_correctCodeFadesPadAndZoomsHome` | open pad, type 123456 | `lockProgress` rises 0 -> 1 only after the code; `locked` false at the end |
| `test_reduceMotionCancelCrossfades` | reduce motion; open pad; Cancel | `lockLayer.y` jumps to 0 while its opacity animates 0 -> 1 |

Update, do not delete: `test_passcodeSwipeLiftsLayerAndFadesPad` (asserts the
old `< 0.15 H` rubber band and `lift == 0` after commit),
`test_dragDownClosesPad`, `test_smallDownDragKeepsPad`, the `openPad()`
helper (`:79`), and every `padShown > 0.99` wait (still valid: `padShown`
keeps its 0..1 meaning).

### 4.2 Screenshots (`modules/lockscreen/screens/`, `tessera-shot`, scale 2)

- `lock-pad-dragging.png`: passcode set, drag from (196, 845) to (196, 500)
  with `"release": false`: cover a third of the way up, wallpaper half
  blurred, keypad fading in.
- `lock-passcode.png` (existing): landed page.
- Also look at it under `--dark` and with GL (`shot.*_gl` path) to check
  the blur ramp.

### 4.3 On the device

Check with a finger on the FP4: a light flick from the home indicator
reaches the keypad every time; a slow push past about a fifth of the screen
commits; nothing of the home screen or of the last app is visible at any
point before the code is accepted.

## 5. Ownership

Everything in sections 2-4 is inside `modules/lockscreen` (QML, tests,
screens, README). No core, shell or other-module change is needed: the
gesture plumbing (`EdgeSwipeArea`, `VelocityTracker`, `Motion`,
`SpringValue`) already does what this needs. `padIdleTimeout` is a local
token; if core wants a shared lock-screen timeout token later, file it in
`docs/core-requests/lockscreen.md`. `lockscreen.md` 3.8 / 4.1 / 4.4 and
`biometrics.md` 7.1 should be brought in line with this document once the
implementation lands.
