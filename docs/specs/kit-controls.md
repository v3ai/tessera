# Kit controls, menus, alerts, sheets and pickers: functional spec

Status: clean-room specification, written for implementers of `apps/kit` (`Tessera.Kit`) and the apps
that use it. Implementers do not read the reference material; everything needed is here. Numbers
marked **(est.)** are engineering values chosen where the reference does not publish one; all other
numbers are observed or documented reference-platform facts, converted to points (pt).

Coordinates are Tessera app-window points: the window is 393 x 807 pt, starts below the status bar
and runs under the 21 pt home-indicator strip (`KitTheme.safeBottom`).

---

## 1. Overview and design intent

The toolkit layer is what people touch most: every app is built from these controls. The feel we
want is the current generation of the reference platform:

* **Direct.** Anything that moves under a finger follows it 1:1, with no lag and no easing curve.
  On release the motion continues with the finger's velocity (spring hand-off). Nothing that moves
  uses a fixed-duration linear or eased animation.
* **Anchored.** Transient UI (menus, action choices, date popovers, the share panel) grows out of
  the control that opened it and shrinks back into it. Only genuinely interrupting UI (alerts) sits
  in the middle of the screen.
* **Soft, concentric shapes.** Capsules for controls, rounded panels whose corner radius equals the
  inner element radius plus the padding between them.
* **Layered material.** Floating panels (menus, sheets below full height, alerts, popovers) are a
  translucent "Material": blurred backdrop plus tint on the GL renderer, an opaque tinted fallback on
  the software renderer. Controls' thumbs swell into a clear "lens" while pressed.
* **Physical feedback.** Detents, value steps and commits tick the haptic motor
  (`KitHaptics`) with the same vocabulary everywhere (section 2.4).
* **Forgiving.** 44 x 44 pt minimum hit areas, 10 pt movement hysteresis before a touch becomes a
  drag, cancel by sliding away, tap outside to dismiss non-destructive transient UI.

Scope of this document: buttons, toggle (switch), slider, stepper, segmented control, wheel picker,
date/time pickers (wheels, inline calendar, compact), button menus (pull-down / pop-up), context
menus with preview, alerts, action sheets, sheets (detents, grabber, interactive dismissal), share
sheet, progress and activity indicators. Lists, navigation, tab bars and search are covered by other
specs and are only referenced.

---

## 2. Shared foundations

### 2.1 Tokens to add to `KitTheme` (kit-only block, outside `@shared-tokens`)

| Token | Light | Dark | Notes |
|---|---|---|---|
| `controlFill` (unselected track, segmented background, stepper) | rgba(120,120,128,0.16) | rgba(120,120,128,0.32) | = existing `secondaryFill` |
| `thumbColor` (switch knob, slider thumb at rest) | #FFFFFF | #FFFFFF | |
| `segmentThumb` | #FFFFFF | #636366 | |
| `thumbShadow` | two layers: 0/3/8 pt blur rgba(0,0,0,0.15) and 0/3/1 rgba(0,0,0,0.06) | same, alpha x1.6 | y offset / blur |
| `panelShadow` (menus, popovers, alerts, floating sheets) | 0/12/40 rgba(0,0,0,0.18) | 0/12/40 rgba(0,0,0,0.45) | (est.) |
| `materialTint` (thick, menus/alerts/action panels) | rgba(250,250,252,0.78) | rgba(40,40,42,0.78) | (est.) GL |
| `materialFallback` (software renderer) | #F2F2F5 | #2C2C2E | opaque |
| `sheetMaterialTint` (sheet below large detent) | rgba(248,248,250,0.86) | rgba(28,28,30,0.86) | (est.) |
| `dimSheet` | rgba(0,0,0,0.20) | rgba(0,0,0,0.48) | (est.) |
| `dimAlert` | rgba(0,0,0,0.20) | rgba(0,0,0,0.48) | (est.) |
| `dimContextMenu` (on top of the blur) | rgba(0,0,0,0.08) | rgba(0,0,0,0.30) | (est.) |
| `grabber` | rgba(60,60,67,0.30) | rgba(235,235,245,0.30) | = `tertiaryLabel` |
| `minHit` | 44 | 44 | minimum touch target, pt |
| `hysteresis` | 10 | 10 | pt a touch must move before it is a drag |
| `panelRadius` | 22 (est.) | | menus, action panels, popover cards |
| `alertRadius` | 34 (est.) | | |
| `sheetRadius` | 32 (est.) | | floating sheet corners |
| `sheetRadiusLarge` | 12 | | top corners at the large detent |

Every component must read colors and metrics from tokens. Kit-only tokens live in `KitTheme`
below the shared block (ctest `kit.token_sync` is unaffected). If a token is also needed by the
shell, file it in `docs/core-requests/` (see task C-1).

### 2.2 Motion presets to add to `KitMotion` (kit-only)

All springs use `KitSpring` / `KitSpringBehavior` with `{response, dampingFraction}`. `response` is
the period of the undamped oscillation in seconds; `dampingFraction` 1.0 means no overshoot.
Rule from the reference design team: **a motion started by a tap uses no bounce; a motion that
continues a gesture with momentum may bounce** (about 0.8 damping).

| Preset | response | damping | Used for |
|---|---|---|---|
| `press` | 0.22 | 0.75 | press-in / press-out scale of buttons, rows, segments (est.) |
| `thumb` | 0.35 | 0.72 | switch knob travel, segmented thumb after a drag (est.) |
| `lens` | 0.30 | 0.65 | knob / thumb swelling into the lens on press, and back (est.) |
| `segment` | 0.38 | 0.85 | segmented thumb after a tap (est.) |
| `popIn` | 0.38 | 0.80 | menus, action panels, popovers growing from their anchor (est.) |
| `popOut` | 0.28 | 1.00 | the same collapsing back (est.) |
| `present` | 0.50 | 1.00 | sheet presented by a tap / programmatically (= `smooth`) |
| `sheetRelease` | 0.45 | 0.86 | sheet after a drag, with the finger's velocity (est.) |
| `alertIn` | 0.40 | 0.85 | alert card scale (est.) |
| `wheelSnap` | 0.30 | 1.00 | wheel settling on a row (est.) |
| `progress` | 0.40 | 1.00 | progress value changes (est.) |

Reduce motion (`KitMotion.reduced`): springs jump (KitSpring already does this). Additionally
scale and zoom effects are replaced by a 150 ms opacity cross-fade (`KitMotion.fast`): menus,
alerts, context-menu previews and anchored panels fade in place instead of growing from the anchor;
the lens swell is skipped (thumb only brightens); sheets still slide (sliding is not considered
vestibular-unsafe), but without overshoot.

Projection helper (already `KitMotion.project`): end position = position + velocity(pt/s) / 1000 x
d / (1 - d), with deceleration rate d = 0.998 per ms ("normal" scrolling) or d = 0.99 ("fast",
used to pick sheet detents and wheel rows: a light flick should not travel ten rows).

### 2.3 Press, disabled and hit-area rules

* Every interactive element shows a press state within one frame of touch-down (no delay unless it
  sits in a scrolling container, see below).
* A press is cancelled when the finger slides more than `hysteresis` (10 pt) outside the element's
  hit area **plus 70 pt** (est.) of slack, or when an ancestor Flickable takes the gesture. Sliding
  back inside re-arms the press (reference behaviour for buttons).
* Inside a Flickable, a press state is shown after 50 ms (est.) or immediately on release if the
  finger lifted earlier; if the list starts scrolling within that time no press is shown.
* Disabled: opacity 0.4 on the whole control (existing), no haptics, no press state; for
  text-only items the label uses `tertiaryLabel` instead of opacity.
* Hit area at least 44 x 44 pt, centred on the visual; neighbouring targets may not overlap (the
  closer centre wins).

### 2.4 Haptics vocabulary

| Event | Call |
|---|---|
| switch value changes (tap or drag) | `impact(Light)` |
| segmented selection changes; picker row crosses the selection band; slider passes a tick; stepper step; menu scrub highlight changes; date grid day picked | `selection()` |
| sheet settles on a different detent after a drag; slider hits min/max during a drag; wheel hits its end | `impact(Light)` |
| context menu commits (preview lifts) | `impact(Medium)` |
| button menu opens by press-and-drag | `impact(Light)` |
| an action is chosen in a menu / action sheet / alert | none (the visual change is enough) |
| an alert appears | none by default; `haptic: "warning" \| "error" \| "success"` property for apps |
| sheet refuses to dismiss (unsaved changes) | `notification(Warning)` |

Rate limit: `selection()` at most once per 35 ms (est.) per control; extra ticks are dropped, not
queued (a fast wheel spin must not buzz continuously).

### 2.5 Accessibility (applies to all components)

* Every control sets `Accessible.role`, `Accessible.name` (its label or the row title) and value
  (`Accessible.checked`, `Accessible.value` / description for sliders and pickers).
* Text uses `KitTheme` fonts, which follow `textScale` and `boldText`. Components must grow with
  text scale: rows and buttons have **minimum** heights, never fixed heights, and multi-line labels
  wrap instead of truncating where this spec says "wraps".
* Increase-contrast is not wired yet; leave a single `KitTheme.highContrast` hook (borders on
  thumbs, separators at 2x alpha) for later (P2).
* Reduce motion: section 2.2.
* Keyboard (hardware or on-screen Return/Escape): alerts and action panels trigger the preferred
  action on Return and the cancel action on Escape; menus close on Escape.

### 2.6 Dark mode

All colours come from the tokens above; components never test `KitTheme.dark` except through a
token. In dark mode panels get lighter than the page (elevated surfaces: `#2C2C2E` family) and
shadows get darker; dims are stronger (table 2.1).

---

## 3. Buttons (`KitButton`)

### 3.1 Styles

| Style | Background | Label | Use |
|---|---|---|---|
| `filled` (prominent) | tint (accent, or red when destructive) | white, semibold | the one primary action of a view |
| `tinted` | tint at 15 % alpha (light) / 22 % (dark) | tint | secondary emphasis |
| `gray` (bordered) | `controlFill` | tint (or label when `neutral`) | secondary actions, alert secondary |
| `plain` | none | tint | inline text actions, bar items |
| `glass` | Material capsule (blur + `materialTint`, hairline highlight at the top edge) | label colour | floating over content (camera, maps-like surfaces) |
| `prominentGlass` | Material tinted with tint at 80 % | white | floating primary |

Roles: `normal`, `primary` (filled + Return key), `cancel` (Escape key; never filled), `destructive`
(red tint; never `primary`).

### 3.2 Sizes

All shapes are **capsules** (radius = height / 2) unless `cornerStyle: "rounded"` (radius 10, est.).

| Size | Min height | Font | Horizontal padding | Icon size | Icon-label gap |
|---|---|---|---|---|---|
| `mini` | 28 (est.) | 13 / footnote, medium | 10 | 13 | 4 |
| `small` | 34 (est.) | 15 / subheadline, medium | 12 | 15 | 5 |
| `medium` (default) | 40 (est.) | 17 / body, semibold for filled | 16 | 17 | 6 |
| `large` | 50 | 17 / headline | 20 | 20 | 8 |

`large` buttons in a full-width layout span the readable width (window width minus 2 x 16, est.);
`implicitWidth` = content + padding, minimum 44. The visual may be smaller than 44 pt tall (mini,
small); the hit area is always padded to 44 x 44. Existing `compact: true` maps to `small`.

### 3.3 Interaction

* Touch-down: background and content scale to **0.96** (est.) with `press`; label/background
  opacity 0.75 for `plain`, `gray`, `tinted`; `filled` darkens the fill by mixing 15 % black
  (light) / 15 % white (dark) instead of fading.
* Release inside: `clicked()` fires on release, scale springs back to 1.0 with `press` (the small
  overshoot is the "bounce" the reference shows).
* Slide-out cancels (section 2.3); no click.
* Double taps count as two clicks (existing behaviour; keep).
* `busy: true`: the leading icon is replaced by a `Spinner` (size = icon size, colour = label
  colour), or, with no icon, the label is replaced by spinner + `busyText`; the button ignores
  input while busy; its width animates to the new content with `present`.
* `menu` (optional, a `Menu` object, section 9): tap opens the menu anchored to the button
  instead of emitting `clicked()`; with `menuOnLongPress: true` the tap emits `clicked()` and a
  0.35 s (est.) hold opens the menu.

### 3.4 Accessibility
`Accessible.role: Button`, name = text (or `accessibleName` for icon-only buttons; icon-only buttons
must set it). Disabled state exposed.

---

## 4. Toggle (switch)

### 4.1 Metrics (current-generation reference)

| Part | Value |
|---|---|
| Track | 64 x 28 pt, capsule (radius 14) |
| Knob at rest | 39 x 24 pt capsule (radius 12), inset 2 pt from the track |
| Knob travel | 64 - 39 - 4 = 21 pt |
| Knob, pressed (lens) | grows to 1.35x (est.) about its centre: ~53 x 32 pt, overhanging the track |
| Off track | `controlFill` (light rgba(120,120,128,0.16) — use `fill` 0.20 for contrast on white rows) |
| On track | `KitTheme.switchOn` (green) unless `tint` is set |
| Knob colour | `thumbColor`, `thumbShadow` |
| Hit area | full row height x (track + 8 pt each side) — at least 44 pt tall |

Note: the older 51 x 31 switch with a 27 pt round knob is acceptable only behind a
`KitTheme.classicSwitch` flag; default is the size above. Rows keep their 16 pt trailing inset.

### 4.2 States and animation

* **Tap** (press and release without moving 10 pt): the value flips **on release**. The knob
  travels with `thumb` (slight overshoot), the track colour cross-fades with the knob's position
  (colour = mix(off, on, knobProgress)), not with time.
* **Press**: on touch-down the knob swells into the lens (`lens` spring): scale 1.0 -> 1.35,
  fill goes from opaque `thumbColor` to 35 % white (est.) with a 1 pt inner highlight, so the
  track colour shows through; on the software renderer use 70 % white (no refraction).
* **Drag**: after 10 pt of horizontal movement (or immediately if the touch started on the knob)
  the knob follows the finger 1:1 inside its travel; beyond the ends it rubber-bands
  (`KitMotion.rubberBand(offset, 12)`). While moving, the lens stretches horizontally by
  `1 + min(0.20, |vx| / 4000)` and squashes vertically by the inverse square root (est.).
  The track colour follows knob progress continuously. Release: target = side the **projected**
  knob position (d = 0.99) lies on; animate there with `thumb` and the release velocity; the lens
  deflates with `lens`. Value changes (and `toggled()` fires) only if the side differs from the
  start.
* Programmatic `checked` change: knob animates with `present` (no bounce), no haptic, no signal.
* Vertical movement greater than horizontal before the 10 pt hysteresis: release the grab so the
  surrounding list scrolls; the switch returns to rest without toggling.

### 4.3 Haptics, accessibility

`impact(Light)` when the value actually changes. Role `CheckBox` (Qt has no switch role) with
`Accessible.checkable: true`; name from the row title. Tapping anywhere on a `ListRow` with
`showSwitch` toggles it (existing).

---

## 5. Slider

### 5.1 Metrics

| Part | Value |
|---|---|
| Track | height 6 pt (est.), capsule, full width minus the thumb's half-width at each end so the thumb never overhangs the control bounds |
| Minimum track (leading → thumb) | `tint` (accent default) |
| Maximum track | `fill` |
| Thumb at rest | 38 x 24 pt capsule (est.), `thumbColor` + `thumbShadow` |
| Thumb pressed (lens) | 1.5x (est.), translucent like the switch lens; track visible through it |
| Control height | 44 pt minimum (touch), track vertically centred |
| Thumb hit area | thumb + 12 pt horizontally each side, full control height |
| Min/max images (optional) | `minIcon` / `maxIcon`, 17 pt glyphs in `secondaryLabel`, 10 pt from the track ends |
| Tick marks (optional `ticks: N` or `stepSize`) | 4 pt (est.) dots, `tertiaryLabel`, centred on the track, drawn under the thumb; the minimum-track portion tints them white at 60 % |
| Neutral value (optional `neutralValue`) | fill runs from the neutral position to the thumb instead of from `from` |

### 5.2 Interaction

* Only the thumb hit area starts a drag. A touch on the track outside it does nothing
  (`jumpToTap: false`, default). With `jumpToTap: true` (Tessera option for media scrubbers) the
  thumb springs (`thumb`) to the touch point and the drag continues from there.
* Drag is **relative**: the offset between finger and thumb centre at touch-down is kept.
* Horizontal drags begin immediately when the touch starts on the thumb; inside a vertical
  Flickable a movement that is more vertical than horizontal over the first 10 pt hands the touch
  to the Flickable (the slider must not set `preventStealing` before that decision).
* Momentum: on release with |v| > 300 pt/s (est.) the thumb keeps moving with deceleration d =
  0.995 (est.) and stops at the projected value (clamped). At an end it compresses against the end
  (lens squashes to 0.85 width, then springs back with `lens`), no overshoot of the value.
* Stepped sliders: value snaps to the nearest step during the drag (thumb follows the finger
  visually but settles on the step with `thumb` when the finger stops for 80 ms or releases).
  `selection()` on every step change; release projects to the nearest step.
* Signals: `moved()` while the value changes by the user (continuous), `released()` once at the
  end, `valueModified()` = moved for continuous=false users. Programmatic value changes animate
  with `progress` and emit nothing.
* `impact(Light)` when a drag reaches `from` or `to` (once per arrival).

### 5.3 Accessibility
Role `Slider`; `Accessible.value`; increment/decrement actions move by `stepSize` or 10 % of the
range.

---

## 6. Stepper

### 6.1 Metrics

| Part | Value |
|---|---|
| Size | 94 x 32 pt |
| Shape | capsule (radius 16) (est. for the current generation; classic was 8) |
| Background | `controlFill` |
| Divider | 1 pt (hairline x2) x 18 pt, `separator`, centred |
| Glyphs | minus / plus, 16 pt box, stroke 2.4, `label`; at a limit `tertiaryLabel` |
| Segment hit area | each half, padded to 44 pt tall |
| Pressed segment | `pressedFill` over that half, clipped to the capsule |

### 6.2 Behaviour

* The value changes on **touch-down** (not release), one `step`.
* Autorepeat (`autorepeat: true` default): holding a segment repeats after **0.5 s** (est.), then
  every 0.1 s (est.); after 2.5 s of holding, every 0.05 s (est.). Each change ticks `selection()`
  (rate limit applies). Releasing or sliding out of the segment stops it.
* At a limit the segment shows the limit glyph colour and ignores presses (no press highlight);
  `wraps: true` wraps from `to` to `from` and back instead.
* `valueModified()` per user change; `editingFinished()` on release.
* Non-integer steps: `value`, `from`, `to`, `step` are `real` (existing API uses `int`; keep `int`
  aliases for compatibility or migrate all callers).

### 6.3 Accessibility
Expose as a `SpinBox` role with increase/decrease actions; value in `Accessible.description`.

---

## 7. Segmented control

### 7.1 Metrics

| Part | Value |
|---|---|
| Height | 32 pt (default), 36 pt `large` (est.) |
| Shape | capsule (current generation); `cornerStyle: "rounded"` gives radius 9 / thumb 7 (classic) |
| Background | `controlFill` (light rgba(118,118,128,0.12)) |
| Thumb | inset 2 pt on every side; `segmentThumb`; `thumbShadow` (light only; dark has no shadow) |
| Label | 13 pt; selected semibold, unselected medium, colour `label`; elides with an ellipsis at segment width - 12 |
| Icon segments | 17 pt glyph box |
| Dividers | 1 pt x 16 pt (est.), `separator`, between two unselected neighbours only; a divider next to the thumb fades out (opacity follows thumb distance over 0.5 segment) |
| Segment width | equal (default), or proportional to content (`apportionsByContent`) |
| Max segments | 5 recommended on a phone (no hard limit) |

### 7.2 Interaction

* Tap an unselected segment: on touch-down its label dims to 0.5 opacity (est.); on release
  inside, selection changes, thumb slides with `segment`, `selection()` haptic, `activated(i)`.
* Touch-down **on the selected segment**: the thumb shrinks to 0.95 (est.) with `press` (it is
  "picked up"). Dragging moves the thumb to whichever segment lies under the finger: it jumps
  segment-to-segment with `thumb` (it does not follow the finger continuously), `selection()` on each
  change. Release commits the segment under the finger (`activated` once, only if it differs from
  the start) and the thumb grows back to 1.0.
* Dragging from an unselected segment does **not** move the thumb; releasing over another
  segment selects that one (the press follows the finger) — reference behaviour.
* `momentary: true`: no thumb; the pressed segment highlights and `activated(i)` fires on release.
* Programmatic `currentIndex` change: thumb animates with `segment`, no haptic, no signal.
* Inside a `ListRow` the control must receive presses (today the row's MouseArea is on top; see
  tasks).

### 7.3 Accessibility
Each segment is a `RadioButton` with its label; the group has the control's name.

---

## 8. Wheel picker (`WheelPicker`) and its physics

One component, one or more columns ("components"), each a drum of rows. Used directly for arbitrary
lists and by the date/time pickers.

### 8.1 Geometry

| Part | Value |
|---|---|
| Picker height | 216 pt (default; any height works, rows per view scale with it) |
| Row pitch | 32 pt (est.) |
| Selection band | full picker width minus 2 x 8 pt (est.), 32 pt tall, centred; capsule-ish radius 10 (est.); `controlFill` (light rgba(118,118,128,0.12)) |
| Row text | 21 pt (est.) regular, `label` inside the band, `label` fading by angle outside (see below); numbers use tabular figures |
| Column gap | 0; columns are sized to their widest label + 24 pt, then the leftover width is shared; units ("hours", "min") are drawn as fixed labels 6 pt after the value column, vertically in the band, 17 pt regular |
| Alignment | numbers right-aligned in hour columns, left-aligned in minute columns, centred otherwise (locale aware) |

**Drum projection.** Each column is a cylinder of radius R = H / 2.1 (est.; H = picker height).
A row whose centre is `s` pt (scroll distance, along the cylinder surface) from the band centre has
angle a = s / R (radians). It is drawn at screen offset y = R * sin(a) from the band centre, with
vertical scale cos(a) (text squashes as it rotates away), opacity `max(0, cos(a))^1.5` (est.), and
is hidden when |a| > 90 degrees. Text inside the band is drawn at full size and full `label`
colour; text outside is clipped out of the band region and drawn at 0.9 scale (est.) — this
"magnifier" makes the selected row look slightly larger than its neighbours. A cheaper
approximation on the software renderer (scale and opacity only, no clipping) is acceptable.

### 8.2 Physics

* Touch-down stops any motion immediately (the drum "catches").
* Drag follows the finger 1:1 along the surface (no projection compensation: the finger's dy is
  the scroll distance).
* Release: v = finger velocity (pt/s, sampled over the last 50-100 ms), clamped to 6000 pt/s.
  Natural stop = `project(offset, v, 0.996)` (est.; between normal and fast); target = nearest row
  to the natural stop. The drum then decelerates and settles on the target with a spring
  (`wheelSnap`) seeded with the velocity, so it always lands exactly on a row with no visible
  stepping. A slow release (|v| < 50 pt/s) just springs to the nearest row.
* Ends (non-wrapping columns): beyond the first/last row the drum rubber-bands
  (`rubberBand(offset, H)`) and springs back with `wheelSnap`; `impact(Light)` once when an end is
  hit at speed (> 500 pt/s, est.).
* Wrapping columns (`wrap: true`, hours, minutes, days): unbounded; the model repeats.
  Implementation: a virtual index space; never a ListView with 400 copies of the model.
* Tap on a visible non-selected row: scroll that row into the band with `wheelSnap`, then select.
* Haptic: `selection()` each time a row centre crosses the band centre during motion (dragging
  or decelerating), rate-limited (2.4).
* Value reporting: `currentIndex` updates when a row crosses the band (live); `moved(index)` fires
  live; `settled(index)` fires once when motion stops. Apps that save on change should use
  `settled`.
* Disabled rows (`isEnabled(row)` callback; e.g. dates outside min/max): drawn in
  `tertiaryLabel`; if the drum settles on one it immediately springs to the nearest enabled row.
* Programmatic set: animate with `wheelSnap` over the shortest wrapped distance when visible;
  jump when not visible. No haptic.

### 8.3 Multi-column linkage
Columns are independent drums; a dependent column (days in month) updates its row count when a
parent column settles, keeping the selected day clamped (31 -> 30) with an animated move.

### 8.4 Accessibility
Each column is a `SpinBox`-like element: increment/decrement = next/previous row; value text is the
selected label.

---

## 9. Date and time pickers (`DatePicker`)

### 9.1 Modes and styles

| Mode | Columns / content |
|---|---|
| `date` | month, day, year (order from locale; e.g. day-month-year in many locales) |
| `time` | hour, minute, and an AM/PM column in 12-hour locales |
| `dateAndTime` | wheels: one combined "date" column (e.g. "Tue 21 Apr", "Today" for today) + hour + minute (+ AM/PM); inline/compact: calendar + time field |
| `countdown` | hours 0-23 with unit "hours", minutes 0-59 with unit "min"; minimum 1 min; wheels only |

| Style | Appearance |
|---|---|
| `wheels` | section 8 drums, 216 pt tall |
| `inline` | `date`/`dateAndTime`: the month calendar (9.2), plus a time row for `dateAndTime`. `time`: a compact time pill whose tap reveals wheels inline |
| `compact` | a pill button showing the value (9.3); tap opens the editor in an anchored popover card |
| `automatic` | `compact` for `date`/`dateAndTime` in rows, `wheels` for `time` and `countdown` |

Properties: `date` (JS Date), `minimumDate`, `maximumDate`, `minuteInterval` (divisor of 60 from 1
to 30; anything else falls back to 1), `use24h` (default from the locale; `KitSettings` may override
from settings), `locale`. Signals: `edited(date)` live, `committed(date)` when the user finishes
(wheels settle, popover closes, day tapped). Times are local wall-clock; no time zone UI.

### 9.2 Inline calendar

| Part | Value |
|---|---|
| Width | container width (rows inset 16 pt); 7 equal columns |
| Header row | 44 pt: "April 2025"-style month + year in 17 pt semibold, followed by a 14 pt accent chevron pointing right (rotates 90 degrees, pointing down, while the month/year wheels are open); trailing: previous / next chevrons (accent, 20 pt glyph, 44 pt targets, 8 pt apart) |
| Weekday row | 20 pt (est.), weekday abbreviations in 13 pt semibold uppercase `tertiaryLabel`; first weekday from locale |
| Day cells | 44 pt tall rows (est.), 6 rows max (rows with no days are not drawn; height animates with `present` when the month changes row count) |
| Day text | 20 pt regular, `label`; out-of-range days `tertiaryLabel` and not tappable |
| Today | text in accent colour (when not selected) |
| Selected day | circle 40 pt (est.) filled with accent at 12 % (light) / 25 % (dark); text accent, 24 pt (est.) semibold |
| Selected and today | circle filled solid accent, text white semibold |

Behaviour:
* Tap a day: selection moves (circle fades/scales in with `popIn` from 0.6), `selection()` haptic,
  `edited` + `committed`.
* Horizontal swipe on the grid pages months: the grid follows the finger 1:1 (paging scroller,
  adjacent month visible during the drag); release pages if |projected offset| > half width or
  |v| > 300 pt/s (est.), with `sheetRelease` spring. Chevrons page with `present`.
* Tap the month title: the grid cross-fades (150 ms) into a two-column month + year wheel (section
  8) of the same height; tap the title again to return. The chevron rotates with `segment`.
* `dateAndTime`: under the grid a separator and a 44 pt "Time" row with a time pill (9.3) on the
  trailing side.

### 9.3 Compact pill and popover

* Pill: min height 34 pt (est.), capsule (current generation; classic radius 6), horizontal padding
  12 pt, background `controlFill`, text 17 pt regular accent. `dateAndTime` shows two pills (date,
  time) 8 pt apart.
* Tap a date pill: an anchored popover card opens (section 10.4 geometry: below the pill if the
  card fits, else above), width min(window - 16, 360) pt (est.), radius `panelRadius`, Material,
  `panelShadow`, containing the inline calendar. The card grows from the pill (`popIn`, scale 0.2 ->
  1 about the pill's centre, opacity 0 -> 1 over the first 40 % of the motion). No dimming; a tap
  outside closes the card (`popOut`) and is swallowed. While open, the pill text turns `label`
  colour (est.) to show which value is being edited.
* Tap a time pill: the popover holds hour/minute(/AM-PM) wheels 216 pt tall. (A typed-entry mode with
  the number keyboard is P2.)
* Edits apply live (`edited`); `committed` when the card closes.

### 9.4 Inline time in a form row (common app pattern)
Row "Time" with a time pill trailing; tapping the pill expands the row downward to reveal 216 pt of
wheels inside the list section (height animates with `present`, rows below move down, the list
auto-scrolls to keep the wheels visible); tapping the pill again or another field collapses it.
The pill text is accent when collapsed and `label` while expanded (est.).

---

## 10. Menus (button menus: pull-down and pop-up)

A `Menu` is the data + presentation used by `KitButton.menu`, `NavButton.menu`, a `PopUpButton`
and by `ContextMenu` (section 11).

### 10.1 Content model

```
Menu {
  title: ""                       // optional, shown as a 13 pt secondary header
  elementSize: "large"            // "large" (list) | "medium" (3 top tiles with labels) | "small" (4 icon-only tiles)
  items: [ { text, subtitle, icon, destructive, disabled, checked, keepsOpen,
             children: [...] /* submenu */, inline: true /* section */, id } ]
}
```
A `{ inline: true, children }` element is a **section**: its children are listed in place,
separated from neighbours by a group separator. A non-inline element with `children` is a
**submenu** (row with a trailing chevron).

### 10.2 Layout

| Part | Value |
|---|---|
| Width | fits the widest row: min 180 pt, max 280 pt (est.), never wider than window - 2 x 8 |
| Row | min height 44 pt; padding 11 pt top/bottom (est.), 16 pt leading, 16 pt trailing |
| Text | 17 pt body, `label`; wraps up to 2 lines then elides (the reference supports multi-line rows) |
| Subtitle | 13 pt (est. 12-13) `secondaryLabel`, under the title |
| Icon | trailing, 20 pt box, centred vertically, `label` colour (red when destructive) |
| Checkmark | leading column 26 pt wide (est.); when any item in the menu is checkable all titles indent by it; check glyph 15 pt semibold `label` |
| Separator between rows | hairline, full width, `separator` |
| Group separator (between sections) | 8 pt band of `separator` colour at 50 % (est.) — reads as a thick gap |
| Title header | 13 pt `secondaryLabel`, 16 pt side padding, 8 pt top / 6 pt bottom (est.), hairline under it |
| Medium tiles row | 3 equal tiles, height 64 pt (est.): icon 20 pt above a 12 pt label |
| Small tiles row | 4 equal tiles, 44 pt tall, icon only |
| Panel | radius `panelRadius` (22, est.), Material, `panelShadow`; scrolls when taller than the window minus 2 x 16 pt (est.) |
| Destructive | text and icon `red` |
| Disabled | text and icon `tertiaryLabel`; not tappable (button menus show them; context menus hide them) |

### 10.3 Opening and choosing

* Tap a button with a menu: the menu opens on touch-**up**. With press-and-drag (finger moves 10
  pt or holds 0.3 s (est.) on the button) it opens immediately with `impact(Light)` and enters
  **scrub mode**: the row under the finger highlights (`pressedFill`), `selection()` on each change,
  release on a row chooses it, release outside keeps the menu open with no highlight.
* Tap a row: highlight on touch-down, choose on release. Choosing closes the menu (`popOut`) and
  then calls `triggered(item)` (callback order: close starts, then the action runs, so an action
  that opens an alert or sheet does not fight the menu's animation). `keepsOpen` items (toggles
  like "Show completed") update in place.
* Submenu row: tap (or scrub-dwell 0.4 s, est.) opens the submenu **on top of** the parent: it
  appears offset 8 pt down / 8 pt inward (est.), the parent dims to 60 % and scales to 0.97; a
  header row with a back chevron and the submenu title closes it. Only one level is supported.
* Dismiss: tap outside (the tap does not reach the content below), Escape, or the owning page
  being popped. No dimming of the page behind (button menus are light); context menus differ.
* Pop-up button: a button showing the current option's text + a small up/down chevron pair glyph
  (draw it; 12 pt); its menu marks the current option with a checkmark; choosing updates the button
  label (width animates with `present`).

### 10.4 Anchoring and animation

* Vertical: below the source with an 8 pt gap (est.) if the whole menu fits above
  `height - safeBottom - 8`; otherwise above with 8 pt gap; otherwise the side with more room,
  clamped to the window and scrolling.
* Horizontal: if the source centre is in the leading third of the window, align the menu's
  leading edge with the source's leading edge; trailing third: trailing edges; middle: centre on
  the source. Clamp to 8 pt (est.) window margins.
* When the menu opens **above** its source, the row order is reversed so the first item stays
  nearest the finger (reference guidance; `preserveOrder: true` opts out).
* Open: grows out of the source (transform origin = the menu corner nearest the source centre):
  scale 0.2 -> 1.0, opacity 0 -> 1 over the first 40 %, `popIn`. Rows do not animate separately.
* Close: shrinks back toward the source, `popOut`, opacity 1 -> 0 over the last 60 %.
* The source button shows its pressed state while its menu is open (est.).

### 10.5 Accessibility
Menu role `PopupMenu`, rows `MenuItem` (checked state for checkable rows), Escape closes, focus
moves to the first row on open (keyboard users).

---

## 11. Context menu with preview

Long-pressing content (a list row, a photo, a message bubble) lifts a preview of it out of the page
and shows a menu next to it, over a blurred page.

### 11.1 Timeline (touch held still)

| t (from touch-down) | What happens |
|---|---|
| 0 | normal press state of the source (row highlight) |
| 0.15 s (est.) | the source starts shrinking toward 0.97 scale (est.), following the hold progress (a "loading" squeeze) |
| 0.50 s (est.) | **commit**: `impact(Medium)`; the preview is created at the source's exact on-screen frame and lifts (see 11.2); the source is hidden (opacity 0) while the preview is out; background blur + dim fade in; menu grows out of the preview |
| release after commit | nothing is chosen; the menu stays open |

If the finger moves more than 10 pt before commit, or the surrounding list starts scrolling, the
interaction cancels and the source springs back to 1.0 (`press`). Current Tessera uses Qt's default
800 ms press-and-hold: too slow.

### 11.2 Preview

* Content: by default a live snapshot of the source item (ShaderEffectSource), clipped to a rounded
  rectangle with radius 13 pt (est.; use the source's own radius when it has one, e.g. a photo
  thumbnail, so the corners do not change shape during the lift). Apps may supply a `previewComponent`
  instead (e.g. a larger render of a note or a message thread), sized by its implicit size, max
  window width - 32 and 60 % (est.) of window height.
* Lift animation: from the source frame to the target frame (11.3) with `popIn`; scale passes
  through 1.03 (est.) as it lifts, shadow grows from none to `panelShadow`.
* Tap on the preview: `previewActivated()`; default action closes the menu and the app opens the
  item (preview fades into the pushed page; a full zoom transition is P2). Dragging the preview is
  P2.

### 11.3 Placement of preview and menu

1. Preferred: preview stays where the source is; menu below it (8-12 pt gap, est. 12) if it fits,
   else above it.
2. If neither fits, the preview slides (with the lift spring) toward the top (or bottom) of the
   window so that preview + gap + menu fit, keeping 16 pt (est.) margins.
3. If it still does not fit, the preview scales down (uniformly, min 0.5) and then the menu
   becomes scrollable.
4. Horizontal: menu aligns to the preview's leading edge when the preview centre is left of the
   window centre, trailing edge otherwise. The menu keeps its own width (10.2) even when the
   preview is narrower, and is clamped to 16 pt window margins.
5. Menu without preview (`preview: false`, e.g. on a blank area): menu at the touch point, as
   today (below if room, else above), still with the blurred background.

### 11.4 Menu, background, scrub

* Menu layout and rows: section 10.2 (context menus hide disabled items, never show a cancel row,
  destructive items go last).
* Background: blur of the window content (existing `Backdrop`, blur radius about 20-30 pt) plus
  `dimContextMenu`; the software renderer shows the dim only, stronger (existing fallback tint).
* **Scrub with the same finger**: after commit, moving the finger (without lifting) over the menu
  highlights the row under it (`selection()` per change); lifting on a row chooses it; lifting
  elsewhere leaves the menu open. This requires the long-press handler to keep the grab and
  forward positions to the menu.
* Dismiss: tap outside the preview and menu; the preview flies back to the source frame with
  `popOut`, the menu shrinks into the preview, blur fades out, the source re-appears when the
  preview lands. Choosing an item: menu and preview fade out together (`popOut`, opacity), the source
  re-appears, then `triggered(index)` fires.
* Only one context menu at a time; a new long press while one is open is ignored.

### 11.5 Accessibility
A long-press equivalent action (`Accessible.pressAction` alternative: "Show actions") on the
source item opens the menu without preview.

---

## 12. Alerts

### 12.1 Layout (current generation)

| Part | Value |
|---|---|
| Card width | 300 pt (est.; ~76 % of a 393 pt window); max height window - 2 x 32 |
| Card radius | `alertRadius` 34 pt (est.) |
| Card background | Material (`materialTint`) + `panelShadow`; software: `materialFallback` |
| Content padding | 22 pt leading/trailing (est.), 20 pt top (est.) |
| Title | 17 pt semibold, `label`, leading-aligned, wraps |
| Message | 15 pt regular (est.), `secondaryLabel`, leading-aligned, 6 pt below the title, wraps |
| Text field (optional, up to 2) | 40 pt tall (est.) capsule `controlFill`, 14 pt inner padding, 17 pt text, 12 pt below the message, 8 pt between fields |
| Buttons area | 18 pt (est.) below the text; side and bottom inset 14 pt (est.) so the button capsules are concentric with the card (34 = 24 + ~10) |
| Button | capsule, min height 48 pt (est.), 17 pt; `primary` = accent fill, white semibold text; others = `controlFill` with `label` text (medium weight); `destructive` = `controlFill` with red text |
| Button gap | 8 pt horizontally and vertically (est.) |

Arrangement rules:
* Exactly 2 buttons whose labels each fit in (card width - 2 x 14 - 8) / 2 - 2 x 12 pt on one line:
  side by side. `cancel` role on the leading side, `primary` on the trailing side.
* Otherwise (1 button, 3+ buttons, or a label that does not fit): stacked full width, `primary` at
  the top, `cancel` at the bottom, others in declared order between.
* Never truncate or overlap a button title: a stacked button's label wraps to a second line before
  eliding.
* If the content is taller than the max height, the text area scrolls; the buttons stay visible
  (if the buttons alone exceed half the max height they scroll with the text).

Classic layout (centred text, full-width hairline-separated buttons, 270 pt card, radius 14) may be
kept behind `style: "classic"` for compatibility; it must obey the same "never overlap" rule.

### 12.2 Behaviour

* Present: dim fades in (opacity follows the spring value), card scale 1.12 (est.) -> 1.0 and
  opacity 0 -> 1 with `alertIn`. Focus moves to the first text field (keyboard opens) if any.
* Dismiss: card and dim fade out over 200 ms (est.), no scale change; then `triggered(index)` /
  `cancelled()` (signals may fire at the start of the fade; the alert must not accept input while
  fading).
* The dim swallows touches; a tap outside does **not** dismiss an alert.
* Return: triggers `primary` (only if no text field is empty when `requiresText: true`); Escape
  triggers `cancel` if present.
* Buttons: highlight on touch-down (`pressedFill` over the capsule, or darken the primary fill),
  trigger on release inside; slide-out cancels (2.3). Sliding from one button to another moves the
  highlight (reference behaviour): release triggers the button under the finger.
* Only one alert at a time per window; presenting a second queues it (P1) and logs a warning.
* No haptic unless `haptic` is set (2.4).
* Keyboard: the window shrinks when the on-screen keyboard opens; the card re-centres in the
  remaining height with `present`.

### 12.3 Accessibility
Role `AlertMessage`; name = title, description = message; buttons in order; Escape = cancel.

---

## 13. Action sheets (confirmation choices)

Used to confirm or choose among consequences of an action the person just took (discard a draft,
delete, sign out). Unlike menus, they impose friction: the choices appear away from the finger when
there is no source, and destructive choices must be confirmed here rather than in a menu.

### 13.1 Two presentations

**Anchored** (`present(sourceItem)`; default when a source is given):
* A floating panel, radius `panelRadius` (est. 22-28; use 26 here, est.), Material, `panelShadow`,
  padding 10 pt (est.), containing stacked capsule buttons 44 pt min height (est.) with 8 pt gaps,
  17 pt text, `controlFill` background, `label` text (destructive: red text).
* Width: widest label + 2 x 24 pt, min 220 pt (est.), max window - 32.
* Optional title/message on top of the buttons: 13 pt semibold / 13 pt regular `secondaryLabel`,
  centred, 8 pt bottom padding.
* Placement and growth: exactly like a menu (10.4), growing out of the source.
* **No Cancel button**: tapping outside cancels (`cancelled()`). A `cancel` action passed by the
  app is dropped from the list (but still emitted on tap-outside).

**Bottom** (`present()` with no source):
* Panel attached above the bottom safe area: x = 8 pt, width = window - 16 (est.), bottom =
  window - safeBottom - 8; same button style, buttons full panel width.
* The `cancel` action (always present; default text "Cancel") is a separate capsule below the
  panel with an 8 pt gap, semibold text.
* Slides up from below the window with `present` (no bounce); dim `dimSheet` fades with it.
  Dismiss slides down with `popOut`.
* Tap on the dim = cancel.

### 13.2 Ordering and overflow
* Destructive actions first (top), then others in declared order; cancel last / separate.
* When the buttons exceed the available height (window - 2 x 16 - title), the button list scrolls
  inside the panel; the title stays fixed at the top and the separate Cancel stays fixed.
  Present scrolled to the top. (Today the panel runs off the top of the window.)

### 13.3 Behaviour
Highlight on touch-down, trigger on release, slide between buttons moves the highlight. Choosing:
close animation starts, then `triggered(index)` (index into the app's `actions` array, regardless
of display order). Escape = cancel.

---

## 14. Sheets

### 14.1 Detents

| Detent | Sheet top (window coordinates) |
|---|---|
| `large` | `largeInset` = 10 pt (est.; window already starts below the status bar) |
| `medium` | top at 50 % of the large sheet height: y = largeInset + (H - largeInset) x 0.5 |
| `fit` | the content's implicit height + header, capped at large (needed by Settings for keyboard forms) |
| custom fraction / pixel height | `{ name, fraction }` or `{ name, height }` (resolver function, re-evaluated when the window size changes) |

* `detents` default `["large"]` (reference default); apps pass `["medium", "large"]` for resizable
  sheets. Present at the smallest detent unless `present(detent)` names one.
* `largestUndimmedDetent`: detents up to and including this one do not dim and leave the page
  interactive (non-modal sheet). Default none (all dim). The dim fades in as the sheet crosses from
  the undimmed detent to the next one (opacity interpolated by position).
* `selectedDetent` readable/writable; changing it animates with `present`.

### 14.2 Appearance by height (current generation)

| Sheet position | Shape |
|---|---|
| below `large` (medium, fit, custom) | **floating**: inset 8 pt (est.) from the window's left, right and bottom; all four corners `sheetRadius` (32, est.); background `sheetMaterialTint` over a blur on GL (opaque `secondaryBackground`-like fallback on software); `panelShadow` |
| at `large` | **edge-attached**: full width, bottom flush with the window bottom, top corners `sheetRadiusLarge` (12), opaque `groupedBackground` / `background`; no shadow |
| between | inset, radius, translucency and shadow interpolate linearly with the position between the two nearest detents (the panel "settles in" as it grows, reference: it gets more opaque and slightly bigger as focus deepens) |

**Page recession at large**: while the sheet moves from the next-lower detent (or from hidden if
large is the only detent) to large, the window content behind (the `AppWindow.contentRoot`) scales
to (W - 2 x 12) / W (est. ~0.94), moves down by 6 pt (est.), gets top corner radius 12 and the dim.
It is restored as the sheet leaves large. A second sheet on top of a large sheet makes the first
sheet recede the same way (stacking); at most 2 levels are shown.

### 14.3 Header and grabber

* Grabber (`showGrabber`, default true when there is more than one detent): 36 x 5 pt capsule,
  `grabber` colour, centred, 5 pt from the sheet top. Hit area 44 x 24 pt (est.) around it. **Tap**
  cycles to the next larger detent, wrapping from largest to smallest (`present` spring, haptic
  `impact(Light)`).
* Header bar (`title`, `leading`, `trailing`): 56 pt tall (est.) including the grabber zone. Title 17
  pt semibold centred; `leading` and `trailing` slots vertically centred **on the same centre line as
  the title** (today the title sits about 3 pt higher than Cancel/Done). Cancel leading, Done
  trailing (bold); per reference guidance never Cancel + Done + Back together.
* Current-generation close affordance: `closeButton: true` puts a 44 pt circular `controlFill`
  button with an X glyph at 16 pt from the top-leading corner (instead of a text Cancel).

### 14.4 Interactive movement and dismissal

* **Drag anywhere on the sheet** moves it, not only the header:
  * Header/grabber/empty areas: vertical drag after 10 pt hysteresis moves the sheet 1:1.
  * Scrollable content (a Flickable inside the sheet, auto-detected like `Page.flickable` or set
    with `scrollView`): if the sheet is **below its largest detent** and the drag is upward, the sheet
    moves up first; once at the largest detent the content scrolls (`scrollExpands: true`, default).
    If the content is **scrolled to the top** and the drag is downward, the sheet moves down; if the
    content is scrolled down, the content scrolls back to the top first and then, in the same drag,
    the sheet starts moving (hand-off without lifting).
* Above the largest detent the sheet rubber-bands (`rubberBand(overshoot, 120)`, existing).
* Release: projected position (velocity, d = 0.99) is compared with all detents and with "hidden"
  (y = H). Nearest wins. Dismiss also wins if the downward velocity exceeds 1200 pt/s (est.) and
  the sheet is at or below its smallest detent. Animate with `sheetRelease` seeded with the release
  velocity. `impact(Light)` when it settles on a detent different from where the drag began.
* Below the smallest detent during a drag the sheet follows the finger 1:1 (no resistance) and the
  dim fades proportionally.
* Tap on the dim (only where dimmed): dismiss with `present`-family spring (no bounce).
* `dismissible: false` (unsaved changes, reference "modal in presentation"): a downward drag below
  the smallest detent moves with strong resistance (`rubberBand(offset, 60)`), on release the sheet
  springs back and `dismissAttempted()` is emitted, and `notification(Warning)`; dim taps also emit
  `dismissAttempted()`. Apps answer with an action sheet (Discard changes / Keep editing).
* Programmatic `dismiss()` and `present()` use `present` (no bounce).
* `dismissed()` fires when the dismissal starts (as today) and `closed()` when the sheet is fully
  off-screen (apps reset content on `closed`).

### 14.5 Keyboard
The compositor shrinks the window when the keyboard opens. A presented sheet must keep its
**detent name**, recompute positions for the new height, and — if a text input inside it has
focus and the sheet is below large — move to `large` (or to `fit` when `fit` is one of the detents);
when the keyboard closes it returns to the detent it had before (reference: medium sheets grow
for the keyboard and collapse back).

### 14.6 Accessibility
Sheet root has role `Dialog` (modal) or `Pane` (non-modal) with the title as name; the grabber is a
`Button` named "Resize sheet" whose press cycles detents; Escape dismisses when `dismissible`.

---

## 15. Share sheet (`ShareSheet`)

A sheet (section 14) with detents `["medium", "large"]`, floating at medium, built from:

| Region | Layout |
|---|---|
| Header | 16 pt padding; leading thumbnail 56 pt (est.) square, radius 12 (an app-provided image, or a document glyph on `controlFill`); title 17 pt semibold, subtitle 13 pt `secondaryLabel` (URL host, file type and size, "3 photos"); trailing close button (30 pt circle `controlFill`, X glyph, 44 pt target) |
| Separator | hairline, inset 16 pt |
| People row (optional) | horizontal strip of recent contacts: 60 pt avatars (est.), name 12 pt two lines centred under it, item pitch 84 pt (est.), 16 pt leading inset; the last item is cut by the right edge to show that the strip scrolls |
| Separator | |
| Targets row | horizontal strip of app targets: 60 pt app icons (radius 13.5, the app's icon), label 12 pt two lines, same pitch |
| Separator | |
| Actions row | horizontal strip of circular action buttons: 60 pt `controlFill` circles with a 24 pt glyph, label 12 pt two lines (Copy, Send to device, Save to Files, Print...), plus a final "More" (ellipsis) that expands the sheet to large |
| Actions list (visible at large) | inset grouped list of all actions: 44 pt rows, title leading, glyph trailing |

Behaviour:
* Opens from a Share button (anchored zoom is P2; slides up as a normal sheet).
* Horizontal strips scroll with normal deceleration; vertical drags move the sheet (14.4).
* Tapping a target or action: `shared(targetId)`; the sheet dismisses first unless the target
  presents its own UI inside the sheet (P2: compose views pushed inside the sheet).
* Targets come from a provider: in mock mode a fixed list (Messages, Notes, Files, Send to device,
  Copy); on the device, apps that declare a share capability in their `.desktop` file
  (`X-Tessera-Share=text;url;image`, proposed) — needs a core-request for discovery
  and launching with a payload (task S-1).
* Strings: "Send to device" (never a trademarked name).

---

## 16. Progress and activity indicators

### 16.1 Activity indicator (`Spinner`)

| Size | Box | Spokes | Spoke length | Spoke width | Inner radius |
|---|---|---|---|---|---|
| `medium` (default) | 20 pt | 8 | 5.5 pt (est.) | 2.5 pt (est.) | 4.5 pt (est.) |
| `large` | 37 pt | 8 | 10 pt (est.) | 4.5 pt (est.) | 8.5 pt (est.) |

* Spokes are round-capped lines radiating from the centre, colour `secondaryLabel` (or `color`).
* Animation: **discrete** — the bright "head" advances one spoke per step, 8 steps per revolution,
  1.0 s per revolution (est.); spoke opacity falls linearly from 1.0 at the head to 0.25 (est.) at
  the spoke behind it going backwards. No smooth rotation.
* `running: false` with `hidesWhenStopped` (default true): fades out over 150 ms; when running is set
  it fades in over 150 ms (est.).
* Reduce motion: keep stepping (it conveys state) but at half speed (est.).

### 16.2 Progress bar (`ProgressBar`, new)

* Track height 4 pt (est.), capsule, `fill`; progress fill `tint` (accent), capsule ends, leading to
  trailing (mirrored in RTL).
* `progress` 0..1; changes animate with `progress` spring when `animated` (default true);
  decreasing progress jumps (est., avoids "running backwards").
* Width: container; minimum visible fill = track height (a capsule nub) once progress > 0.
* Optional `label` above (13 pt `secondaryLabel`) and trailing value ("3 of 12").

### 16.3 Circular progress (`ProgressRing`, new)

* Sizes 20 / 28 / 44 pt (est.); ring stroke = max(2.5, size / 10); track `fill`, progress `tint`,
  round caps, starts at 12 o'clock, clockwise.
* Optional centre stop square (size / 4, radius 1.5) for cancellable downloads; tap = `cancelled()`.
* Indeterminate phase (before the total is known): show the `Spinner` of the same size; switch to
  the ring (cross-fade 150 ms) when `progress` becomes known; never switch from a ring to a bar.

### 16.4 Pull to refresh
Owned by the lists spec; it must use the `Spinner` above (medium) so spinners look the same everywhere.

---

## 17. Popovers on a phone

The compact phone width adapts popovers to sheets, except: menus (section 10), date/time
compact editors (9.3) and anchored action panels (13.1), which keep the anchored card. A generic
`Popover` Kit component is therefore just "anchored card": geometry and animation of 10.4, radius
`panelRadius`, Material, no dim, tap outside closes. It is the shared base for the three.

---

## 18. Current Tessera vs spec

Observed on trunk `fcadad9` with the prebuilt `tessera-app-kitgallery` (`apps/tools/app-shot.sh`,
`TESSERA_MOCK=1`, software renderer unless noted; screenshots were written to
`/tmp/spec-kit-controls/` and are reproducible with the scripts quoted below). Gallery coordinates:
Controls page after `{"call":{"objectName":"gallery","method":"go","args":["controls"]}}`,
Presentation page after `go("presentation")`.

### 18.1 Broken when run (observed vs expected)

| # | Component / file | Repro | Observed | Expected (section) |
|---|---|---|---|---|
| B1 | `Alert.qml` (two-button row) | set `alert.actions` to `[{"text":"Delete Every Photo Forever","destructive":true},{"text":"Keep Them All","bold":true}]`, `present()` | the two titles are drawn on top of each other and run outside the card ("e Every Photo ForKeep Them All"); no elision, no fallback | titles that do not fit side by side stack vertically; never overlap (12.1) |
| B2 | `ActionSheet.qml` | set 13 actions, `present()` | the panel grows past the top of the window: the title, message and first action are off-screen and unreachable; no scrolling | max height and an internal scroll view (13.2) |
| B3 | `Stepper.qml` | `{"longpress":[338,580],"ms":1500}` on "+" | value unchanged (2): the MouseArea's press-and-hold suppresses `clicked`, so holding does nothing at all | change on touch-down, autorepeat after 0.5 s (6.2) |
| B4 | `Slider.qml` | `{"tap":[300,384]}` (track, 130 pt right of the thumb) | value jumps 40 -> 84.4; every press re-centres the thumb under the finger (absolute positioning) | only the thumb starts a drag; drag is relative (5.2) |
| B5 | `SegmentedControl.qml` | drag from the selected "Week" (156,270) to "Year" (318,270) | `currentIndex` stays 1: release outside the pressed segment's MouseArea is ignored, the thumb cannot be dragged | thumb follows the finger segment by segment, release selects 3 (7.2) |
| B6 | `Sheet.qml` | open at medium, drag the list content from (200,520) to (200,780) | sheet stays presented; the list just overscrolls | content at top + downward drag moves/dismisses the sheet (14.4) |
| B7 | `Sheet.qml` | open at medium, drag content up from (200,700) to (200,450) | detent stays `medium`; only the 56 pt header strip can resize the sheet | upward drag on content expands to large first (14.4) |
| B8 | `Sheet.qml` header | `sheet.png` | the title is about 3 pt higher than the Cancel/Done labels (title `y: 20`, slots `y: 12` with 40 pt NavButtons) | one shared centre line (14.3) |
| B9 | `ContextMenu.qml` + `ListRow.qml` | long-press the "Context menu" row | the menu opens after Qt's default 800 ms hold, covers the row, shows no preview of the pressed item; one-line labels truncate ("Forward this conversa..."); a 15-row menu fills 690 pt and anything longer is clipped (no scrolling); the finger that long-pressed cannot slide onto an item | 0.5 s commit with squeeze, lifted preview, menu beside it, wrapping rows, scroll, scrub-to-select (11) |
| B10 | `ListRow.qml` | a `SegmentedControl` (or other control) in `trailingContent` | never receives presses unless the row sets `selectable: false` (the row's full-size MouseArea is declared after the trailing content; reported in `docs/core-requests/kit-weather.md` item 8) | trailing controls get their own presses (7.2) |
| B11 | app-local pickers | `apps/clock/qml/WheelPicker.qml`, `apps/calendar/qml/WheelColumn.qml` + `DateTimeWheels.qml`, `apps/reminders/qml/TimePicker.qml` (steppers) + `CalendarPicker.qml` | three different wheel/picker implementations: ListView with 400 (clock) or 80 (calendar) copies of the model, `SnapToItem` stepping instead of a projected spring, different row heights (40 / 36 pt), fonts and band styles; reminders uses steppers for time | one Kit `WheelPicker` / `DatePicker` (8, 9); requested in `kit-calendar.md`, `kit-reminders.md` |
| B12 | `Alert.qml` | any `present()` | plays `notification(Warning)` on every alert, including harmless confirmations | no haptic by default (2.4, 12.2) |

### 18.2 What exists and how it compares

| Component | Exists | Differences from the spec |
|---|---|---|
| `KitButton` | filled / tinted / plain, `compact`, destructive, icon | rounded-rect 14 pt radius, not capsule; only two heights (50 / 32); press = opacity 0.6 only (no scale); no `gray`, `glass` styles, no `busy`, no `menu`, no role/Return handling; no 44 pt hit padding for compact (3) |
| `Toggle` | 51 x 31, knob 27, drag, knob widens on press, spring | classic metrics; knob has a hairline border but no shadow (looks flat in light mode); no lens, no stretch; colour cross-fades by time (150 ms) not by knob position; drag threshold 4 pt (spec 10); haptic `selection()` instead of `impact(Light)`; no vertical-scroll hand-off (4) |
| `Slider` | continuous / stepped, haptic per step, thumb scale 1.08 | B4; 4 pt track, 28 pt round thumb with border only (no shadow); no momentum, no lens, no ticks drawn, no neutral value, no min/max icons; `preventStealing: true` from touch-down blocks list scrolling started on a slider; no `released()` (5) |
| `Stepper` | 94 x 32, limits dim the glyph, haptic | B3; value changes on release; radius 8 (fine for classic); int only; no autorepeat / wraps (6) |
| `SegmentedControl` | sliding thumb, haptic, 32 pt, radius 9/7 | B5, B10; thumb has a hairline border but no shadow; no dividers; unselected weight Medium (ok), no press dimming, no momentary mode, no icons, no content-proportional widths (7) |
| Wheel / date / time pickers | none in Kit | B11 (8, 9) |
| Button menus | none (README "Open gaps": menus anchored to bar buttons not built) | (10) |
| `ContextMenu` | blurred backdrop on GL / dim on software, items with icon + destructive, flips above near the bottom, per-call rows | B9; no sections/separators groups, no title, no checkmarks, no submenus, no disabled-hiding, 250 pt fixed width, rows 46 pt fixed, opens at the touch point not beside a preview, scale origin top/bottom centre (11) |
| `Alert` | title, message, 1-3 buttons (2 side by side), spring scale-in, dim swallows taps | B1, B12; classic look (270 pt, radius 14, separators) instead of the current capsule-button card; no text fields; no Return/Escape; dismiss also scales; no queueing (12) |
| `ActionSheet` | bottom panel + separate Cancel, title/message, destructive red, dim tap cancels | B2; no anchored presentation; buttons 56 pt rows with 20 pt text (classic); no ordering of destructive first (13) |
| `Sheet` | medium/large detents, header drag with velocity projection, rubber band above large, dim tap dismiss, header slots, survives resize | B6, B7, B8; default detents `["medium","large"]` (reference default is large only); medium is half the window, not half the large height; no floating inset appearance, no page recession at large, no grabber tap, no undimmed detents, no `fit`/custom detents, no `dismissible:false`, no keyboard lift, settles with fixed response 0.45 / 0.92 (14) |
| Share sheet | none in Kit (Browser has a local one, per `kit-browser.md`) | (15) |
| `Spinner` | smooth-rotating 270 degree arc | not the spoke indicator; no `large` size; no fade in/out (16.1) |
| Progress bar / ring | none | (16.2, 16.3) |
| `KitHaptics` | selection / impact / notification, feedbackd, mock recording | no rate limiting (fast wheel spins would queue dozens of vibrations) (2.4) |
| `KitMotion` | shared presets + project/rubberBand | missing the control presets of 2.2 |

### 18.3 Screenshots reviewed

`controls.png`, `controls-dark.png` (gallery Controls page), `sheet.png`, `p-sheet-up.png` (large
detent), `action.png`, `alert.png`, `alert-dark.png`, `menu.png` (GL), and the probe shots
`p-alert-long.png` (B1), `p-action-many.png` (B2), `p-menu-long.png` (B9). Visual notes beyond the
table: in light mode the switch knob, slider thumb and segmented thumb read as flat white blobs
because no control has a shadow; the action sheet and alert use opaque `#F6F6F8` with no material;
at the large detent the page behind does not recede, so the sheet looks like a page push.

---

## 19. Implementation tasks

Ownership: `apps/kit/**` is the kit team's; each app task touches only its own `apps/<app>/**`.
Kit-only tokens go into `KitTheme` / `KitMotion` outside the shared block (no core change needed).
Every kit task: add behaviour tests (simulated touches, asserting state and `KitHaptics.lastEvent`)
to `apps/kit/tests/`, update the Kit README component table, add or update the gallery entry (task
G-1) and keep `objectName`s stable (`toggleKnob`, `sliderThumb`, `stepperMinus/Plus`, `segment<i>`,
`segmentThumb`, `sheetCard`, `sheetHeader`, `actionSheetStack`, `action<i>`, `cancel`,
`alertCard`, `alertAction<i>`, `contextMenuCard`, `menuItem<i>`). Run `scripts/test.sh -L kit` and
`-L app` (apps use these components).

### P0 — broken or core to the feel

**K-0 · apps/kit · Control tokens and motion presets** (S, sections 2.1, 2.2, 2.4)
Add the KitTheme tokens of 2.1 and the KitMotion presets of 2.2; add a 35 ms per-source rate
limiter to `KitHaptics.selection()` (C++; `selection(source)` overload or an internal timer keyed by
caller is fine) — dropped ticks are not counted in `eventCount`.
Acceptance: `tst_kitcontrols::test_motionPresetsExist` (each preset has response/damping);
`tst_kitsettings` C++ test: 10 `selection()` calls within 10 ms produce 1 event; `kit.token_sync`
still green.

**K-1 · apps/kit · Alert layout that never overlaps** (M, section 12)
Implement the current-generation alert card (12.1) with the side-by-side fit test, stacked
fallback, wrapping labels, scrollable text, primary/cancel placement, Return/Escape, fade-out
dismiss, no default haptic (`haptic` property). Keep `style: "classic"` only if cheap.
Acceptance: `tst_kitoverlays::test_alertLongTitlesStack` (two long titles -> buttons have equal x,
different y; no button's text `implicitWidth` exceeds its width); `test_alertTwoShortSideBySide`
(cancel x < primary x); `test_alertReturnTriggersPrimary`; `test_alertNoHapticByDefault`
(`KitHaptics.eventCount` unchanged). Gallery screenshots `alert.png`, `alert-stacked.png`.
Expect step: after presenting the long-title alert,
`{"expect":{"objectName":"alertAction1","property":"x","value":<same as alertAction0.x>}}`.

**K-2 · apps/kit · ActionSheet overflow and ordering** (M, section 13.2, 13.3)
Max height, internal Flickable for the buttons with the title fixed, destructive-first order with
indexes preserved, slide-between-buttons highlight, Escape = cancel. (Anchored mode is K-16.)
Acceptance: `test_actionSheetManyActionsScroll` (13 actions: `actionSheetStack` top >= 16 and the
first action's mapped y >= 0 after `present()`; flicking reveals the last); screenshot
`action-sheet-many.png`.

**K-3 · apps/kit · Stepper touch-down and autorepeat** (S, section 6)
Value changes on press; repeat timer 0.5 s / 0.1 s / 0.05 s after 2.5 s; `wraps`; real-valued
properties (keep int compatibility for existing callers: Clock, Reminders, gallery).
Acceptance: `test_stepperChangesOnPress` (mousePress alone changes the value);
`test_stepperAutorepeat` (hold 1.2 s -> value increased by 9 +- 1: one on press, then every 0.1 s from 0.5 s; release stops);
`test_stepperStopsAtLimit`. Expect step:
`[{"longpress":[338,580],"ms":1500},{"expect":{"objectName":"stepper","property":"value","value":8}}]`
on the gallery (from 2, capped at `to: 8`).

**K-4 · apps/kit · Slider thumb-only relative drag** (M, section 5.2)
Hit-test the thumb (+12 pt), relative offset, `jumpToTap` option, 10 pt direction decision before
taking the grab inside a Flickable, `released()`, end-reached haptic, programmatic changes
animated. (Visual refresh and momentum are K-12b.)
Acceptance: `test_sliderTrackTapDoesNothing` (value unchanged); `test_sliderRelativeDrag`
(press 6 pt right of thumb centre, move +50 pt -> thumb centre moved +50 pt);
`test_sliderVerticalDragScrollsList` (slider in a Flickable, vertical drag scrolls the list,
value unchanged). Expect step: `{"tap":[300,384]}` then
`{"expect":{"objectName":"slider","property":"value","value":40}}`.

**K-5 · apps/kit · SegmentedControl press-follow and thumb drag** (M, section 7.2)
One input handler over the whole control (not one MouseArea per segment): press dimming, picked-up
thumb (0.95) dragged segment by segment, release commits once, momentary mode, dividers and thumb
shadow (7.1).
Acceptance: `test_segmentedDragThumb` (drag from selected 1 to 3 -> `currentIndex` 3,
`activated` emitted once, 2 selection haptics); `test_segmentedDragFromUnselectedSelectsTarget`;
`test_segmentedTapSameSegmentNoSignal`. Expect step: the B5 drag then
`{"expect":{"objectName":"segmented","property":"currentIndex","value":3}}`.

**K-6 · apps/kit · Sheet drag from anywhere with scroll hand-off** (L, section 14.3, 14.4)
Move the drag handling from the header to the whole card; detect the content Flickable; implement
the up-expands / down-at-top-collapses hand-off within one gesture; release projection with the
1200 pt/s dismiss rule; `sheetRelease` spring; detent-change haptic; fix the header centre line;
grabber tap cycles detents; `closed()` signal.
Acceptance: `test_sheetContentDragDownDismisses`, `test_sheetContentDragUpExpands`,
`test_sheetContentScrolledDownScrollsFirst` (content contentY > 0: a short downward drag only
scrolls), `test_sheetGrabberTapCycles`, `test_sheetHeaderAligned` (title and slot vertical
centres equal within 0.5 pt). Expect steps: the B6 and B7 drags with
`{"expect":{"objectName":"sheet","property":"presented","value":false}}` and
`{"expect":{"objectName":"sheet","property":"detent","value":"large"}}`. Screenshot `sheet.png`.

**K-7 · apps/kit · WheelPicker with drum physics** (L, section 8)
New `WheelPicker { columns: [{ model | count + labelAt, wrap, width, unit, alignment }] }` with
`currentIndexes`, `moved(column, index)`, `settled(column, index)`, `setIndex(column, index,
animated)`, `isEnabled` callback. Virtual index space (no repeated models), projection + spring
snapping on `KitSpring`, drum projection rendering (8.1), band, haptics, rubber-banded ends, tap
row to select. Must stay smooth on the phone GPU: draw rows with plain Text items positioned per
frame (no ShaderEffect per row).
Acceptance: `tst_kitpickers.qml`: `test_wheelFlickSettlesOnRow` (after a flick and
`KitSpring.advance` / wait, offset is an exact multiple of the pitch), `test_wheelTapRowSelects`,
`test_wheelWrapsBothWays` (minutes 59 -> 00), `test_wheelEndsRubberBand` (non-wrap, drag past end,
settles on last), `test_wheelHapticPerRow` (drag 3 rows slowly -> 3 selection events),
`test_wheelDisabledRowSkipped`. Screenshot `pickers-wheels.png` (+ dark).

**K-8 · apps/kit · DatePicker (wheels, inline calendar, compact, countdown)** (L, section 9)
Built on K-7 and the anchored card of K-19 (until K-19 lands, the compact card may be a private
item inside DatePicker). Locale order and 12/24 h, `minuteInterval`, min/max dates, month paging
swipe, month/year wheels, `edited`/`committed`; `TimeRow` helper for the inline expanding time row
(9.4).
Acceptance: `test_datePickerWheelsDateOrderFromLocale` (`Qt.locale("de_DE")` -> day first),
`test_datePickerMinuteInterval` (15 -> 4 minute rows), `test_datePickerClampsToMaximum`,
`test_calendarSwipePagesMonth` (drag 200 pt left -> next month), `test_calendarTapDayCommits`,
`test_compactPillOpensAndTapOutsideCommits`, `test_countdownMinimumOneMinute`.
Screenshots `pickers-calendar.png`, `pickers-compact.png`, `pickers-time-inline.png`.

**K-9 · apps/kit · Context menu preview, timing and scrub** (L, section 11, 10.2)
`ContextMenu` gains `source` (Item) + `preview` (bool) + `previewComponent`; a `ContextMenuArea`
(or `ListRow.contextMenu` property) that runs the 0.15 s squeeze and 0.5 s commit, keeps the grab
and forwards the finger to the menu for scrub-select. Preview lift / fly-back, placement rules,
wrapping 2-line rows, scrolling menu, sections with group separators, title, checkmarks, hidden
disabled items. Must keep the existing `popupAt` / `popupFrom` API working (no preview).
Acceptance: `test_contextMenuCommitsAt500ms` (opened after 500 ms +- 50, not at 300 ms),
`test_contextMenuMoveCancels` (move 15 pt at 200 ms -> no menu), `test_contextMenuScrubSelects`
(press, wait 600, move over `menuItem2`, release -> `triggered(2)`), `test_contextMenuPreviewAboveMenu`
(menu y >= preview bottom + 8), `test_contextMenuLongListScrolls`, `test_contextMenuRowWraps`
(long text -> row height > 44). Screenshot `context-menu.png` (GL) and `context-menu-soft.png`.

**K-10 · apps/kit · ListRow: trailing controls get presses; 0.5 s long press** (S, section 7.2, 11.1)
Put the row's tap area below `trailingContent` (or exclude interactive children), set the long-press
interval to 500 ms with the squeeze from K-9 (`longPressed` keeps its signature).
Acceptance: `test_rowTrailingSegmentedReceivesTap` (segmented in a selectable row changes index,
row `clicked` not emitted), `test_rowLongPressAt500ms`. Do not edit
`docs/core-requests/kit-weather.md` (other owner); mention the fix in the commit body so the
weather owner can drop item 8 and its `selectable: false` workaround.

### P1 — completes the feel

**K-12 · apps/kit · Toggle: current-generation switch** (M, section 4)
64 x 28 track, 39 x 24 knob, lens on press, stretch while dragging, colour by knob progress,
projection on release, 10 pt hysteresis, vertical hand-off, `impact(Light)`. `classicSwitch` flag.
Acceptance: existing `test_toggleTapAndDrag` updated; `test_toggleFlickProjects` (short fast drag
toward the other side flips it); `test_toggleVerticalDragDoesNotToggle`; `test_toggleHapticLight`.
Screenshots `controls.png`, `controls-dark.png`, `toggle-pressed.png` (drag with `release:false`).

**K-12b · apps/kit · Slider visuals and momentum** (M, section 5.1, 5.2)
Capsule thumb with shadow, 6 pt track, lens, momentum with end squash, ticks, neutral value,
min/max icons. Acceptance: `test_sliderMomentumContinues` (fast release -> value keeps changing for
> 100 ms, ends within range), `test_sliderStepTicksDrawn` (tick count = steps + 1),
`test_sliderNeutralFill`. Screenshot `slider-ticks.png`.

**K-13 · apps/kit · KitButton sizes, styles, press scale, busy** (M, section 3)
Capsule shapes, four sizes, `gray`/`glass`/`prominentGlass` styles, roles, hit padding, press
scale, `busy` + `busyText`, `menu` hook (opens K-14's Menu). Migrate `compact` to `size: "small"`
keeping `compact` as an alias.
Acceptance: `test_buttonHitAreaAtLeast44` (mini button: a tap 6 pt outside the visual still
clicks), `test_buttonPressScales`, `test_buttonBusyIgnoresTaps`, `test_buttonSlideOutCancels`.
Screenshot `buttons.png` (+ dark).

**K-14 · apps/kit · Menu, PopUpButton, NavButton.menu** (L, section 10)
`Menu` data type (items, sections, submenus, title, element sizes), presentation on the anchored
card (K-19), anchoring rules, reversed order above the source, tap and press-drag scrub, submenu
on top, checkmarks, pop-up button label update.
Acceptance: `tst_kitmenus.qml`: `test_menuOpensBelowButton`, `test_menuOpensAboveAndReverses`,
`test_menuScrubFromButton` (press button, move 40 pt down onto row 1, release -> triggered),
`test_menuTapOutsideSwallowed` (a button under the outside tap is not clicked),
`test_submenuOpensAndBack`, `test_popUpButtonShowsChoice`. Screenshots `menu-button.png`,
`menu-sections.png`.

**K-15 · apps/kit · Sheet appearance, recession, detents, keyboard** (L, section 14.1, 14.2, 14.5)
Default detents `["large"]` (update every caller that relies on medium: grep `Sheet {` in apps —
callers outside apps/kit keep working because they pass `detents` explicitly or get large; list
the affected apps in the commit body and file `docs/core-requests` notes for their owners), medium
= half of the large height, `fit` and custom detents, `largestUndimmedDetent`, floating inset
appearance interpolated by position, page recession of `AppWindow.contentRoot` at large, stacked
sheets, `dismissible: false` + `dismissAttempted()`, keyboard lift.
Acceptance: `test_sheetMediumIsHalfOfLarge`, `test_sheetFitDetentUsesContentHeight`,
`test_sheetUndimmedMediumLetsPageTaps`, `test_sheetNotDismissibleSpringsBack`
(`dismissAttempted` emitted, still presented, warning haptic), `test_sheetKeyboardLiftsToLarge`
(focus a TextInput, shrink the window 300 pt -> detent large; restore -> medium),
`test_pageRecedesAtLarge` (contentRoot scale < 1 at large, 1 at medium). Screenshots
`sheet.png` (medium, floating), `sheet-large.png`.

**K-16 · apps/kit · Anchored action sheet** (M, section 13.1)
`present(sourceItem)` shows the anchored panel without Cancel (K-19 card), bottom mode keeps the
separate Cancel; restyle buttons as capsules.
Acceptance: `test_actionSheetAnchoredNoCancel` (`cancel` item invisible, tap outside emits
`cancelled`), `test_actionSheetAnchoredBelowSource`. Screenshot `action-sheet-anchored.png`.

**K-17 · apps/kit · Spinner spokes, ProgressBar, ProgressRing** (S, section 16)
Acceptance: `test_spinnerStepsDiscretely` (head index advances by 1 per 125 ms),
`test_progressBarAnimatesUpJumpsDown`, `test_progressRingStopButtonCancels`. Screenshot
`progress.png`.

**K-19 · apps/kit · Popover (anchored card) base** (M, section 10.4, 17)
Shared item for Menu, compact DatePicker and anchored ActionSheet: placement, origin-aware
`popIn`/`popOut`, tap-outside swallow, Material + shadow, reduce-motion fade, scroll when too tall.
Acceptance: `test_popoverPlacementBelowAboveClamp` (3 source positions), `test_popoverReducedMotionFades`
(scale stays 1 with reduceMotion).

**G-1 · apps/kitgallery · Gallery pages and screenshots for the new components** (M, all sections)
Pages for pickers (wheels, calendar, compact, countdown), menus (button menu, pop-up button,
sections, submenu), progress, share sheet; extend `make-screens.sh` with every screenshot named in
the tasks above and expect-steps for B1-B7 as regression scripts (`screens/probes.sh`, exit 6 on
failure). Acceptance: `tst_gallery.qml` navigates to every new page without warnings; screenshots
reviewed and committed.

**A-1 · apps/clock · Use Kit WheelPicker / DatePicker** (M, section 8, 9)
Replace `qml/WheelPicker.qml` and `qml/TimePicker.qml` with Kit `DatePicker { mode: "time"; style:
"wheels" }` in the alarm editor and `mode: "countdown"` in the timer. Acceptance: existing
`tst_clock` updated to drive the Kit picker (objectNames from K-7); alarm time set by flicking the
hour column; screenshots `alarm-editor.png`, `timer.png`.

**A-2 · apps/calendar · Use Kit DatePicker in the event editor** (M, section 9)
Replace `WheelColumn.qml` / `DateTimeWheels.qml` with compact date + time pills (`dateAndTime`,
`compact`) and inline expansion (9.4); all-day hides the time pill. Acceptance: `tst_calendar`
updated; `event-editor.png`.

**A-3 · apps/reminders · Use Kit DatePicker for due date and time** (M, section 9)
Replace `CalendarPicker.qml` (month grid) and `TimePicker.qml` (steppers) with the inline calendar
and the expanding time row. Acceptance: `tst_reminders` updated; `details-sheet.png`.

### P2 — polish and platform services

**K-18 · apps/kit · Accessibility and keyboard pass** (M, section 2.5)
Roles/names/values for every control, Return/Escape in overlays, focus into menus, grabber as a
button, increment/decrement actions. Acceptance: `test_accessibleRoles` iterates the gallery
controls and checks `Accessible.role` / `name` are set.

**K-20 · apps/kit · ShareSheet with mock targets** (M, section 15)
Component, layout and behaviour with a static target list in mock mode and a `targets` property apps
can fill; `shared(id)`. Acceptance: `test_shareSheetTargetsScrollHorizontally`,
`test_shareSheetMoreExpandsToLarge`; screenshot `share-sheet.png`. The Browser's local share sheet
migrates later (browser task).

**K-21 · apps/kit · Context menu preview commit transition and drag** (M, section 11.2)
Preview tap zooms into the destination page; dragging the preview out of the menu starts a drag
session (in-app only).

**K-22 · apps/kit · Typed time entry and high-contrast hook** (S, section 9.3, 2.5)

**C-1 · modules/core · Share control tokens and presets with the shell** (S, section 2.1, 2.2)
Note: core-owned. File `docs/core-requests/kit.md` asking core to add `controlFill`,
`thumbShadow` values and the `press`/`thumb`/`lens`/`popIn` presets to `Theme.qml` / `Motion.qml`
so Control Center toggles and the Kit switch match; once core adds them the Kit copies move into
the shared block. Acceptance: `kit.token_sync` green after the move.

**S-1 · modules/core · Share targets: discovery and launch with payload** (L, section 15)
Note: needs core (AppModel) and probably shell D-Bus work; to be requested via
`docs/core-requests/kit.md`. `.desktop` key `X-Tessera-Share=text;url;image;file`, an
`org.tessera.Share` D-Bus method `Share(targetAppId, mime, payload)` that launches or activates
the target with the payload, and a list method the Kit ShareSheet calls outside mock mode.
Acceptance: `apps.discovery` extended: an app with the key is listed as a target; nested test
shares a URL from kitgallery into the browser.

### Suggested order
K-0 -> (K-3, K-4, K-5, K-10 in parallel) -> K-1, K-2 -> K-6 -> K-7 -> K-19 -> K-8, K-9, K-14 ->
A-1..A-3, K-12, K-12b, K-13, K-15, K-16, K-17 -> G-1 -> P2.
