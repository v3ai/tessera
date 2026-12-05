# Home bar gestures: travel, thresholds and velocity

Status: clean-room spec addendum to `overlays.md` section 5 and `motion.md`
sections 2.4, 2.5 and 4.3. Written after the report from the FP4 that the
bottom-edge gestures (swipe up to go home, sideways along the bottom to switch
apps) need noticeably more finger travel than on other phones. Implementers
work from this document; they do not need the reference material.

**Section 7 (the sheet model) is the current behaviour.** It replaces the
early classification at 10 pt (2.1), the quick-switch and arc cones (2.2,
2.3) and the rubber band without a neighbour; the release numbers, the pause
detector and the velocity rules of section 2 still apply where section 7
refers to them.

Conventions as in `overlays.md` section 0: logical points (pt), FP4 screen
`W x H = 393 x 851 pt`, scale 2.75, `d` = upward finger travel from touch-down,
`l` = sideways travel (right positive), `v` / `vl` = upward / sideways release
velocity in pt/s, `project(x, v, rate)` = `Motion.project`. **(est.)** marks an
engineering value that the reference material does not state; tune those on
hardware and keep each in one named place.

Reference material consulted (read-only, for reviewers): the 2018 session on
fluid interfaces (`wwdc2018-803-designing-fluid-interfaces`), the 2017 design
talk on the edge-to-edge phone (`tech-talks-801-designing-for-iphone-x`), HIG
`gestures` and `multitasking`, the UIKit scroll-view deceleration constants.
The corpus has no published thresholds for the system home gesture itself;
the reference-side numbers in section 2 are the general recogniser rules the
material does state, plus hand-observed behaviour marked (est.).

---

## 1. What the reference does (behaviour, in our words)

1. **One gesture, two axes, always redirectable.** Up means home, sideways
   along the bottom means the neighbouring app, and the two mix freely: the
   finger can head home, drift sideways, stop, or come back down, and the UI
   follows whatever it is doing now. Nothing is decided for good before the
   finger lifts (except that a pause shows the switcher while the finger is
   still down).
2. **Light input, big result.** Going home is meant to be a short, light flick
   of the thumb, not a long drag. The system keeps the momentum of the flick
   and turns it into the full transition. The material uses exactly this
   gesture as its example of amplifying a small input.
3. **Decisions use momentum, not position.** At release the system works out
   where the finger *would* come to rest if it kept coasting with scroll-like
   deceleration (the projection), and picks the outcome nearest that imagined
   end point. Deciding by the release position alone forces long drags
   (the material shows this failing for a thrown picture-in-picture window:
   you have to drag past half the screen and flicks snap back).
4. **Start rule.** A touch has to move about **10 pt** before it counts as a
   swipe; at that moment the direction is decided. From then on the content
   is placed where the finger is, counting the travel from touch-down, so
   the 10 pt are not lost.
5. **1:1 tracking.** While the finger is down, the thing it grabbed stays
   under it. As soon as content stops following the finger 1:1 people read it
   as "hit a limit" (rubber band) or as lag.
6. **Release velocity from history.** The velocity handed to the outcome is
   taken from the recent history of the touch, not from the last two points,
   so the last frame before lift-off cannot spoil a flick.
7. **Pause = deceleration, not a timer.** The switcher appears when the finger
   stops, detected from the sharp drop in speed (an acceleration spike) of a
   stopping finger. A harder stop is detected sooner. Waiting for "slow for N
   ms" is called out as too slow.
8. **Edge protection** (games only, optional): the first swipe only wakes the
   indicator, a second one performs the gesture. Tessera P2, unchanged.

Physical size: one Tessera point on the FP4 is 2.75 px at about 409 ppi, i.e.
0.171 mm; one reference point on its 3x phones is about 0.166 mm. Point values
therefore transfer 1:1 in physical finger travel (FP4 is 3 % larger). The FP4
screen is 393 x 851 pt, practically the same as the reference 6.1" phones, so
fractions of `W` and `H` transfer too.

---

## 2. Target numbers

Values without (est.) come from the reference rules in section 1. Fractions
are of the FP4 screen (`H` = 851, `W` = 393).

### 2.1 Start and classification

| Item | Target |
|---|---|
| Edge strip height | **30 pt** (3.5 % H) (est.). The strip must cover the whole area the thumb lands in when it starts on the bottom bezel; the FP4 bezel is thicker than the reference phone's, and the touch controller reports a fast-moving contact one or two scan frames late (8-16 pt at 1000 pt/s). Taps in the strip still reach the app; only a drag is claimed. |
| Claim slop | 6 pt (`Theme.edge.dragThreshold`, keep) |
| Travel origin | the touch-down point, always (keep). No slop is ever subtracted. |
| Classification point | 10 pt of total travel (`hypot(d, l)`) (reference hysteresis) |
| Tracking before classification | the card already follows the vertical component from the claim (6 pt) on; it must not sit still between 6 and 10 pt and then jump |
| Axis rule at classification | quick switch if `abs(l) >= 1.0 x max(d, 0)` (45 degrees) and `d < 50` (est.); otherwise home family; moving down: ignored |
| Redirect after classification | home family can still end as an app switch (arc rule, 2.3); quick switch stays horizontal |

### 2.2 Home family (swipe up)

| Item | Target |
|---|---|
| Card tracking | the point of the card under the finger at touch-down stays under the finger (1:1, within 10 %) until the card has shrunk to 0.62; above that it may lag (0.8x) as specified in `overlays.md` 5.3 |
| Home on release (not armed) | `v >= 100 pt/s` upward **and** `project(d, v, 0.998) >= 120 pt` (14 % H) **and** `d >= 24 pt` (est.). Examples: 30 pt at 190 pt/s, 60 pt at 120 pt/s, 24 pt at 200 pt/s all go home; a 60 pt flick (about 1 cm) at any normal flick speed goes home |
| Back into the app | `v <= -250 pt/s` (moving down), or not enough for home and `d < 110` |
| Switcher on release (not armed) | finger effectively still: `abs(v) < 100 pt/s` and `d >= 110 pt` (13 % H) (est.). A finger still moving up at 100-250 pt/s goes home, not to the switcher |
| Pause arming distance | `d >= 70 pt` (8 % H) (keep) |
| Pause: hard stop | speed falls from `>= 400` to `< 60 pt/s` within 60 ms: arm at once (keep). A finger that stops dead sends no motion events, so a 50 ms gap in samples must keep counting as a stop; the lift guard below handles the case where the gap was really the finger leaving |
| Pause: gentle stop | `< 60 pt/s` for 100 ms (keep) |
| Lift guard | release within **80 ms** of arming, with a pre-stop speed `>= 600 pt/s`: treat as a flick (home, with the pre-stop velocity), not as "paused" (est.). A stop before lift-off is a stop of the touch reports, not of the finger |
| Release when armed | back if `d < pauseD - 60` or `v < -250`; home if `v > 900`; else switcher (keep). Moving more than 90 pt further up while armed disarms, and the not-armed rules apply again (keep) |
| Arc switch (up, then sideways fling) | neighbour exists, `abs(vl) > 300`, `abs(vl) > 0.7 x abs(v)`, `sign(l) == sign(vl)`, `abs(project(l, vl, 0.998)) > 0.4 W` (157 pt) (est.) |

### 2.3 Quick switch (sideways along the bottom)

| Item | Target |
|---|---|
| Card tracking | 1:1 sideways, y fixed (keep) |
| Commit | neighbour exists in that direction and `abs(project(off, vl, 0.998)) > 0.4 x (W + 20)` (165 pt, 42 % W) and (`abs(off) > 16 pt` or `abs(vl) > 300 pt/s`) (est.). A 40 pt flick at 300 pt/s (40 + 150 = 190) commits; a slow drag commits after 165 pt |
| No neighbour | rubber band `rb(off, W, 0.45)` (keep) |
| Home screen, swipe right | same commit rule (the newest app slides in) |

### 2.4 Velocity (shared, `VelocityTracker` / `EdgeSwipeArea`)

| Item | Target |
|---|---|
| Timestamps | the touch event's own timestamp (`QEventPoint::timestamp`), not the clock at the moment QML handles it. Qt Quick delivers touch moves frame-synchronously (one compressed move per frame) and a slow frame shifts all handler times |
| Window | 100 ms, least squares (keep), at least 3 samples; with fewer, fall back to first-to-last over up to 150 ms |
| Release sample | the release position is added as the final sample before the release velocity is read |
| Direction reversal | cut the history only after the finger has moved **>= 4 pt** back along the gesture's main axis (up for the home family, sideways for quick switch) (est.). Never cut on a reversal of the other axis, and never on a 1-3 pt wobble |
| Rest rule | 0 if the newest sample is older than 80 ms at release (keep), measured in event time |
| Cap / floor | 8000 / 20 pt/s (keep) |
| Pause detector | uses the same event timestamps; a gap in touch samples alone may not drop the speed below the arming threshold faster than the lift guard allows (2.2) |

---

## 3. Current Tessera vs target

Source: `modules/core/qml/EdgeSwipeArea.qml`, `modules/core/src/velocitytracker.*`,
`modules/core/qml/Theme.qml` (`edge`), `modules/core/qml/Motion.qml`,
`modules/appswitcher/qml/AppSwitcher.qml` (functions `gestureMoved`,
`gestureReleased`, `homeMoved`, `homeReleased`, `releaseQuick`, `probePause`,
`fingerVelocity`), as of trunk 12022f2.

| Item | Current | Target |
|---|---|---|
| Units | logical pt everywhere (`QT_SCALE_FACTOR` 2.75 set in `shell/main.cpp` when unset); no pixel thresholds found | keep; verify on the device that the session does not export its own `QT_SCALE_FACTOR` (it would win and scale every threshold) |
| Edge strip | 24 pt (2.8 % H) | 30 pt (est.) |
| Claim slop | 6 pt (DragHandler threshold, logical pt) | 6 pt |
| Travel origin | press position (no lost travel) | same |
| Classification | 10 pt hypot; card frozen until then | 10 pt; card follows vertical travel from 6 pt |
| Quick-switch cone | `abs(l) > 1.25 x d` (38.7 degrees from horizontal), `abs(l) > 10`, `d < 50` | `abs(l) >= 1.0 x d` (45 degrees), `d < 50` |
| Card tracking (home) | grabbed point moves 1.2x at `d < 40`, about 0.9x at 100-150, **0.6-0.7x at 150-260**, then >1x (from `sOf`/`yOf`) | 1:1 within 10 % up to scale 0.62 (anchor rule) |
| Home on release | `v > 250` and `d > 40` | `v >= 100`, `project(d, v) >= 120`, `d >= 24` |
| Switcher on release, not armed | `abs(v) <= 250` and `d >= 110` | `abs(v) < 100` and `d >= 110` |
| Back on release | `v < -250`, else fallback | same |
| Pause arming | `d >= 70`; hard stop `>= 400 -> < 60` within 60 ms; gentle `< 60` for 100 ms; speed from the last 50 ms of samples **held until now** (a gap in samples reads as speed 0 after 50 ms) | as now, plus the 80 ms lift guard and event-time speeds |
| Release when armed, home | `v > 900` where `v` = the same held-sample speed (0 after a sample gap) | `v > 900` from event-time velocity, lift guard first |
| Arc switch | `abs(vl) > 500`, `abs(vl) > abs(v)`, `project(l, vl) > 0.5 W` (197 pt) | `abs(vl) > 300`, `> 0.7 abs(v)`, `> 0.4 W` (157 pt) |
| Quick switch commit | `project(off, vl) > 0.5 (W + 20)` (207 pt) and (`abs(off) > 20` or `abs(vl) > 400`) | `> 0.4 (W + 20)` (165 pt) and (`> 16` or `> 300`) |
| Home-screen flick ("home again") | `v > 250` and `d > 20` | `v >= 100` and `project(d, v) >= 80` (est.) |
| Velocity timestamps | tracker's own clock at QML handling time | event timestamps |
| Reversal rule | any 1-sample reversal on whichever axis moved more in the last step drops all earlier samples | >= 4 pt back on the main axis only |
| Release sample | depends on Qt emitting a centroid change for the release point | always added explicitly |
| Tests | scripted drags are straight, evenly timed lines (`tools/shot` `animateMove`): no lift-off wobble, no late first contact, no frame stalls | add the cases in section 5 |

---

## 4. Why it feels like it needs more travel (suspected causes, most likely first)

The thresholds themselves are not far off: with a correctly measured velocity
the current rules already send a 40 pt flick at 250 pt/s home. The extra
travel comes from the flick being *lost* or *misread* before those rules see
it, which teaches the user to make long, slow, deliberate swipes.

1. **The reversal rule throws the flick away at lift-off.** `VelocityTracker`
   drops the whole history as soon as one step goes the other way. A
   capacitive contact's centroid usually slides back 1-3 px (0.5-1 pt) as the
   fingertip rolls off the glass, and a thumb flick wobbles sideways at the
   end. Worked example: samples at d = 20, 45, 70, 90, then a lift-off sample
   at 88 pt. The tracker keeps only [90, 88] and reports about -125 pt/s
   (2 pt in one 16 ms frame). The home rule sees `abs(v) <= 250`, `d < 110` and
   puts the user **back into the app**. With a 4 pt rollback it reads -250 and
   also returns to the app. The same happens on the sideways axis: if the
   last step is mostly sideways and its sign flipped (a 2 pt wobble while the
   vertical step is 1 pt), the check runs on the sideways axis and again keeps
   two samples, so `v` is a few tens of pt/s. Only drags long enough to reach
   the switcher or home without help from velocity survive.
2. **The switcher band on release is too wide.** Not armed, `abs(v) <= 250`
   and `d >= 110` opens the switcher. A steady, unhurried swipe up (150-250
   pt/s, very common one-handed) therefore lands in the switcher instead of
   home, so going home needs a faster *and* longer swipe than on the
   reference, where a finger that is still moving up goes home.
3. **The pause detector can arm on the lift-off itself.** `fingerVelocity`
   holds the newest sample until now; 50 ms without a new touch sample reads
   as speed 0, and with a fast segment in the last 60 ms that is a "hard
   stop": the switcher arms. Gaps of that size happen when the touch
   controller stops reporting just before it reports the lift, or when the
   GUI thread stalls for a frame (offscreen card layers are created at the
   start of the gesture). The release then reads the same stale speed (0),
   which is not `> 900`, so the flick **opens the switcher** instead of going
   home.
4. **Clock, not event time.** Samples are timed when QML handles them.
   Qt Quick merges touch moves per frame; after a slow frame several moves
   arrive with almost the same time stamp (huge apparent speed) or the newest
   sample looks older than it is (rest rule: 80 ms -> velocity 0). Both make
   the outcome depend on frame timing instead of the finger.
5. **Late or missed starts in a thin strip.** The gesture only starts if the
   first reported contact is inside the bottom 24 pt. Starting on the FP4's
   bottom bezel, a quick thumb is often first seen 10-25 pt up; anything above
   24 pt goes to the app (it scrolls instead), and anything just inside the
   strip has already lost the travel made on the bezel. Users compensate by
   starting lower and pushing further.
6. **Sideways swipes are classified as "up" too easily.** A thumb swipe along
   the bottom naturally arcs upward. With the 1.25 cone, anything steeper than
   about 39 degrees becomes the home family, where the arc rule then wants
   `abs(vl) > 500`, `abs(vl) > abs(v)` and a projection beyond half the screen
   width. Combined with cause 1 (the sideways velocity is cut by the same
   reversal rule), a sideways flick often snaps back, so the user drags
   sideways further and flatter.
7. **The card trails the finger in the middle of the swipe.** From the pose
   functions, the grabbed point of the card moves only 0.6-0.7 pt per pt of
   finger between 150 and 260 pt of travel, and not at all between the 6 pt
   claim and the 10 pt classification. Visually the card lags, which reads
   as "needs more swipe" even when the outcome is right.
8. **Not a cause: pixels vs points.** All thresholds are in logical points
   and the FP4 point is within 3 % of the reference point physically. The
   only way to get a scale error is an inherited `QT_SCALE_FACTOR` from the
   session environment (check `/proc/<pid>/environ` of the running shell).

---

## 5. Verification

Tests the implementation must add (QML test in `modules/appswitcher/tests`
plus `tests/gestures/*.json` using `press` / `move` / `release` steps):

| Case | Input | Expect |
|---|---|---|
| Lift-off rollback | flick 0 -> 90 pt up in 60 ms, then a 2 pt move back down 8 ms before release | home |
| Lift-off wobble | same flick with a final 3 pt sideways step in the opposite sideways direction | home |
| Short flick | 30 pt up in 40 ms | home |
| Steady slow swipe | 300 pt up at 180 pt/s, released while moving | home (not switcher) |
| Stop and release | 200 pt up, hold 150 ms, release | switcher |
| Sample gap at lift | flick 120 pt in 80 ms, no samples for 60 ms, release | home (lift guard) |
| Diagonal quick switch | 60 pt right and 50 pt up in 120 ms | neighbour app |
| Sideways flick | 40 pt right at 300 pt/s | neighbour app |
| Late start | press at 28 pt above the bottom, flick up 60 pt | home |
| Frame stall | flick with a 70 ms gap between two move events in the middle | home; velocity from event timestamps |

Unit tests for `VelocityTracker`: 1-3 pt reversal keeps history; 4 pt
reversal cuts it; reversal on the minor axis never cuts; explicit timestamps
are used when given.

On the device: run with a gesture log (per sample: event time, handler time,
d, l; per release: v, vl, outcome) and with `libinput debug-events` in
parallel, to confirm causes 1, 3 and 4 and to tune the (est.) values.

## 6. Ownership

- `modules/core` (core-request from appswitcher): `VelocityTracker` reversal
  hysteresis and main-axis option, event timestamps through `EdgeSwipeArea`,
  explicit release sample, `Theme.edge.bottom` 24 -> 30.
- `modules/core`: the late-zone capture tokens (`Theme.edge.lateMinSpeed`,
  `lateSideRatio`, section 7.1) used by `EdgeSwipeArea`.
- `modules/appswitcher`: `SheetGesture` (pose, pause detector, release
  table, section 7), tests above.
- `overlays.md` 5.2-5.7 and `motion.md` 4.3 should be updated to these
  numbers once tuned on hardware; until then this document wins where they
  differ.

---

## 7. The sheet model (current; supersedes the classification in 2.1 and the cones in 2.2-2.3)

Product direction, in the owner's words: "Think about it like pushing a sheet
of paper up. If you have a sheet of paper on a desk you can push up on it from
any point and at any angle and by and large it will go up." Any swipe that
starts on the bottom edge is the sheet, at any angle, and the sheet follows
the finger. Implementation: `SheetGesture` (C++,
`modules/appswitcher/src/sheetgesture.*`); `AppSwitcher.qml` feeds it the
`EdgeSwipeArea` samples and draws its pose. Unit tests:
`modules/appswitcher/tests/tst_sheetgesture.cpp`.

### 7.1 Capture

| Item | Rule |
|---|---|
| Strip | the bottom 30 pt, edge to edge, corners included; no axis lock. A press there that moves 6 pt (`Theme.edge.dragThreshold`) in **any** direction is the sheet |
| Travel origin | the press point; the pose at the claim already includes the 6 pt (no jump) |
| Late zone | 24 pt above the strip. Claims only a fast stroke: `Theme.edge.lateMinDistance` (30 pt) up at `Theme.edge.lateMinSpeed` (500 pt/s) or faster (= within `lateWindowMs`, 60 ms), at most `Theme.edge.lateSideRatio` (2.75 = 70 degrees off vertical) sideways per point up; or the graze proof (12 pt at 400 pt/s). Off while the keyboard is up |

Trade-off of the late zone: it overlaps the bottom of every app. The speed
gate is what keeps a list scroll (typically 150-400 pt/s at the start) that
begins near the bottom with the app; the angle is relaxed (45 -> 70 degrees)
because a thumb coming off the bezel is rarely vertical, but a stroke flatter
than 70 degrees there is a horizontal scroll or slider and stays with the
app. Raising `lateMinSpeed` protects scrolling more and misses more slow bezel
swipes that the panel first reports above the strip; lowering it does the
opposite. Inside the strip there is no speed or angle gate. (Before this
change the late zone's real limit was 45 degrees whatever the token said: a
DragHandler with one axis enabled never claims a stroke more than 45 degrees
off that axis. `EdgeSwipeArea` now enables both axes once a late stroke has
proven itself.)

### 7.2 Follow

No direction lock, no early classification: the pose is a function of the
finger's travel `d` (up) and `l` (sideways) since the press, from the first
report to the release.

| Item | Rule |
|---|---|
| Scale | 1 -> 0.62 over the first 320 pt up (ease out), then -> 0.35 over 300 pt more; sideways travel does not shrink it |
| Anchor | the point of the card under the finger at the press stays under the finger in x and y, at every scale (`lateTrack` 1: 1:1 all the way; the 0.8 lag above 0.62 is gone). Down travel follows too |
| Corners | from the card's radius to `Theme.radius.card` over 110 pt up or 12 pt sideways, whichever is further |
| Neighbour | while the card is off its rest sideways, the app on that side (if any) is drawn beside it at one card step (scaled with the card below 0.9), fading in over the first 40 pt |
| Veil | up: 0 -> 0.55 between 20 and 200 pt, back to 0 above 330 pt; sideways: 0 -> 1 over 60 pt (less higher up) |
| Without a neighbour | the card still follows 1:1 (no rubber band) and goes back on release |
| Home screen | the newest app waits one card step off the left edge at 0.9; it moves with the finger in every direction (right brings it in 1:1); the veil follows up and sideways |
| Pause | unchanged (2.2): from 70 pt up, a hard stop or < 60 pt/s for 100 ms arms the switcher; the card then hovers around its slot (and grows back as the finger comes down); 90 pt further up disarms and the card follows again from where it is drawn |

Measured "card under finger" error (distance between the finger and the
grabbed point of the drawn card, every report of the drag, resampling off):
0.00 pt in the unit tests (5 angles x 3 start points, curves, slow wanders)
and 0.0000 pt end to end in `tst_appswitcher.qml` (`test_sheet*`: the finger
as the edge area received it against the hero springs the cards draw). With
resampling on, the card follows the resampled finger, which trails the newest
report by the resampling offset (5 ms of finger travel, checked by the
`test_resampled*` cases).

### 7.3 Release (the only decision)

`d`, `l`: travel since the press; `off`: how far the card is sideways from its
rest (`l` plus the offset of a grabbed, settling quick switch); `v`, `vl`: the
release velocity (VelocityTracker, the resampled series is not used for it).
In this order:

| # | Outcome | Rule |
|---|---|---|
| 1 | Quick switch to the neighbour on side `sign(off)` | a neighbour there; `project(off, vl)` past `quickCommitFraction` (0.4) of a card step (W + 20) in the same direction, after `quickMinOffset` (16 pt) or a `quickMinVelocity` (300 pt/s) flick; the stroke ends **mostly sideways**: a flick (speed >= 300) with `abs(vl) >= sideCone x abs(v)` (2.0, i.e. flatter than 63 degrees off vertical), a slow release with `abs(l) >= sideCone x d`; and either **low** (`d < quickMaxUp`, 50 pt) or a sideways fling (`abs(vl) >= 300`, the arc: up, then sideways) |
| 2 | Back into the app | moving down: `v <= backVelocity` (-250) |
| 3 | Home (home screen: "home again") | `v >= 100`, `project(d, v) >= 120` (home screen 80) and `d >= 24`; or a graze: `d >= 8`, `v >= 250`, `abs(l) <= sideCone x d` |
| 4 | Switcher | not armed, still finger (`abs(v) < 100`) and `d >= 110` |
| 5 | Back | everything else (also: no neighbour on that side) |

Armed (paused): unchanged from 2.2: lift guard (released within 80 ms of
arming after >= 600 pt/s: home), back if 60 pt below the pause point or moving
down, home above 900 pt/s, else the switcher. On the home screen an armed
switcher stays open.

The springs get the pose's derivatives times the release velocity, both axes
(`velocityCx/Cy/Scale/Radius`).

Consequences, deliberately: a swipe that starts sideways and curves up goes
home (the release is up); one that starts up and curves sideways low switches
(the release is sideways and low); 10-60 degree flicks from either corner go
home with apps on both sides. A flick flatter than 63 degrees off vertical that
stays low is the quick switch when there is an app on that side, and is judged
by its upward part otherwise (an 80 degree flick of 200 pt goes home when there
is no app on that side, and back when it does not rise 24 pt).

### 7.4 Tokens to tune on the phone

All in `SheetGesture` (Q_PROPERTYs with these defaults, readable and writable
from QML as `AppSwitcher.sheet.<name>`) and in `Theme.edge`. The five release
thresholds the lock screen shares (7.5) live in `Theme.edge` and are bound into
`SheetGesture` by `AppSwitcher.qml`: `Theme.edge.sideCone`,
`grazeMinDistance`, `grazeMinVelocity`, `flickMinTravel` (-> `homeMinDistance`)
and `backVelocity`. Tune those in Theme so both gestures move together.

| Token | Default | Raise it to ... / lower it to ... |
|---|---|---|
| `Theme.edge.sideCone` | 2.0 (63 degrees off vertical) | more angled flicks go home (and graze-unlock) / more of them switch apps |
| `quickMaxUp` | 50 pt | slow sideways drags higher up still switch / need to stay lower |
| `quickCommitFraction`, `quickMinOffset`, `quickMinVelocity` | 0.4, 16, 300 | quick switch needs more / less sideways travel or speed |
| `homeMinVelocity`, `homeMinProjection`, `Theme.edge.flickMinTravel` | 100, 120, 24 | home needs a stronger / lighter flick (flickMinTravel: also the lock screen's minimum commit travel) |
| `Theme.edge.grazeMinVelocity`, `Theme.edge.grazeMinDistance` | 250, 8 | fewer / more light bezel flicks go home and unlock |
| `Theme.edge.backVelocity` | -250 pt/s | how fast a finger must move down at release to go back (home gesture) / to cancel (lock screen) |
| `switcherMaxSpeed`, `switcherMinDistance` | 100, 110 | the switcher on release without a pause |
| `pauseMinDistance`, `pauseStillSpeed`, `pauseGentleMs`, `pauseHardStopMs`, `pauseFastSpeed` | 70, 60, 100, 60, 400 | pause detection |
| `liftGuardMs`, `liftGuardSpeed`, `armedHomeVelocity` | 80, 600, 900 | flicks that stop just before the lift |
| `lateTrack` | 1.0 | card speed per finger speed above scale 0.62 |
| `Theme.edge.lateMinSpeed` | 500 pt/s | late zone: fewer scrolls taken / fewer slow bezel swipes caught |
| `Theme.edge.lateSideRatio` | 2.75 (70 degrees) | late zone angle |
| `Theme.edge.bottom` | 30 pt | strip height |

### 7.5 Lock screen: the unlock swipe is a sheet too

The unlock zone of the lock screen (`unlockGesture`: the bottom 128 pt, i.e.
the 80 pt unlock strip plus the empty wallpaper below the notification list,
quick buttons and home indicator included) follows the same model.
Implementation: `UnlockRule` (C++, `modules/lockscreen/src/unlockrule.*`,
unit tests `tst_unlockrule.cpp`); `LockScreen.qml` feeds it the release.

| Item | Rule |
|---|---|
| Capture | a press anywhere in the zone that moves 6 pt in **any** direction is the unlock swipe (`axisLock: false`: before, the 128 pt zone turned the axis lock on, which never claimed strokes more than ~40 degrees off vertical). A press on the flashlight / camera button that does not move stays a tap / press-and-hold on the button; one that moves is the swipe |
| Follow | the cover (passcode path) or wallpaper and cover ("allowed in" path) follow the stroke's **upward** component 1:1 from the first frame, at any angle; the cover never moves sideways. Below the rest it rubber-bands, as before. No early sideways freeze |
| Release | unlock (or open the passcode page) when `commits(position, v)`: `v > Theme.edge.backVelocity` (-250), `position >= Theme.edge.flickMinTravel` (24) and `project(position, v) >= 0.2 x height` (170 pt) (lock-swipe-to-passcode.md 2.4); **or**, only for a press in the bottom strip (within `Theme.edge.bottom`, 30 pt, of the bottom edge: the home gesture's whole sheet), a graze: `d >= Theme.edge.grazeMinDistance` (8), `v >= Theme.edge.grazeMinVelocity` (250), `abs(l) <= Theme.edge.sideCone x d`. Higher up in the 128 pt zone a light brush (pocket, handling) must not unlock: only the commit rule applies there, still at any angle. Otherwise the cover settles back. `position` is the cover position (a caught flight's start plus `d`), `d`/`l` the stroke since the press |
| Passcode page | the same rule for a drag that catches the flying cover: a release that does not commit while the page was opening closes it (`closePad`) |
| Face | any claimed stroke starts the once-per-opening face attempt, sideways starts included |
| Boundaries | the notification list (scrolling, row swipes) ends where the zone starts and keeps its own drags; the middle zone between the clock and the list (`historyGesture`) is unchanged: up reveals the history, down hides it, a mostly sideways release (`axisCone` 1.2) does neither |

Consequences: a 10-80 degree flick from either corner or the middle unlocks; a
stroke that starts sideways and curves up unlocks; one that rises a little and
then runs sideways along the bottom (not moving up at the release, short of a
fifth of the screen) settles back; a light 8+ pt flick off the bezel unlocks,
the same flick 80 pt up does not (a real flick from there does); a 7 pt twitch
never does.
