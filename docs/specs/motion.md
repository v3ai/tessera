# Motion, gestures, scroll physics and haptics: functional spec

Status: clean-room spec, written for implementers who do not read the reference
material. Every number below is either taken from the reference platform's
published guidance or behaviour (stated as fact) or is an engineering choice
marked **(est.)**. Where Tessera already uses a value that is within tolerance,
the spec keeps it so that nothing churns for no reason.

Scope: the spring engine and its presets (`modules/core`: `SpringValue`,
`SpringBehavior`, `Motion`; `apps/kit`: `KitSpring`, `KitSpringBehavior`,
`KitMotion`), velocity tracking and momentum projection, rubber-banding,
scrolling (deceleration, edges, paging, snapping, scroll-to-top,
pull-to-refresh, large titles), gesture thresholds and arbitration (system edge
gestures, back swipe, sheets, row swipe actions, presses), interruptibility,
haptic vocabulary and per-event mapping, reduce motion.

Out of scope: the visual design of individual panels (covered by their own
specs), sound.

Sources consulted (reference side): the reference platform's design guidelines
on motion, gestures, feedback, haptics, scroll views and accessibility; its
developer-conference sessions on fluid interfaces (2018), on springs (2023), on
interruptible navigation transitions (2024) and on the 2025 design refresh; the
reference scroll-view deceleration-rate constants; an open-source
reimplementation of the reference spring API (MIT/BSD, used only to confirm
preset values and the parameter conversion maths).

---

## 1. Overview and design intent

Tessera should feel like a physical object that is always listening:

1. **Respond instantly.** Nothing waits for a timer before reacting to a
   finger. A press shows feedback on the same frame; a drag moves content on
   the first frame after the slop is crossed. Latency is the first thing people
   notice.
2. **Track the finger 1:1.** While a finger drives something, it stays exactly
   under the finger (or follows a documented resistance curve at a boundary).
   The grab point is kept; content never jumps to centre itself on the finger.
3. **Hand momentum over.** When the finger lifts, its velocity becomes the
   initial velocity of whatever animation follows. Position and velocity are
   continuous at every hand-off; no animation starts from rest after a fling.
4. **Use springs, not durations.** Everything that moves is a damped spring
   described by `response` (pace) and `dampingFraction` (bounce). Springs can
   be retargeted mid-flight without a velocity jump.
5. **Interruptible and redirectable.** Every transition can be caught by a new
   touch, reversed, or turned into a different transition, at any moment. A
   button tap during a transition is honoured, never dropped.
6. **Decide by intent, not position.** Release decisions (open/close, which
   page, which corner, which detent) use the *projected* resting point of the
   gesture (position plus momentum), not only where the finger lifted.
7. **Soft boundaries.** Hitting a limit is felt as growing resistance
   (rubber-band), never as a wall. The content always shows it understood the
   finger.
8. **No overshoot without momentum.** A transition started by a tap uses a
   critically damped spring. A small bounce is a reward for a gesture that had
   momentum in that direction.
9. **Symmetric paths.** What leaves in one direction comes back along the same
   path (push from the right, pop to the right; sheet up from the bottom, down
   to dismiss).
10. **Haptics confirm, they do not decorate.** Each haptic has one meaning and
    is played in sync with the visual event it confirms. Most interactions have
    none.
11. **Motion is optional.** With reduce motion on, spatial transitions become
    cross-fades and bounces disappear; finger tracking stays 1:1.

---

## 2. Foundations

### 2.1 Units and conventions

| Quantity | Unit | Notes |
|---|---|---|
| Distance | pt (logical point; 1 pt = 2.75 physical px on the FP4) | All thresholds in this spec are pt. |
| Time | s (springs), ms (thresholds) | |
| Velocity | pt/s | Positive = in the direction of the gesture's "opening"/scroll axis as documented per gesture. |
| Normalised progress | 0..1 | Velocity in progress/s = (pt/s) / travel(pt). |
| Frame rate | 60 Hz on the FP4 (est. from panel spec) | Physics must use the real frame delta; never assume 16 ms. |

### 2.2 The spring model

A spring moves a value `x` towards `target` with velocity `v`:

```
a = -k * (x - target) - c * v        (mass = 1)
k = (2*pi / response)^2
c = 4*pi * dampingFraction / response
```

- `response` (s): period of the undamped oscillation. It is the perceived pace
  of the motion; a critically damped spring visibly arrives in roughly
  `response` seconds and settles to 0.5 % in about 1.2 x `response`.
- `dampingFraction` (zeta): 1.0 = no overshoot (critically damped), below 1
  bounces, above 1 is sluggish (overdamped; use only for decaying motion).
- Designer-facing alternative: `bounce = 1 - dampingFraction` for bounce >= 0;
  for bounce < 0, `dampingFraction = 1 / (1 + bounce)`. The reference
  platform's "duration" parameter is the same number as `response`.
- Bounce guidance: 0 for most things; about 0.15 feels brisk but not bouncy;
  0.3 is clearly bouncy; above 0.4 looks exaggerated and must not be used for
  UI chrome.

**Integration requirements (both `SpringValue` and `KitSpring`).**

1. Step with the real frame delta from the animation driver; clamp a single
   step to 64 ms (a stalled frame must not teleport the value) and sub-step at
   <= 1/480 s with semi-implicit Euler, or use the closed-form solution. (Both
   engines already do this.)
2. Retargeting (`animateTo` while running) keeps the current value **and**
   velocity. Never reset velocity on retarget.
3. Catching (`snapTo` from a new touch) stops the spring where it is; the next
   finger movement continues from that value (no jump to the old target).
4. Rest: the spring is at rest when `|x - target| < epsilon` and
   `|v| < 60 * epsilon` per second; at rest it snaps exactly to target and
   emits `settled`. Epsilon by value type:

   | Value type | epsilon |
   |---|---|
   | positions, sizes in pt | 0.05 |
   | angles in degrees | 0.05 |
   | normalised 0..1 (progress, opacity, scale) | 0.0005 |

5. "Visually done" signals (for chaining UI work) fire at the **perceptual**
   end (`response` seconds after the last retarget), not at the settling end.
   Logic that must wait (destroying a page, unloading an overlay) uses
   `settled`.
6. Determinism: `advance(seconds)` steps manually (tests).

**Qt `SpringAnimation` (used by `SpringBehavior`/`KitSpringBehavior`).** Qt
integrates in fixed 16 ms explicit-Euler steps and keeps velocity on retarget.
It is acceptable for small property springs (press scale, toggle knobs,
segment highlights) with presets whose `response >= 0.3 s`. It must not be used
for presets faster than that (`interactive`, 0.15 s: the per-step damping term
exceeds 1 and the velocity alternates sign each step) and never for anything
gesture-driven; use `SpringValue`/`KitSpring` there.

### 2.3 Canonical presets

Tessera names are kept for API stability. The "reference family" column says
which reference behaviour each one stands in for.

| Preset | response (s) | zeta | bounce | Use | Reference family |
|---|---|---|---|---|---|
| `smooth` | 0.50 | 1.00 | 0 | Default for anything started by a tap: overlays, fades in space, sheets presented by tap | "smooth" default spring (0.5 s, no bounce) |
| `standard` | 0.55 | 0.825 | 0.175 | General purpose when a hint of liveliness is wanted | legacy default spring (0.55 s, 0.825) |
| `snappy` | 0.35 | 0.90 | 0.10 | Panels following a flick (Control Center, Notification Center, lock pad), press-scale springs | Tessera-specific quick spring (est.; faster than the reference "snappy" so finger-driven panels catch up) |
| `bouncy` | 0.50 | 0.70 | 0.30 | Playful settles after momentum: icon drop in edit mode, OSD pop, success marks | "bouncy" (0.5 s, bounce 0.3) |
| `gentle` | 0.80 | 1.00 | 0 | Ambient: wallpaper zoom/dim, lock fade | (est.) |
| `interactive` | 0.15 | 0.86 | 0.14 | A value that chases the finger with a tiny lag (slider fill, OSD level, stretch) | "interactive" spring (0.15 s, 0.86) |
| `appLaunch` | 0.42 | 0.88 | 0.12 | Icon -> window zoom, folder open | (est., current value kept) |
| `appClose` | 0.38 | 0.92 | 0.08 | Window -> icon on home gesture | (est., current value kept) |
| **new** `push` | 0.42 | 1.00 | 0 | Navigation push/pop by tap; back-swipe completion | (est.; matches current Kit value) |
| **new** `page` | 0.35 | 1.00 | 0 | Pagers (home screen pages, weather locations, photo viewer) | (est.; home screen already uses 0.36/1.0) |
| **new** `bounceBack` | 0.50 | 1.00 | 0 | Scroll content returning inside its bounds; rubber-band release | (est.) |
| **new** `momentum` | 0.45 | 0.80 | 0.20 | Dismissals and snaps *after a fling* in the direction of travel (sheet swipe-down, now-playing style dismiss) | reference uses 80 % damping for momentum dismissals |
| **new** `fade` | 0.30 | 1.00 | 0 | Opacity-only transitions, including every reduce-motion replacement | (est.) |

Rules:

- Pick by intent: tap-initiated -> zeta 1.0 preset; finger-released with
  momentum in the direction of travel -> the same response with zeta 0.80-0.90
  (or `momentum`); finger-released against momentum or with |v| < 300 pt/s ->
  zeta 1.0.
- Multi-property transitions (position + scale + corner radius + opacity) may
  use different springs that finish at different times; that is desired. Do not
  force them to end together.
- `KitMotion` mirrors the shared block of `Motion` (ctest `kit.token_sync`);
  new presets are added to both in the same change.

### 2.4 Velocity tracking

One algorithm everywhere (shell and apps). Today `EdgeSwipeArea`,
`SpringValue` and `KitSpring` each have their own; the Kit components that use
`DragHandler.centroid.velocity` are wrong (see section 10).

1. Keep timestamped position samples of the controlling touch point; drop
   samples older than **100 ms**.
2. Velocity = least-squares slope (or first-to-last difference) over the kept
   samples, using the event timestamps (not the wall clock at handler time),
   in pt/s.
3. **Rest rule:** if the newest sample is older than **80 ms** at release
   time, the release velocity is 0. A finger that stopped before lifting never
   flings. (Matches the current `EdgeSwipeArea` rule.)
4. Clamp the release velocity to **8000 pt/s** (est.) per axis.
5. Ignore release velocities below **20 pt/s** (est.): treat as 0.
6. Never use Qt's per-point velocity (`centroid.velocity`, `QEventPoint::velocity`):
   it is not updated while the finger rests and is unreliable for synthesised
   input.

### 2.5 Projection (where would it come to rest?)

Decisions at release use the resting point that the reference scroll
deceleration would reach:

```
project(position, velocity, rate) = position + (velocity / 1000) * rate / (1 - rate)
```

- `rate` is the per-millisecond velocity retention factor.
  - **normal = 0.998**: momentum carries far (scrolling, free throws). A
    velocity of v pt/s adds 0.499 x v pt.
  - **fast = 0.99**: momentum carries a short way (pagers, pickers, snapping).
    Adds 0.099 x v pt.
- Choose the endpoint (detent, corner, page, open/closed) nearest to the
  projected point, not to the release point.
- Additional per-gesture velocity rules (section 4) may override: e.g. a
  decisive fling in one direction always wins even if the projection falls
  just short.

| v (pt/s) | +distance at 0.998 | +distance at 0.99 |
|---|---|---|
| 100 | 50 | 10 |
| 250 | 125 | 25 |
| 500 | 250 | 50 |
| 1000 | 499 | 99 |
| 2000 | 998 | 198 |
| 3000 | 1497 | 297 |
| 5000 | 2495 | 495 |
| 8000 | 3992 | 792 |

`Motion.project` and `KitMotion.project` already implement this formula
(default rate 0.998).

### 2.6 Rubber-banding

When a finger drags something past a limit, the displayed overshoot is

```
rubberBand(x, d, c = 0.55) = (1 - 1 / (x * c / d + 1)) * d
```

- `x` = how far the finger has gone past the limit (pt, >= 0; apply sign
  separately), `d` = the dimension of the thing along that axis (viewport
  height for vertical scrolling, viewport width for horizontal pagers, a
  smaller fixed number for panels: see table), `c = 0.55`.
- The displayed overshoot approaches `d` asymptotically and is never more than
  `d`. Its slope at the limit is `c` (0.55): the first points of overshoot
  move at a bit over half the finger speed and get stiffer from there.
- The finger's own position past the limit is tracked unclamped, so moving
  back un-stretches exactly along the same curve (no hysteresis).
- On release past a limit: return with `bounceBack` (0.50 s, zeta 1.0),
  starting from the displayed overshoot with the release velocity converted to
  displayed units (multiply by the curve slope at that point:
  `c / (x*c/d + 1)^2`). If the release velocity points back into bounds, the
  content simply continues with that velocity and the bounds spring catches it.

Displayed overshoot in pt for some finger overshoots:

| finger x | d = 807 (app viewport) | d = 393 (screen width) | d = 120 (sheet top) | d = 80 (row swipe) |
|---|---|---|---|---|
| 25 | 13.5 | 13.3 | 12.3 | 11.7 |
| 50 | 26.6 | 25.7 | 22.4 | 20.5 |
| 100 | 51.5 | 48.2 | 37.7 | 32.6 |
| 200 | 96.8 | 85.9 | 57.4 | 46.3 |
| 300 | 137.0 | 116.2 | 69.5 | 53.9 |
| 400 | 172.9 | 141.0 | 77.6 | 58.7 |
| 600 | 234.2 | 179.4 | 88.0 | 64.4 |
| 800 | 284.7 | 207.6 | 94.3 | 67.7 |

Where it applies and with which `d`:

| Surface | d |
|---|---|
| Any vertical scroll view (lists, pages, web content, notification list) | viewport height |
| Horizontal scroll views and pagers (home screen pages, weather, photo viewer, app switcher card strip) | viewport width |
| Sheet dragged above its highest detent | 120 pt (est.; current) |
| Control Center pulled past fully open | 160 pt (current) |
| Row swipe actions dragged in the non-action direction | 80 pt (est.; current) |
| Slider dragged beyond min/max (Control Center "stretch") | 0.1 x slider length (est.) |

### 2.7 Non-spring timing

Durations and easing curves are allowed only for things that do not move:
cross-fades of content that changes in place, colour changes, spinner rotation
(linear, continuous), text caret blink. Tessera durations (`Motion.fast` 150 ms,
`normal` 250 ms, `slow` 350 ms) stay. With reduce motion they are **not**
shortened (see section 7): a fade is already the reduced form.

---

## 3. Scrolling

Applies to every scrollable surface: Kit `GroupedList`, `GroupedListView`,
`InsetGroupedList`, app-specific `Flickable`/`ListView`/`GridView`, and shell
lists (notification list, App Library, Control Center expanded lists, setup
lists).

### 3.1 Tracking

| Rule | Value |
|---|---|
| Scroll starts after the touch moves this far along a scrollable axis | 10 pt (reference "hysteresis") |
| Content jump at start | none: the offset is measured from the point where the slop was crossed |
| Direction lock (scroll views scrollable in one axis) | the other axis is ignored for the whole drag |
| Direction lock (two-axis content, e.g. zoomed photo) | lock to the dominant axis if the first 10 pt are within 25 deg (est.) of it; otherwise free |
| Tracking | 1:1 with the finger, in bounds |
| Past bounds while dragging | rubber band (2.6), d = viewport size |
| Always bounce | vertical lists bounce even when content is shorter than the viewport; horizontal-only views bounce only if scrollable (est.) |
| Second finger during a scroll | ignored; the first finger keeps control. If the first finger lifts while the second remains, the scroll ends (release velocity from the first finger) and the second finger may start a new scroll after its own slop (est.) |

### 3.2 Deceleration (momentum)

After release with velocity `v0` (pt/s, from 2.4):

```
v(t)   = v0 * rate^(t_ms)
pos(t) = pos0 + (v0 / 1000) * rate * (1 - rate^(t_ms)) / (1 - rate)
```

| Parameter | Value |
|---|---|
| Rate, normal content | 0.998 per ms |
| Rate, "fast" content (pickers, short horizontal carousels) | 0.990 per ms |
| Stop when | |v| < 5 pt/s (est.); then snap the offset to the nearest physical pixel |
| Velocity cap | 8000 pt/s (est.) |
| Time to stop from 1000 / 3000 / 8000 pt/s (normal rate) | 2.3 / 2.8 / 3.3 s (most of the distance is covered in the first 0.5 s) |
| Total coast from 1000 / 3000 / 5000 pt/s | 499 / 1497 / 2495 pt |

This is an **exponential** decay: fast at first, with a long soft tail. A
constant-deceleration model (what Qt's `Flickable` does: velocity decreases
linearly, then stops abruptly) is wrong in feel and must be replaced
(section 10, P1 task K3).

**Repeated flicks (acceleration):** if a new flick starts while content is
still coasting in the same direction with |v| > 600 pt/s (est.), the new release
velocity is `v_new + 0.8 x v_coasting` (est.), still clamped to the cap. This
lets people cover long lists with a few quick flicks.

### 3.3 Hitting an edge during momentum

1. When coasting content crosses a bound, switch from deceleration to the
   `bounceBack` spring (0.50 s, zeta 1.0) with target = the bound and initial
   velocity = the current coasting velocity, clamped to 4000 pt/s (est.).
2. The content overshoots past the bound by at most about
   `v / (omega * e)`: about 29 pt at 1000 pt/s, 59 pt at 2000 pt/s, 117 pt at
   4000 pt/s. Hard clamp: overshoot <= 0.15 x viewport (est.; 121 pt on the
   807 pt app viewport).
3. It then returns into bounds without oscillating.
4. If the content was already past the bound when released (rubber-banding),
   see 2.6 release rule.

### 3.4 Touches on moving content

| Situation | Behaviour |
|---|---|
| Touch down while content coasts or bounces | Content stops on that frame, exactly where it is (no jump). |
| That touch lifts without moving 10 pt | Nothing is activated (it was a "stop" tap). Rows must not highlight or fire. |
| That touch moves | A new scroll starts from the stopped offset. |
| Touch down on still content over a row | The row highlight appears after **100 ms** (est.) if the finger has not started scrolling; a tap released earlier shows the highlight for at least 1 frame and then fires. If a scroll starts, the highlight is removed (no flash). |
| Touch down while rubber-banded | Content is caught at its displayed overshoot; dragging continues along the rubber-band curve from the equivalent finger overshoot (invert the curve: `x = d * s / (c * (d - s))` for displayed overshoot `s`). |

### 3.5 Paging

Pagers: home screen pages, weather locations, photo viewer, onboarding pages,
calendar month strip, week strip.

| Rule | Value |
|---|---|
| Tracking | 1:1; rubber band at first/last page with d = page width |
| Release decision | target = round(project(position, v, **0.99**) / pageWidth) |
| Velocity override | if |v| >= **250 pt/s** (est.) in a direction and the finger moved >= 10 pt that way, go one page in that direction, even if the projection stays on the current page |
| Max pages per release | 1 from the page the drag started on |
| Animation | `page` spring (0.35 s, zeta 1.0), initial velocity = release velocity in pages/s (pt/s divided by page width) |
| Interrupt | a touch during the settle catches the pager (3.4) |
| Page indicator | updates when the projected target changes, not when the animation ends (est.) |
| Haptic | none for page changes by swipe. `selection` for each page crossed while scrubbing the page dots |

### 3.6 Snapping to items (wheels, carousels)

Wheel pickers (time/date, timer), carousels with item snapping:

- Decelerate with the **fast** rate (0.99) using the exponential model.
- At release, compute the projected rest point, round it to the nearest item,
  and instead of free deceleration run the `page` spring to that item with the
  release velocity. (Equivalent to the reference "target content offset"
  adjustment.)
- Wheel pickers play `selection` each time an item crosses the centre line,
  rate limited (6.5). Items crossing at more than 25 per second (est.) produce
  one tick per 40 ms instead of per item.

### 3.7 Scroll to top (status bar tap)

Reference behaviour: tapping the status bar scrolls the frontmost scroll view
of the foreground app to its top, with a spring.

| Rule | Value |
|---|---|
| Hit area | full status bar height (`Theme.statusBarHeight`, 44 pt) across the screen width, except active status bar items that have their own tap (call pill, recording indicator) |
| Target | the scroll view the foreground app declares as primary; in Kit apps the current `Page`'s flickable of the current `NavigationStack` (topmost visible page; inside a presented sheet, the sheet's list) |
| Animation | `smooth` spring (0.50 s, zeta 1.0) from the current offset and current velocity (a coasting list hands its velocity over) to the top-most rest offset (large title fully expanded) |
| Very long distances | if the distance is more than 10 viewport heights (est.), first jump to 1 viewport height below the top, then animate (avoids instantiating every virtualised row on the way) |
| No scrollable / already at top | nothing happens, no haptic |
| Shell surfaces | over the home screen or lock screen the tap does nothing; over Notification Center it scrolls the notification list to the top |
| Haptic | none |

Transport (because apps are separate Wayland clients): the shell sends a
session-bus signal, e.g. `org.tessera.Shell1` `/org/tessera/Shell1`
`ScrollToTop(s appId)`; `AppWindow` in Kit subscribes, matches its own app id,
and calls the animated `scrollToTop()` described above. Non-Kit clients ignore
it. (See tasks C4, S1, K7.)

### 3.8 Large title and navigation bar during scroll

Kit `Page` (44 pt bar + 52 pt large title):

| Scroll offset s (pt; 0 = at rest, negative = pulled down) | Large title | Inline title | Bar background |
|---|---|---|---|
| s < 0 (overscroll) | **moves down with the content by -s** (it belongs to the content) and scales up about its leading edge: `scale = 1 + min(0.1, -s / 500)` (est.) | hidden | hidden |
| 0 .. 0.85 x 52 | scrolls up with content 1:1, fades out | hidden -> fades in during the last 40 % | hidden |
| >= 0.85 x 52 | gone | shown | shown (material) with hairline |

- The large title never stays pinned while content is pulled away below it
  (current bug, see 10.4).
- Releasing in the middle of the collapse range does not snap (est.; the
  reference leaves partial collapse as is unless the scroll comes to rest
  within the title range, in which case it settles to fully expanded or fully
  collapsed, whichever is nearer, with `smooth`).

### 3.9 Pull to refresh

| Rule | Value |
|---|---|
| Indicator position | centred horizontally, in the gap that opens between the bar (or large title) and the content |
| Progress while pulling | indicator appears after 10 pt of pull; its 8 spokes (or ring) fill progressively with pull distance up to the threshold |
| Trigger | when the displayed pull reaches **threshold = 80 pt** (est.) *while the finger is still down*: refreshing starts immediately, the indicator starts spinning, `impact(Light)` plays once. Releasing earlier does nothing. |
| Content inset while refreshing | after release, content settles (`bounceBack`) to a resting offset of 60 pt (est.) below the top so the spinning indicator stays visible above the first row |
| End of refresh | indicator fades/scales out (`fade`), then the content springs back to 0 with `smooth`; if the user has scrolled away meanwhile, only the inset is removed, without moving what they see (adjust offset by the same amount) |
| Pulling again while refreshing | normal rubber band; no second trigger |
| Haptic | `impact(Light)` at the trigger moment only |

### 3.10 Scroll indicators

| Rule | Value |
|---|---|
| Appearance | thin rounded bar, 3 pt wide (est.), at the trailing edge, inset 3 pt from the edge and from the safe areas |
| Colour | `secondaryLabel` at 60 % (est.) in light, the same token in dark (it adapts) |
| Length | proportional to viewport/content, minimum 36 pt (est.); shrinks while rubber-banding |
| When visible | from the start of a drag or programmatic scroll until 0.5 s (est.) after motion stops, then fades with `Motion.normal` |
| Not shown | on pagers that show page dots; on content shorter than the viewport |

### 3.11 Nested scroll views

- Different axes (horizontal carousel inside a vertical list): the axis is
  decided by the first 10 pt of movement; the inner view wins if the movement
  is within 30 deg (est.) of its axis, else the outer.
- Same axis nesting is not allowed in Kit layouts. A sheet containing a list:
  when the list is at its top and the finger moves down, the sheet moves
  (dismiss drag); otherwise the list scrolls (see 4.5).

---

## 4. Gestures

### 4.1 Recogniser thresholds

| Gesture | Threshold | Notes |
|---|---|---|
| Tap | movement <= 10 pt; any duration up to the long-press time if a long press is also attached | Release outside the pressed control's bounds + 10 pt cancels; moving back inside re-arms (press highlight follows) |
| Tap hit slop | controls get >= 44 x 44 pt hit areas; tiny glyph buttons extend their hit area by up to 8 pt each side (est.) | |
| Double tap | second tap within 300 ms (est.) and 30 pt (est.) | Only where needed (photo zoom): it delays single-tap actions on that element by the same interval |
| Long press | **500 ms** stationary, movement <= **10 pt** | Fires on time, while the finger is still down |
| Press-and-hold menus (context menus, home icons) | 500 ms; from 150 ms (est.) the pressed element starts shrinking towards 0.95 and lifting its shadow so the menu is hinted | On recognition: `impact(Medium)` and the menu blooms with `snappy` |
| Drag/pan slop (content) | 10 pt | |
| System edge gesture slop | 6 pt (`Theme.edge.dragThreshold`, current) | Edge strips already disambiguate intent |
| Bottom edge strip (home) | 24 pt (`Theme.edge.bottom`, current) | |
| Top edge strip (CC / NC) | status bar height, 44 pt | CC: x 55-100 %, NC: x 0-55 % (current) |
| Left edge back-swipe strip | 22 pt (current; est. for the reference's ~20 pt) | Plus content back swipe (4.4) |
| Horizontal vs vertical decision | dominant axis over the first slop distance | Ties go to vertical in vertical lists |

### 4.2 Arbitration

Priority from highest to lowest; a higher one that claims the touch cancels the
lower ones (they receive a cancel, not a release):

1. System edge gestures (home, CC, NC, unlock) from their strips:
   `EdgeSwipeArea` with `CanTakeOverFromAnything` and exclusive
   `ShellState.activeGesture` (current design, keep).
2. Inside an app: the left-edge back-swipe strip.
3. Row swipe actions, sliders, horizontal carousels/pagers, text selection
   handles, maps/canvases (anything that consumes horizontal drags).
4. Content back swipe (anywhere in the page, horizontal rightward drag; 4.4).
5. Vertical scrolling.
6. Taps and long presses on content.

Presses always reach content first (highlight after 100 ms in scroll
containers, 3.4); a gesture that wins later cancels them.

### 4.3 System edge gestures (shell)

**Home / app switcher / quick switch (bottom edge, `modules/appswitcher`).**

| Phase | Rule |
|---|---|
| Start | 6 pt from the bottom strip. The app window becomes a card that tracks the finger: lateral 1:1 (x 0.95), vertical with a soft curve, scale shrinking with distance (current poses keep) |
| Quick switch | if within the first 50 pt of travel the lateral movement exceeds 1.25 x vertical and 10 pt: horizontal card strip; release: projected (normal rate) beyond half a card width or |v| > 400 pt/s -> neighbour app (current, keep) |
| Pause -> switcher | when the finger has travelled >= 70 pt and **slows below 100 pt/s for 60 ms** (est.), the switcher reveals (cards fan in with `snappy`) and `impact(Light)` plays. The current implementation waits for 150 ms without 6 pt of movement, which is slower than the reference, which detects the sharp deceleration of a stopping finger (task A1) |
| Release (not paused) | v < -250 pt/s (moving down) -> back to the app; v > 250 pt/s up and travel > 40 pt -> home (window flies to its icon with `appClose`, velocity handed over); |v| <= 250 and travel >= 110 pt -> switcher; else back to the app (current, keep) |
| Release (paused) | moved back down > 60 pt or v < -250 -> app; v > 900 -> home; else switcher (current, keep) |
| Redirect | any time before settle, a new touch on the flying window catches it (springs stop, value kept) and the gesture continues |
| Launch interrupt | a bottom swipe during an app-launch zoom reverses into the home/switcher gesture from the current pose (no waiting for the launch to finish) |

**Control Center / Notification Center (top edge).**

| Rule | Value |
|---|---|
| Travel for progress 1 | 300 pt (CC, current); NC: screen height x 0.4 (est.) |
| Tracking | 1:1 progress; CC rubber-bands past fully open (d = 160 pt) |
| Release | open if `project(distance, v) > 0.5 x travel`; spring `snappy` with velocity handed over in progress/s |
| Close | swipe up anywhere on the panel's empty area or tap empty area; same projection rule in reverse |
| Haptic | none for open/close |

**Unlock (lock screen, bottom 80 pt).** Same projection rule over the lock
screen height x 0.4 (est.) of travel; `snappy`; no haptic on the swipe;
`notification(Error)` + horizontal shake (`bouncy`, amplitude 12 pt (est.)) on
a wrong passcode.

**Search pull-down on the home screen.** Vertical drag down on the icon grid:
progress over 260 pt (current). One `selection` tick when crossing 50 %
(current, keep). Release: open if progress > 0.2 and the fast-rate projection
> 0.5 (current, keep).

### 4.4 Navigation: push, pop and back swipe (Kit `NavigationStack`)

**Visual model.** Top page slides from the right edge (x = (1 - p) x width).
The page below moves left by `0.3 x width x p` (parallax) and is dimmed with
black at `0.10 x p` in light / `0.25 x p` in dark (est.). A 10 pt soft shadow
runs along the top page's leading edge. Nav-bar titles and the back button
cross-fade as part of the page content.

| Action | Rule |
|---|---|
| Push (tap) | `push` spring (0.42 s, zeta 1.0), p: 0 -> 1, initial velocity 0 |
| Pop (back button) | same spring, p: 1 -> 0 |
| Edge back swipe | starts in the 22 pt left strip after 6 pt (est.) of rightward movement; p = 1 - dx / width, 1:1 |
| Content back swipe | starts anywhere in the page content on a rightward horizontal drag of 10 pt whose angle is within 30 deg (est.) of horizontal, unless an element under the finger consumes horizontal drags (swipe actions, sliders, carousels, text selection, maps). Same tracking as the edge swipe. Not available on the root page. |
| Release decision | pop if `project(dx, vx, 0.998) > 0.5 x width`, **unless** vx < -100 pt/s (est., finger moving back left), which always cancels. Velocity from 2.4 (rest rule!). |
| Release animation | `push` spring to 0 or 1 with initial velocity `-vx / width` (progress/s). With |vx| > 1000 pt/s in the pop direction, zeta 0.9 (est.) is allowed for a slight settle. |
| Haptic | none (push, pop, back swipe) |
| Interruptions | (a) back swipe or back tap during a push: the push is *completed instantly* in state (the new page counts as shown) and turned into a pop from the current visual position, no jump; (b) a push during a pop finishes the pop instantly, then pushes; (c) repeated back taps pop repeatedly, each retargeting the running spring; (d) scrolling the new page works while the push is still settling |
| Page lifecycle | the popped page is destroyed on `settled`, not before |

### 4.5 Sheets (Kit `Sheet`)

| Rule | Value |
|---|---|
| Detents | `large` (top 10 pt below the safe-area top (est.)) and `medium` (half the screen height, est.); current Kit geometry keeps |
| Present (by tap) | from off-screen bottom, `smooth`-class spring: response 0.45 s (current), zeta **1.0** (current 0.92) |
| Drag on the grabber/header | 1:1 tracking; above the highest detent rubber band with d = 120 pt |
| Drag on content | if the sheet's list is at its top and the finger moves down, the sheet moves (the list does not bounce); if the finger then reverses up, the sheet moves back up to its detent and the list resumes scrolling in the same drag (est.) |
| Release | nearest stop (detents + dismissed) to `project(y, vy, 0.998)`; a downward fling > 1000 pt/s (est.) from the lowest detent always dismisses |
| Release spring | towards the stop with velocity handed over; dismissal with momentum uses `momentum` (0.45 s, zeta 0.80); detent changes use zeta 1.0 |
| Background | the presenting content dims (black 0.2 light / 0.4 dark, est.) and scales to 0.94 (est.) proportionally to sheet progress, only for the large detent |
| Haptic | **none** on present, detent change or dismiss |

### 4.6 Row swipe actions (Kit `SwipeActions`)

| Rule | Value |
|---|---|
| Start | horizontal drag of 10 pt within 30 deg of horizontal (beats content back swipe and vertical scroll) |
| Tracking | 1:1 towards the actions; the other direction rubber-bands with d = 80 pt |
| Snap open | release with `project(x, vx, 0.998)` beyond half the actions' width -> open to show all actions; else close. Spring `snappy` with velocity |
| Full swipe | when the row has moved more than **55 % of its width** (est.; current 62 %) the first action expands to fill the revealed area (`snappy`) and `impact(Light)` plays **at the crossing**; moving back under the threshold collapses it again (another `impact(Light)`); releasing beyond it performs the action (no extra haptic) |
| Close | tap anywhere else in the list, or start scrolling: all open rows close with `snappy` |
| Destructive full swipe | the row then collapses its height with `smooth` and the rows below move up with `smooth` |

### 4.7 Press feedback

| Element | Feedback |
|---|---|
| Buttons, tiles, list rows | highlight (opacity or fill) on press; scale 0.96 (est.) for tiles/large buttons with `snappy`; release restores with `snappy` |
| Delay | none for standalone controls; 100 ms (est.) inside scroll containers (3.4) |
| Cancel | dragging outside bounds + 10 pt removes the highlight; dragging back restores it |
| Haptic | none for ordinary buttons |

### 4.8 Multi-touch and cancellation

- Gestures are driven by the first touch point. Additional touches are ignored
  unless the recogniser is explicitly multi-touch (pinch zoom).
- A system cancel (another recogniser took over, incoming call overlay,
  screen lock, rotation, window destroyed) animates the driven value back to
  where it was before the gesture with zeta 1.0 and the tracked velocity set to
  0. It never commits the action.
- An `EdgeSwipeArea` that is canceled emits `canceled` (current) and owners
  must treat it like a release towards "closed".

---

## 5. Interruptibility and redirection (all transitions)

1. Every animated value is a spring that can be retargeted at any frame.
2. A touch on a moving surface catches it (value kept, velocity dropped,
   finger tracking starts from there).
3. A state change during a transition (e.g. `ccOpen = false` while it is
   opening) retargets the same spring; it does not restart from an end state.
4. Controls in a surface that is still settling are interactive as soon as the
   surface is visible (taps on Control Center tiles during its opening spring
   work).
5. Chained transitions (close folder then open app) start the second as soon
   as the first is perceptually done (`response` elapsed), overlapping its
   tail.
6. Nothing in the shell or Kit may use a blocking "busy" flag to drop taps
   during a transition; queue or merge instead (see 4.4 interruptions).

---

## 6. Haptics

### 6.1 Vocabulary

Three families, each with a fixed meaning (unchanged API:
`Haptics.selection() / impact(style) / notification(type)`, Kit mirrors as
`KitHaptics`):

| Family | Meaning | Examples |
|---|---|---|
| `selection` | a discrete value changed while the finger is on a control | picker/wheel detents, segmented control change, toggle flip, slider crossing a detent, page-dot scrub, search pull detent |
| `impact(Light/Medium/Heavy/Soft/Rigid)` | something physically snapped, landed or collided | menu bloom on long press (Medium), pull-to-refresh trigger (Light), swipe-action full-swipe threshold (Light), switcher reveal on pause (Light), slider hitting its end (Rigid), icon dropped into a folder (Medium), press-and-hold buttons on the lock screen activating (Heavy) |
| `notification(Success/Warning/Error)` | the outcome of a task the user started | wrong passcode (Error), passcode set/confirmed (Success), action that cannot be done (Warning) |

### 6.2 Waveforms (feedbackd `Haptic.Vibrate` patterns)

The FP4 motor cannot render pulses shorter than about 8 ms usefully (current
note in `haptics.cpp`, keep). Magnitude 0..1, durations in ms; "gap" is a
0-magnitude step.

| Event | Pattern | Change vs current |
|---|---|---|
| `selection` | 0.30 x 8 | keep |
| `impact-light` | 0.35 x 10 | keep |
| `impact-medium` | 0.60 x 14 | keep |
| `impact-heavy` | 1.00 x 20 | keep |
| `impact-soft` | 0.40 x 18 | keep |
| `impact-rigid` | 0.80 x 8 | keep |
| `notification-success` | 0.60 x 12, gap 70, 0.85 x 14 (two pulses, second stronger) | keep (second magnitude 0.8 ok) |
| `notification-warning` | 0.85 x 14, gap 90, 0.50 x 12 (two pulses, second weaker) | keep |
| `notification-error` | 0.75 x 12, gap 50, 0.75 x 12, gap 50, 1.00 x 18, gap 60, 0.50 x 10 (**four** pulses) (est. shape) | **change**: current pattern has three pulses; the reference error pattern is a series of four |
| `long-press` (legacy name) | alias of `impact-medium` | align |

All values are starting points to tune on the device; keep the relative order
(light < medium < heavy; success two-up, warning two-down, error four).

### 6.3 Event map (normative)

Shell (`modules/*`):

| Event | Haptic | Owner |
|---|---|---|
| Home gesture pause reveals the switcher | impact Light | appswitcher (current) |
| Quick switch commits to a neighbour app | selection | appswitcher (current) |
| Home / app open / app close / CC / NC open-close | none | |
| Long press on a home icon (menu blooms) | impact Medium | homescreen (current) |
| Enter edit mode (jiggle) from the menu or by dragging | impact Medium once | homescreen |
| Icon dropped into a folder / folder created | impact Medium | homescreen |
| Page-dot scrub, each page crossed | selection | homescreen (current) |
| Search pull crosses 50 % | selection | homescreen (current) |
| CC tile toggled | selection | controlcenter |
| CC module long-press expands | impact Medium | controlcenter (current) |
| CC slider reaches min/max | impact Rigid, once per arrival | controlcenter (current) |
| Volume/brightness key steps | selection per step; impact Rigid at 0 % and 100 % | osd (current) |
| Notification swiped away / cleared | none (est.) | notifications (currently Light/Medium: remove) |
| Notification group expand/collapse | none (est.) | notifications (currently selection/Light: remove) |
| Wrong passcode | notification Error + shake | lockscreen (current) |
| Unlock success | none | lockscreen (currently Success: remove (est.)) |
| Lock-screen press-and-hold buttons (torch, camera) activate | impact Heavy | lockscreen (current) |
| Power-off slider reaches the end | impact Medium | power |
| Incoming call answered / declined by slide | impact Medium at commit | services |
| Keyboard key press | none by default; optional `selection` per key when a future `sound.keyboardHaptics` setting is on (P2) | keyboard |

Apps (`apps/kit` components):

| Component | Haptic |
|---|---|
| `Toggle`, `ListRow { showSwitch }` | selection on flip (current) |
| `SegmentedControl` | selection on change (current) |
| `Slider` with detents | selection per detent; impact Rigid at ends (est.) |
| `Stepper` | selection per step; none when clamped (est.) |
| Wheel pickers | selection per item crossing, rate limited |
| `ContextMenu` | impact Medium when it blooms (current) |
| `PullToRefresh` | impact Light at the trigger (moved from release) |
| `SwipeActions` | impact Light at full-swipe threshold crossings; none on trigger (current: Medium on trigger) |
| `Sheet`, `Alert`, `ActionSheet` presentation, detent change | **none** (current: Light / Warning / Light / selection: remove) |
| `NavigationStack` back swipe | **none** (current: Light: remove) |
| App outcomes | apps call `notification()` for explicit results (save failed, passcode set) |

### 6.4 Rules

1. Play the haptic on the same frame as the visual event it confirms (threshold
   crossing, menu appearing), never on release unless release *is* the event.
2. **Rate limit:** `selection` events closer than 35 ms (est.) to the previous
   haptic are dropped; any `impact` within 50 ms (est.) of a previous `impact`
   of the same style is dropped. Notifications are never dropped and cancel a
   queued selection.
3. Respect `sound.haptics` (Settings > Sounds & Haptics, Accessibility): off =
   no haptics at all (current wiring through `LiveSettings`/`KitSettings`,
   keep).
4. Haptics are independent of reduce motion.
5. Mock mode records events (`lastEvent`, `eventCount`) and sends nothing
   (current, keep). Tests assert on recorded events.
6. Do not play haptics while the camera is recording video (est.: the motor
   is audible in recordings).

---

## 7. Accessibility

### 7.1 Reduce motion

Source of truth: `ShellState.reduceMotion` (shell) and `KitSettings.reduceMotion`
(apps), both live. The reference guidance: reduce automatic and repeated
animation (zooming, scaling, peripheral motion), tighten springs so they do
not bounce, keep gesture tracking direct, avoid animating depth (z) changes,
replace x/y/z slides with fades, avoid animating into and out of blur.

| Element | Normal | Reduce motion |
|---|---|---|
| Finger tracking (scroll, drag, edge gestures, sliders) | 1:1 | **unchanged** 1:1 |
| Scroll momentum and bounce | 3.2, 3.3 | unchanged (it continues the finger's motion) |
| Any spring | preset | `dampingFraction = max(1, preset)`; response unchanged |
| Navigation push/pop by tap | slide + parallax | cross-fade the two pages with `fade` (0.30 s, zeta 1): new page opacity 0 -> 1 above the old one, no x movement, no dim |
| Back swipe (finger) | slide | slide (finger-driven) with zeta 1.0 completion |
| Sheet present/dismiss by tap | slide up/down | fade in/out with `fade`; background dim fades; no background scale |
| Alerts, action sheets, context menus | scale + fade bloom | fade only |
| App launch (icon zoom) / close to icon | zoom | cross-fade between home and app (`fade`), no zoom, no wallpaper zoom |
| Folder open/close | zoom from icon | fade |
| Control Center / Notification Center by tap/key | slide/scale | fade (finger-driven opening still tracks) |
| Material blur ramps | blur radius animates with progress | blur appears at full radius, only its opacity fades |
| Wallpaper parallax/tilt, zoom on open | on | off |
| Home edit-mode jiggle | on | off; edit state shown by the delete badges only |
| Bouncy celebrations (OSD pop, success check bounce) | `bouncy` | `fade`, scale fixed at 1 |
| Durations for fades (`Motion.fast/normal/slow`) | as is | **as is** (not scaled down) |

**Not acceptable:** jumping instantly to the end state. Instant changes are as
jarring as motion; the reduced form is a short cross-fade.

**Tests:** today tests set `ShellState.reduceMotion = true` to make animations
instant. That conflates an accessibility preference with a test speed-up.
Introduce a separate test knob (`Session.instantAnimations`, env
`TESSERA_INSTANT_ANIMATIONS=1`, and the Kit equivalent) that makes springs
snap and durations 0; switch tests to it; then implement reduce motion as in
the table (task C1).

### 7.2 Other settings

| Setting | Effect on motion/haptics |
|---|---|
| `sound.haptics` off | no haptics (6.4) |
| Larger text / bold text | none on motion; thresholds stay in pt |
| Reduce transparency | Material shows its opaque fallback; animations of blur radius are skipped (opacity only) |
| Screen reader (future) | system gestures keep working; scroll-to-top also available as a screen-reader action on the status bar |

---

## 8. Dark mode

Motion, thresholds and haptics are identical in light and dark. Only
transition overlays differ:

| Overlay | Light | Dark |
|---|---|---|
| Push/pop dim on the page below | black 0.10 x p | black 0.25 x p (est.) |
| Push/pop leading-edge shadow | black 0.16 at the edge | black 0.50 (current) |
| Sheet background dim (large detent) | black 0.20 | black 0.40 (est.) |
| Scroll indicator | `secondaryLabel` token | same token (adapts) |

---

## 9. Edge cases

| Case | Required behaviour |
|---|---|
| Frame stall (> 64 ms) | springs advance by at most 64 ms per frame; scroll deceleration integrates the real elapsed time (closed form), so content does not lag behind after a stall |
| Content size changes during momentum (rows inserted above) | keep the visible anchor row fixed; deceleration continues from the adjusted offset |
| Content shrinks below the current offset | the bounds spring brings it back (`bounceBack`), no jump |
| Rotation mid-gesture | cancel the gesture (4.8) and lay out at the new size; springs retarget to the new rest positions |
| App window resized during a scroll | same as content size change |
| Velocity spikes from bad touch samples (> 3 x the previous sample speed and > 4000 pt/s) | drop that sample (est.) |
| Tap on a list while a pop is settling | the tap goes to the page that is visually on top under the finger (the page below once p < 0.5) (est.) |
| Pull-to-refresh plus large title | indicator sits below the large title, which moves down with the content (3.8) |
| Swipe-actions row while the list coasts | swipe is not possible until the list stops (the first touch stops it, 3.4) |
| Two system gestures at once | impossible: `ShellState.activeGesture` exclusivity (current) |
| Haptic storms (fast wheel spin) | rate limit 6.4 |
| Reduce motion toggled mid-transition | running springs finish with their current parameters; the next transition uses the new mode |

---

## 10. Current Tessera vs spec

Measured on trunk build `fcadad9` with `build/bin/tessera-shot` and
`apps/tools/app-shot.sh` (mock mode). Screenshots and probes were written to
`/tmp/spec-motion/` (not committed).

### 10.1 What exists and is good

- `SpringValue` (core) and `KitSpring` (kit): response/damping parameterised,
  frame-driven, sub-stepped, velocity-preserving retarget, catch by `snapTo`,
  tracked finger velocity with a 100 ms window, `advance()` for tests. Matches
  2.2 except reduce motion (10.5).
- `Motion` / `KitMotion`: presets (2.3), `project` (2.5, rate 0.998) and
  `rubberBand` (2.6, c = 0.55) are correct formulas.
- `EdgeSwipeArea`: own velocity estimate with an 80 ms rest rule; exclusive
  arbitration via `ShellState.activeGesture`. Probe: Control Center drag of
  115 pt held 300 ms then released -> stays closed; a 85 pt flick in 60 ms ->
  opens (both correct).
- App switcher: poses, quick switch, release decision table (4.3) and velocity
  hand-off to the window springs are in place.
- Home screen pager: tracked velocity with a 90 ms rest rule, rubber band at
  the ends, critically damped 0.36 s spring.
- Haptics: feedbackd patterns, `sound.haptics` setting honoured, mock
  recording.

### 10.2 Broken (observed by running)

1. **Kit back swipe always pops.** `kitgallery` -> Lists, then drag from
   x = 6 to x = 30 pt over 600 ms, hold still 400 ms, release: the page pops
   (`nav.depth` 2 -> 1). The same for 60, 120, 150 pt, with or without a hold.
   Expected: a short, resting drag cancels (projection 24 pt < 196 pt).
   Cause: `apps/kit/qml/NavigationStack.qml` decides with
   `DragHandler.centroid.velocity`, which is not updated while the finger
   rests and is inflated for synthesised input; `EdgeSwipeArea` documents and
   avoids exactly this. On a device the symptom is "resting before lifting
   still flings". `Sheet.qml` (detent/dismiss decision) and `SwipeActions.qml`
   (open/close decision) use the same velocity source and have the same flaw.
2. **Scroll momentum is capped and linear.** `kitgallery` -> Big list, a flick
   of 300 pt in 60 ms (about 5000 pt/s finger speed): content moves at
   2444 pt/s in the first 100 ms (Qt's default `maximumFlickVelocity` 2500),
   decelerates linearly (Qt default 1500 pt/s^2) and stops abruptly after
   about 1.6 s having coasted 1965 pt. Expected (3.2): starts at 5000 pt/s,
   covers about 1100 pt in the first 300 ms, about 2495 pt in total, with a
   soft exponential tail. Every Kit list and every shell list uses Qt defaults
   (only a few app-specific views set `flickDeceleration`).
3. **Overscroll is linear 50 % with no limit.** Settings root list pulled down
   200 pt -> content moves 92 pt; 400 pt -> 192 pt (screens
   `settings-overscroll*.png`). Expected (2.6, d = 807): 97 pt and 173 pt, and
   285 pt (not 400) at 800 pt.
4. **Large title stays pinned during pull-down.** In the same probe the
   "Settings" large title stays at the top while the search field and list
   move down, opening a 92-192 pt empty gap between them. Expected (3.8): the
   title moves down with the content and grows slightly.
   (`apps/kit/qml/Page.qml`: `largeTitleBox.y` uses `max(0, scrollOffset)`.)
5. **Pull to refresh does not hold and triggers late.** `kitgallery` -> Lists,
   pull 300 pt, release: the content springs straight back to rest, the
   spinner is squeezed into the gap between the large title and the first
   section header, partly overlapping the title area (`ptr-after.png`).
   Refresh and its haptic fire on release instead of at the threshold while
   pulling. Expected 3.9.
6. **No content-area back swipe.** A rightward drag starting at x = 40 pt
   (outside the 22 pt strip) does nothing (`nav.depth` stays 2). Expected 4.4.
7. **Reduce motion = instant jumps (apps) or nothing (shell springs).** By
   code: `KitSpring.animateTo` jumps to the target and `KitSpringBehavior`
   becomes a stiff spring when reduce motion is on, so pushes, sheets and
   alerts teleport; `SpringValue`/`SpringBehavior` ignore reduce motion, so
   shell panels keep sliding and bouncing; several shell modules special-case
   it by snapping (`HomeScreen`, `FolderView`, `ContextMenu`, `ConfirmDialog`,
   `PowerSheet`, `LowBatteryAlert`, `AppSwitcher`); `Motion.timeScale` turns
   durations into 1 %. Probe: opening Control Center with reduce motion on is
   frame-for-frame identical to off. Expected 7.1 (fades, no bounce, no
   instant jumps).

### 10.3 Wrong (exists but deviates)

| Item | Where | Current | Spec |
|---|---|---|---|
| Error haptic | `haptics.cpp`, `kithaptics.cpp` | 3 pulses | 4 pulses (6.2) |
| Haptics on presentation | Kit `Alert` (Warning), `ActionSheet` (Light), `Sheet` (Light on present, selection on detent) | play | none (6.3) |
| Back-swipe haptic | Kit `NavigationStack` | impact Light on pop | none |
| Swipe-action haptic | Kit `SwipeActions` | Medium on trigger (release) | Light at threshold crossings during the drag; none on trigger |
| Full-swipe threshold | Kit `SwipeActions` | 62 % of row width | 55 % (est.) |
| Notification haptics | `NotificationRow`, `NotificationGroup`, `NotificationCenter` | Light/Medium/selection on swipe, expand, clear | none (est.) |
| Unlock success haptic | `LockScreen` | notification Success | none (est.) |
| Sheet present spring | Kit `Sheet` | 0.45 / 0.92 | 0.45 / 1.0 by tap; `momentum` for flung dismissals |
| Alert spring | Kit `Alert` | 0.38 / 0.78 (visible bounce on a tap-initiated presentation) | 0.35 / 0.9 (est.), fade-only with reduce motion |
| Home-gesture pause detection | `AppSwitcher.qml` `pauseTimer` | 150 ms without 6 pt of movement | speed < 100 pt/s for 60 ms (est.) |
| Pager release rule | `HomeScreen.qml` | round(project(pos, v, 0.998)) | fast rate 0.99 + 250 pt/s velocity override (3.5) |
| Page scroll-to-top | Kit `Page.scrollToTop()` | instant jump | animated `smooth` spring (3.7) |
| Haptic rate limiting | `Haptics`, `KitHaptics` | none | 6.4 |
| Tracked velocity at release | `SpringValue`, `KitSpring` `animateTo()` without a velocity | uses the velocity computed at the last `snapTo`, however long ago (a finger that rested still flings) | apply the 80 ms rest rule when `animateTo` reads the tracked velocity (2.4) |
| Row press highlight in lists | Kit `ListRow` | immediate on press; flashes when a scroll starts | 100 ms delay in scroll containers (3.4) |

### 10.4 Missing

- Exponential scroll engine with rubber band and bounce hand-off (3.2-3.4) for
  Kit and shell lists.
- Status-bar tap scroll-to-top end to end (3.7).
- Repeated-flick acceleration (3.2).
- Scroll indicators (3.10).
- Snapping helper for wheels/carousels with selection ticks (3.6).
- `push`, `page`, `bounceBack`, `momentum`, `fade` presets (2.3).
- A test-only instant-animation switch separate from reduce motion (7.1).
- A shared velocity tracker type (2.4) used by every gesture.

### 10.5 Tooling notes for implementers

- `app-shot.sh` `drag` steps do not support `hold`; use
  `drag {release:false}`, `wait`, `release` instead. `tessera-shot` supports
  `hold`.
- Mid-animation captures on the software backend do not show items whose
  `layer.enabled` toggles during the animation (Control Center modules were
  invisible in mid-open frames on `--backend software`, visible on `xvfb`).
  Use `--backend xvfb` for in-flight frames, or assert numbers with `expect`.
- A failed `expect` prints the actual value: a convenient probe for
  `contentY`, `progress`, `depth`.

---

## 11. Implementation tasks

Each task is scoped to one module or app directory (AGENTS.md ownership).
`modules/core` and `shell/` tasks are for the architect/core owner; module
agents file a core-request and work around meanwhile. IDs are referenced from
section 10.

### P0: broken or core to feel

**K1. apps/kit: correct release velocity in NavigationStack, Sheet,
SwipeActions** (S)
- Replace `centroid.velocity` with the tracked velocity of the driving
  `KitSpring` (call `snapTo` on every move, then `animateTo(target)` without a
  velocity argument, or read `spring.velocity` before retargeting), and apply
  the 80 ms rest rule (2.4) at release. (`KitSpring` already drops samples
  older than 100 ms when computing its tracked velocity, but it only
  re-evaluates on `snapTo`; at release, return 0 if the newest sample is older
  than 80 ms.)
- Back-swipe decision per 4.4 (projection + cancel when moving back left).
- Acceptance: `tst_kitnavigation`: slow 60 pt edge drag, rest 300 ms, release
  -> depth stays 2; 80 pt flick in 60 ms -> depth 1; drag to 70 % and release
  while moving left at 300 pt/s -> stays. `tst_kitsheet` (or existing sheet
  test): drag sheet down 80 pt slowly, rest, release -> stays at its detent.
  app-shot probe: `[{"call":{"objectName":"open_lists","method":"clicked"}},{"wait":900},{"drag":{"from":[6,400],"to":[60,400],"ms":600,"release":false}},{"wait":400},{"release":[60,400]},{"wait":900},{"expect":{"objectName":"nav","property":"depth","value":2}}]`
  exits 0.

**K2. apps/kit: interim scroll tuning for every Kit list** (S)
- In `GroupedList` and `GroupedListView`: `maximumFlickVelocity: 5000` (est.),
  `flickDeceleration: 2500` (est.). Qt's model is linear (coast = v^2 / 2a), so
  it can only match the exponential coast at one speed; 2500 matches it at a
  typical 2500 pt/s flick (1250 vs 1247 pt) and overshoots it for faster ones
  until K7 replaces the model.
- Acceptance: kitgallery Big list, flick of about 2500 pt/s (150 pt in 60 ms):
  release velocity is not clamped below 2500 pt/s (`contentY` advances > 220 pt
  in the first 100 ms) and the total coast is within 15 % of 1247 pt.

**K3. apps/kit: Page large title follows the content on overscroll** (S)
- `largeTitleBox.y = navBarHeight - scrollOffset` for negative offsets, scale
  per 3.8, title collapse unchanged.
- Acceptance: test drags a Page's list down 200 pt (press, moves, no release)
  and asserts `largeTitle.y` grew by the same amount the first row moved
  (+/- 1 pt). Screens `apps/kitgallery/screens/kit-overscroll-title.png`.

**K4. apps/kit: PullToRefresh per 3.9** (M)
- Trigger at 80 pt during the drag with `impact(Light)`; hold a 60 pt inset
  while `refreshing`; animated release when `refreshing` turns false; progress
  fill; indicator below the large title.
- Acceptance: test: pull 120 pt (no release) -> `refresh()` emitted once and
  `KitHaptics.lastEvent == "impact-light"` before release; release -> after
  600 ms the first row is 60 +/- 2 pt below its rest position; set
  `refreshing = false` -> returns to rest; pull 60 pt and release -> no
  refresh. Screens `kit-ptr-pulling.png`, `kit-ptr-refreshing.png`
  (light/dark).

**C1. modules/core: reduce-motion semantics and a test instant switch** (M)
- Add `Session.instantAnimations` (env `TESSERA_INSTANT_ANIMATIONS=1`;
  settable from tests) that makes `SpringValue` snap and `Motion` durations 0.
- `Motion.timeScale` no longer depends on reduce motion; add
  `Motion.reducedPreset(p)` (zeta >= 1) and a `Motion.fade` preset; make
  `SpringValue` and `SpringBehavior` clamp zeta to >= 1 when
  `ShellState.reduceMotion`.
- Migrate core tests; document in `docs/CORE-CHANGELOG.md` that modules must
  switch their tests from `reduceMotion` to `instantAnimations` (each module
  then implements its 7.1 rows; see M-tasks).
- `SpringValue.animateTo()` without a velocity applies the 80 ms rest rule to
  its tracked velocity (2.4).
- Acceptance: `tst_springvalue`: `snapTo` a moving series, wait 120 ms,
  `animateTo(t)` -> initial velocity 0. With reduce motion a bouncy preset never
  overshoots (max value <= target + epsilon); with `instantAnimations` a
  spring reaches the target on the next `advance(0)`. All tests green.

**K5. apps/kit: reduce motion as cross-fades** (M)
- `KitSpring`: replace "jump to target" with zeta clamp; `NavigationStack`,
  `Sheet`, `Alert`, `ActionSheet`, `ContextMenu`: fade variants per 7.1; add a
  Kit test instant switch mirroring C1 and move Kit tests to it.
- Acceptance: test with reduce motion: push -> 100 ms later the new page has
  0 < opacity < 1 and x == 0; after 600 ms opacity 1. Sheet present: y at the
  detent immediately, opacity animating. Screens `kit-rm-push-mid.png`.

**K6. apps/kit: haptic conformance** (S)
- Remove presentation haptics (Sheet, Alert, ActionSheet, Sheet detents),
  remove the back-swipe haptic, SwipeActions threshold haptics (4.6, 55 %),
  error pattern to 4 pulses, rate limiting (6.4) in `KitHaptics`.
- Acceptance: tests assert `KitHaptics.eventCount` unchanged after presenting
  each overlay; swipe-action drag across 55 % and back produces exactly two
  `impact-light` events and none on release; 10 `selection()` calls 5 ms apart
  record 1-2 events.

**C2. modules/core: haptic pattern and rate limiting** (S)
- `notification-error` four pulses (6.2); rate limiting (6.4); `long-press`
  alias to medium.
- Acceptance: `tst_shellcore` Haptics: rate-limit cases as K6; pattern table
  unit-tested through a fake backend.

### P1

**K7. apps/kit: exponential scroll physics engine** (L)
- New C++ `KitScrollPhysics` (QML element) attached inside any
  `Flickable`/`ListView`/`GridView`: takes over input (sets
  `interactive: false`, owns a `DragHandler` with 10 pt slop), drives
  `contentX/Y` with 3.1-3.4: exponential decay (normal/fast rate), rubber band
  (2.6), bounce hand-off (3.3), catch-on-touch with no activation (3.4),
  repeated-flick acceleration, `advance()` for tests, `scrollTo(y, animated)`
  using `smooth`. Adopt in `GroupedList`/`GroupedListView`; document for app
  agents.
- Acceptance: `tst_kitscroll`: (a) release at 3000 pt/s, `advance` 5 s ->
  coast 1497 +/- 15 pt; (b) after 300 ms coast = 3000 x 0.499 x (1 - 0.998^300)
  +/- 2 %; (c) drag 400 pt past the top -> displayed overshoot 172.9 +/- 1 pt
  (d = 807); (d) flick into the bottom at 2000 pt/s -> max overshoot
  55-62 pt, settles inside bounds without a second overshoot; (e) touch during
  coast stops within one frame and a row under it does not fire `clicked`.
  Screens: `kit-bounce-top.png`.

**C3. modules/core: shell scroll physics twin + velocity tracker** (L)
- Same engine as K7 for shell lists (C++ in core, `ScrollPhysics`), plus a
  shared `VelocityTracker` used by `EdgeSwipeArea` and `SpringValue` (2.4).
- Acceptance: unit tests as K7 (a)-(e); `tst_edgeswipearea` unchanged and
  green. Follow-up adoption is per module (notifications, applibrary,
  controlcenter, setup: one S task each, P2).

**K8. apps/kit: content-area back swipe** (M)
- Per 4.4 and 4.2 arbitration; components that consume horizontal drags
  (`SwipeActions`, `Slider`, horizontal lists) block it.
- Acceptance: test: from x = 120 drag right 200 pt fast -> depth 1; same drag
  on a `SwipeActions` row -> row moves, depth stays; vertical drag -> scrolls
  only. Interruption test: tap back twice quickly on a depth-3 stack -> depth
  1 after settle.

**C4. modules/core: scroll-to-top request API** (M)
- `AppWindowModel.requestScrollToTop()` emits the session-bus signal for the
  foreground window's app id (3.7) and a QML signal for shell surfaces.
- Acceptance: `tst_shellcore`: with a fake bus connection the call emits one
  signal with the foreground app id; no foreground app -> no signal.

**S1. modules/statusbar: tap to scroll to top** (S; depends on C4)
- `TapHandler` over the bar (excluding the call pill) calls
  `AppWindowModel.requestScrollToTop()` when an app is in the foreground.
- Acceptance: `tst_statusbar`: tap at (200, 20) with a mock window
  foreground -> request recorded once; with no app -> none. tessera-shot:
  `[{"launch":"org.tessera.mock.notes"},{"wait":600},{"tap":[196,20]}]` exits 0
  with `--strict`.

**K9. apps/kit: AppWindow listens for scroll-to-top; animated
Page.scrollToTop()** (M; depends on C4 for end to end, can land first)
- Subscribe to the signal, route to the current page (or presented sheet)
  flickable, animate with `smooth` (3.7, long-distance jump rule).
- Acceptance: test scrolls a list 2000 pt, calls `scrollToTop()`; at 100 ms
  the offset is between start and top; after 1 s at rest at top with the large
  title expanded.

**A1. modules/appswitcher: speed-based pause detection** (S)
- Replace the 150 ms timer with the 4.3 rule (speed < 100 pt/s for 60 ms after
  >= 70 pt).
- Acceptance: tessera-shot with a window open: drag from (196, 848) to
  (196, 600) in 250 ms then `hold` 100 ms (`release:false`) -> `expect
  {"switcherProgress": 1}`; same drag without hold and release -> `expect
  {"switcherOpen": false}` and home.

**K10. apps/kit: Sheet and Alert motion conformance** (S)
- Present with zeta 1.0; `momentum` preset for flung dismissals; downward
  fling > 1000 pt/s dismisses; list-at-top hand-off to sheet drag (4.5); Alert
  spring 0.35 / 0.9.
- Acceptance: tests: present -> y never goes above the detent (no overshoot);
  fling from medium at 1500 pt/s -> dismissed; list scrolled to top then drag
  down -> sheet moves, list offset unchanged.

**K11. apps/kit: row highlight delay in scroll containers** (S)
- `ListRow` highlight after 100 ms or on release; cancelled when the parent
  flickable starts moving.
- Acceptance: test: press a row and move 30 pt vertically within 60 ms -> row
  `pressed` highlight never became visible; quick tap -> `clicked` fires once.

**C5. modules/core: new presets** (S)
- Add `push`, `page`, `bounceBack`, `momentum`, `fade` to `Motion` and the
  shared block (K-side mirror lands in the same change, `kit.token_sync`).
- Acceptance: `tst_core` checks values; `kit.token_sync` green.

**M1. modules/notifications: remove non-standard haptics** (S)
- Per 6.3 (swipe away, clear, expand/collapse).
- Acceptance: `tst_notifications`: swipe a notification away -> `Haptics.eventCount`
  unchanged.

**M2. modules/lockscreen: remove the unlock success haptic** (S)
- Acceptance: test unlock with the correct code -> no haptic; wrong code ->
  `notification-error`.

### P2

**H1. modules/homescreen: pager release rule and reduce-motion fades** (S)
- 3.5 decision (fast rate + 250 pt/s override); reduce-motion rows of 7.1 for
  folder open, context menu, jiggle; switch tests to the instant switch.
- Acceptance: test: drag 30 pt left in 80 ms and release -> page 1; drag 150
  pt slowly, rest, release -> page 0; with reduce motion opening a folder has
  0 < opacity < 1 at 100 ms and no scale change.

**A2. modules/appswitcher: reduce-motion cross-fade launch/close** (M)
- Replace the snap paths (`Motion.reduced` branches) with fades per 7.1.
- Acceptance: launch with reduce motion: at 100 ms the window opacity is
  between 0 and 1 and its scale is 1.

**CC1. modules/controlcenter: reduce motion** (S) - fade instead of
scale-in when opened by key/tap; finger-driven opening unchanged. Acceptance:
`tst_controlcenter` with reduce motion: modules scale stays 1 during opening.

**K12. apps/kit: scroll indicators** (M) - 3.10. Acceptance: test: scroll ->
indicator `opacity > 0`; 1 s after stop -> 0; content shorter than viewport ->
never visible. Screens `kit-scroll-indicator.png`.

**K13. apps/kit: snapping helper for wheels/carousels** (M) - 3.6 with
selection ticks and rate limiting; then app agents (calendar `WheelColumn`,
clock timers) adopt it (one S task per app, P2).
Acceptance: test: flick a 60-item wheel at 1500 pt/s -> rests exactly on an
item; `selection` count equals items crossed while under 25/s.

**K14. apps/kit: repeated-flick acceleration** (S) (if not done in K7).

**KB1. modules/keyboard: optional key haptics** (S) - `selection` per key
press when `sound.keyboardHaptics` is on (new key: needs a settings-app task
and `docs/SETTINGS-KEYS.md` entry by the core owner).

**N1..N4. modules/notifications, applibrary, controlcenter, setup: adopt the
core ScrollPhysics** (S each, after C3) - acceptance: their list probes
reproduce the K7 (c) rubber-band number within 2 pt.

---

## Appendix A: quick numeric reference

| Name | Value |
|---|---|
| Rubber-band constant | 0.55 |
| Deceleration rate normal / fast | 0.998 / 0.990 per ms |
| Velocity window / rest rule | 100 ms / 80 ms |
| Velocity cap / ignore below | 8000 / 20 pt/s (est.) |
| Content slop / system edge slop | 10 / 6 pt |
| Long press | 500 ms, 10 pt |
| Double-tap interval | 300 ms (est.) |
| Row highlight delay in scroll views | 100 ms (est.) |
| Bounce-back spring | 0.50 s, zeta 1.0 |
| Max bounce overshoot | 0.15 x viewport (est.) |
| Pager spring / velocity override | 0.35 s zeta 1.0 / 250 pt/s (est.) |
| Push/pop spring | 0.42 s, zeta 1.0 |
| Pull-to-refresh threshold / held inset | 80 / 60 pt (est.) |
| Scroll-to-top spring | 0.50 s, zeta 1.0 |
| Selection haptic min spacing | 35 ms (est.) |

## Appendix B: probe recipes

```sh
# Flick distance over time (kit lists)
apps/tools/app-shot.sh kitgallery /tmp/f.png --script '[{"call":{"objectName":"open_biglist","method":"clicked"}},{"wait":900},{"drag":{"from":[200,650],"to":[200,350],"ms":60}},{"wait":300},{"expect":{"objectName":"bigList","property":"contentY","value":-1}}]'
# -> prints the actual contentY (expect fails on purpose)

# Rubber band at the top of Settings (keep the finger down)
apps/tools/app-shot.sh settings /tmp/o.png --script '[{"drag":{"from":[200,200],"to":[200,600],"ms":1200,"release":false}},{"wait":100}]'

# Edge gesture hold vs flick (shell)
build/bin/tessera-shot --backend software --script '[{"drag":{"from":[330,5],"to":[330,120],"ms":400,"hold":300}},{"wait":600},{"expect":{"ccOpen":false}}]'
```
