# Overlays and system gestures: functional specification

Scope: status bar, Control Center, home indicator and system edge gestures,
app switcher and quick app switching, volume / brightness HUD, power-off sheet,
system search.

Modules: `modules/statusbar`, `modules/controlcenter`, `modules/appswitcher`,
`modules/osd`, `modules/power`, `modules/search`, plus the shell wiring in
`shell/Main.qml` and the gesture primitives in `modules/core`.

This is a clean-room specification. It describes behaviour, structure, metrics
and intent in Tessera's own words. Implementers work from this document only.

---

## 0. Conventions

| Item | Meaning |
|---|---|
| Units | Logical points (pt). FP4: 393 x 851 pt, scale 2.75, waterdrop cutout x 172..221, y 0..26, display corner radius 36 pt, status bar 44 pt. `W`, `H` = screen width / height. |
| Velocities | pt/s, positive in the direction the gesture "opens" (up for bottom-edge gestures, down for top-edge gestures) unless stated. Release velocity is 0 if the finger rested more than 80 ms before lifting (EdgeSwipeArea already does this). |
| Springs | `{response s, damping fraction}` as in `Motion` (response = period of the undamped oscillation; damping 1 = no overshoot). Named presets refer to `Motion.*`; new values are given inline and should become presets (task C-3). |
| Projection | `project(x, v) = x + (v / 1000) * d / (1 - d)` with deceleration `d = 0.998` (normal scroll feel) unless a step says `0.99` (fast). This is `Motion.project`. |
| Rubber band | `rb(o, dim, c=0.55) = (1 - 1 / (o * c / dim + 1)) * dim` (`Motion.rubberBand`). |
| (est.) | The reference material gives no number; this is an engineering value chosen to match the observed feel. Tune on hardware, keep it in one place. |
| Reference | The phone UI this project is inspired by is called "the reference platform". |

Reference material consulted (read-only corpus, for reviewers): HIG pages
`status-bars`, `going-full-screen`, `multitasking`, `gestures`, `controls`,
`toggles`, `sliders`, `searching`, `search-fields`, `playing-haptics`;
session transcripts `wwdc2018-803-designing-fluid-interfaces`,
`wwdc2024-10157-extend-your-app-s-controls-across-the-system`,
`wwdc2026-292-design-intuitive-search-experiences`; HIG figures
`control-control-center`, `components-status-bar-intro` and the phone
app-switcher figure from the multitasking page. Metrics marked as measured
were taken from those figures (figure width = 393 pt screen, 1.364 px/pt).

---

## 1. Overview and design intent

The overlays are the system's "always reachable" layer. Four ideas drive them:

1. **One continuous hand.** Every overlay is driven by the finger while it is
   down (1:1, no lag, no animation queued behind the finger) and by a spring
   that inherits the finger's velocity when it lifts. Any spring in flight can
   be grabbed again and continues from where it is.
2. **One gesture, many outcomes.** The bottom edge is a two-axis space: up goes
   home, up-and-pause opens the switcher, sideways flips between apps, an arc
   (up then sideways) also flips. The user decides during the motion, not
   before it. Release intent is read from position, velocity and projection,
   never from position alone.
3. **Spatial consistency.** Things leave the way they came: Control Center
   drops from the top-right and leaves upward; an app shrinks into its icon and
   grows out of it; a switcher card flicked up leaves through the top.
4. **Glance, then act.** Status information is minimal on the main bar and
   complete in Control Center. Controls show state through fill colour and
   glyph, and confirm with light haptics.

---

## 2. Shared motion, gesture and haptic vocabulary

### 2.1 Spring table

| Name | Response | Damping | Used for |
|---|---|---|---|
| `Motion.interactive` | 0.15 | 0.86 | values that trail a finger very tightly (search progress, rubber-band release) |
| `Motion.snappy` | 0.35 | 0.90 | panels released after a drag (CC, switcher scroll, quick switch) |
| `Motion.smooth` | 0.50 | 1.00 | veils, blur, fades in space, card fly-away |
| `Motion.appLaunch` | 0.42 | 0.88 | app zoom open, card to full screen |
| `Motion.appClose` | 0.38 | 0.92 | app zoom into icon / home |
| `Motion.bouncy` | 0.50 | 0.70 | HUD appear, toast appear |
| `cc.expand` (new) | 0.40 | 0.86 | CC module expand / collapse (est.) |
| `cc.press` (new) | 0.25 | 0.75 | press hint growth / shrink of tiles (est.) |
| `slider.release` (new) | 0.30 | 0.60 | slider stretch springing back after overdrag (est.) |

Rule from the reference design talk: start every spring at damping 1.0; only
add bounce where the user's gesture carried momentum in that direction (a
flick that throws an overlay open may overshoot slightly; a tap-triggered
transition never overshoots).

### 2.2 Touch rules (all overlays)

- **Tap**: confirmed on release, inside the target plus a 10 pt slop margin.
  Moving outside the slop before lifting cancels the tap (the finger can
  change its mind). Press feedback starts on touch-down with no delay.
- **Long press**: 0.40 s (est.) without moving more than 10 pt. Long-pressable
  items show a press hint (scale grows toward the final state, see 4.8) during
  the wait.
- **Drag start**: 6 pt (`Theme.edge.dragThreshold`) for edge gestures, 8 pt for
  in-overlay drags (cards, sliders) (est.).
- **No double-tap** anywhere in the overlays: it would delay every single tap.
- **Velocity**: measured over the last 50-100 ms of samples, exponentially
  smoothed; zero after a >80 ms rest.

### 2.3 Haptics

| Event | Call |
|---|---|
| CC toggle / button tap | `Haptics.selection()` |
| CC long-press expansion commits | `Haptics.impact(Medium)` |
| CC slider reaches 0 or 100 % (once per arrival) | `Haptics.impact(Rigid)` |
| Home gesture arms the switcher (pause detected) | `Haptics.impact(Light)` |
| Quick switch / arc switch commits to the neighbour app | `Haptics.selection()` |
| Switcher card closed by flick | none (est.; the motion is feedback enough) |
| Power sheet appears | `Haptics.impact(Medium)` |
| Power slider passes its commit point | `Haptics.selection()`; on commit `Haptics.impact(Heavy)` |
| Volume HUD drag reaches an end | `Haptics.impact(Rigid)` |
| Hardware volume key press | none (the physical key is the feedback) |
| Search: calculation copied | `Haptics.notification(Success)` |
| Status bar call pill tap | `Haptics.impact(Light)` |

### 2.4 Gesture arbitration (system edges)

| Gesture | Zone | Owner | Enabled when | Priority |
|---|---|---|---|---|
| Control Center | top strip, height `Theme.statusBarHeight`, x from the cutout's right edge (no cutout: 0.55 W) to W | controlcenter | setup done, CC closed; works locked | above NC |
| Notification Center | top strip, x 0 .. cutout left edge (no cutout: 0.55 W) | notifications | setup done, NC closed | |
| Unlock | bottom 80 pt | lockscreen | locked | above home |
| Home / switcher / quick switch | bottom strip 24 pt, full width | appswitcher | setup done, unlocked, **app visible OR home screen visible** (see 5.7) | |
| Search pull | downward drag on the home grid, not starting in the top strip | homescreen | home visible, no folder / edit mode | |
| Overlay close | swipe up from the bottom strip while CC, NC or search is open closes the top-most overlay first | owner of the overlay | overlay open | above home |

A system edge gesture claims the finger after 6 pt of travel; the app below
then receives a cancel. Only one exclusive edge gesture runs at a time
(`ShellState.activeGesture`).

---

## 3. Status bar

### 3.1 Layout

The bar is split into a **left ear** and a **right ear** around the cutout.
Nothing is ever drawn under `Theme.cutout`. Without a cutout the ears are the
left and right halves.

| Metric | FP4 value | Notes |
|---|---|---|
| Bar height | 44 pt (`Theme.statusBarHeight`) | |
| Content vertical centre | y = 23 pt (est.) | 1 pt below geometric centre so glyphs clear the rounded display corner |
| Left ear | x 0 .. 172 | |
| Right ear | x 221 .. 393 (172 pt) | |
| Minimum inset from the screen edge | 20 pt (est.) | keeps glyphs off the 36 pt corner curve |
| Clock | `Theme.statusBar` (16-17 pt, DemiBold, tabular figures), horizontally centred in the left ear | |
| Right group | horizontally centred in the right ear, never wider than ear - 2 x 12 pt | |
| Gap between right-group items | 5 pt (est.; measured ~0.04 of the bar width in the reference figure) | |
| Glyph cap height | 11-12 pt | all right-group glyphs share one baseline/centre |

### 3.2 Items and order

**Left ear** (left to right, the group centred in the ear):

1. Clock `H:MM` (12 h or 24 h from locale), no AM/PM marker.
2. Optional **mode glyph**, 4 pt right of the clock: Do Not Disturb moon
   (filled crescent, 11 pt) when DND is on; otherwise a location arrow (small
   solid arrow pointing up-right) while a client uses location. Only one is
   shown; DND wins.

The clock may be replaced by a **status pill** (3.5).

**Right ear** (left to right):

1. Privacy dot (6 pt circle): green = camera in use, orange = microphone in use
   (green wins if both). Sits 4 pt left of the cellular glyph.
2. Cellular: 4 bars, or an airplane glyph when airplane mode is on, or the text
   "No SIM" (`Theme.caption2`) without a SIM.
3. Network technology label ("LTE", "5G", "3G", `Theme.caption2` DemiBold)
   **only when Wi-Fi is not connected** and mobile data is on.
4. Wi-Fi: 3 arcs + dot, shown only when connected; unfilled arcs drawn at 30 %
   opacity.
5. Battery glyph (3.3), with the percentage drawn inside it.

Rotation lock, alarm, Bluetooth, hotspot and VPN glyphs do **not** appear on
the main bar; they appear in the Control Center status row (4.3). This keeps
the ear readable on narrow cutouts and matches the reference behaviour.

Overflow (right group wider than allowed): drop the technology label first,
then the privacy dot moves to the left ear (right of the clock), then Wi-Fi
arcs shrink to 2 levels. The battery and cellular glyphs never drop.

### 3.3 Glyphs (own drawings)

| Glyph | Size (w x h) | Construction |
|---|---|---|
| Signal bars | 17 x 11 pt | 4 bars, 3 pt wide, 1.6 pt gaps, heights 4 / 6.3 / 8.6 / 11 pt, 1 pt corner radius; inactive bars 30 % opacity |
| Wi-Fi | 15.5 x 11 pt | 3 concentric arcs (stroke 2.2 pt) over a 2.6 pt dot, 90 deg sector |
| Battery body | 24.5 x 12 pt, radius 3.5 pt, 1 pt stroke at 35 % opacity | fill inset 1.5 pt, radius 2 pt, width = level |
| Battery nub | 1.5 x 4 pt, right, 40 % opacity | |
| Battery number | 10.5 pt Bold, centred in the body, knocked out of the fill (drawn in the background colour where it overlaps the fill, in the foreground colour elsewhere) | shown when the "battery percentage" setting is on (default on) |
| Charging bolt | 7 x 10 pt, drawn 2 pt left of the body | appears with a 0.2 s scale-in |

Battery fill colour precedence (keep the existing rule): charging green >
low-power yellow > level <= 20 % red > foreground colour.

### 3.4 Foreground colour

- Over an app at rest the content colour is the app's: Kit apps report a style
  (`org.tessera.Shell1.SetStatusBarStyle("dark" | "light")`, from
  `AppWindow.statusBarStyle`; automatic follows the appearance), other clients
  get the luminance of the colour sampled from their top edge, which also fills
  the strip above them (Rec. 709 luma > 0.6: dark content). No black band.
  Shell surfaces over the app (Notification Center, Control Center, search,
  switcher, a call) are sampled like the home screen.
- On the home screen and lock screen the content is white unless the top
  44 pt of the wallpaper is light: the shell samples mean luminance of the
  strip behind the bar and binds `backdropLuminance`. Switch to dark content
  above 0.62, back to light below 0.48 (hysteresis, est.). Cross-fade 0.25 s.
- Full-screen apps hide the bar entirely (3.6).

### 3.5 Status pills (left ear)

A capsule (height 24 pt, horizontal padding 8 pt) appears behind the clock;
the clock text stays inside it (white). Colours:

| Activity | Pill colour | Tap action |
|---|---|---|
| Phone call active / dialing / held | green | return to the call UI (existing `returnToCall()`) |
| Screen recording | red | stop-recording confirmation (later) |
| Hotspot clients connected | blue | open CC connectivity expanded |
| Background app using microphone | orange | bring that app forward |

While a call is active the pill may alternate (every 4 s, cross-fade 0.3 s)
between the clock and the call duration `MM:SS` (est.; Tessera choice, the
wider waterdrop ears allow it). The pill springs in: scale 0.9 -> 1 and
opacity 0 -> 1 with `snappy`; it never pushes the clock sideways.

### 3.6 Visibility states

| State | Bar |
|---|---|
| Home, lock screen, app (not full-screen) | visible |
| `appFullscreen` | hidden (opacity 0, no input). A swipe down from the top strip still opens NC/CC. |
| Control Center pulled | opacity = `1 - 2 * ccProgress` (gone at half way); hidden while `ccOpen` (CC draws its own expanded row) |
| Power sheet, setup assistant | hidden (they cover it) |

### 3.7 Animations

- An indicator appearing: scale 0.6 -> 1, opacity 0 -> 1, the row reflows with
  `snappy` (items slide, never jump). Disappearing is the reverse.
- Level changes (bars, arcs, battery) change instantly; battery fill width
  animates over 0.3 s (est.) only when the level changes by >= 5 %.

### 3.8 Interaction

- Tap anywhere on the bar outside a pill: emits `tapped()`; the shell routes
  it as "scroll to top" to the topmost shell surface that has a scrollable
  list (search results, NC list, CC expanded lists). There is no generic
  Wayland protocol for apps, so apps get nothing (documented limitation).
- Tap a status pill: its action (table above), `Haptics.impact(Light)`.
- The bar never consumes downward drags: those belong to the NC / CC edge
  areas that sit above it.

### 3.9 Accessibility and edge cases

- The status bar does not grow with the text-size setting (fixed metrics) but
  honours Bold Text.
- Every glyph has an accessible name and value: "Signal, 3 of 4 bars",
  "Wi-Fi, 2 of 3 bars", "Battery 82 percent, charging", "Do Not Disturb on".
- Clock reads from `Clock` (frozen in tests), never `new Date()`.
- No SIM + airplane mode: show airplane glyph only.
- Battery not present (desktop dev): battery glyph hidden.

---

## 4. Control Center

### 4.1 Opening and closing

**Open gesture** (top-right strip, 2.4):

| Parameter | Value |
|---|---|
| Travel for progress 1 | 300 pt |
| Progress during drag | `p = dy / 300`, rubber-banded past 1: `1 + rb((p-1)*300, 160)/300` |
| Open decision on release | `project(dy, v) > 150 pt` (half the travel) |
| Release spring | `snappy`, seeded with `v / 300` |
| Cancel (gesture stolen) | close with `snappy`, no velocity |

**Close** (any of):

- Swipe up on any area that is not a slider or a control being dragged. Same
  mapping in reverse (`p = 1 + dy/300`); closes when the projected progress is
  below 0.62 (it takes a bit more intent to close than to open).
- Tap on empty space (between or outside modules).
- Swipe up from the bottom edge strip.
- Power key short press (closes and locks), home key on dev builds.
- Launching an app from a CC control (CC closes as the app zooms out of the
  control).

### 4.2 Opening choreography

All visuals are functions of `p` (0..1, >1 when overshooting), so the drag,
the release spring and an interrupted spring look identical.

| Element | Mapping |
|---|---|
| Veil blur (Material `overlay`, sampling `Backdrops.underlay`) | blur radius `map(p, 0, 0.5, 0, 1) x Theme.blurMax`; tint strength `map(p, 0, 0.45, 0, 1)` |
| Main status bar | fades out over p 0..0.5 |
| CC status row + chrome row (4.3) | opacity `map(p, 0.3, 0.8, 0, 1)` |
| Module rows | row `r` (0 = top) uses `pr = clamp((p - 0.05 r) / (1 - 0.05 r), 0, 1)` (stagger, est.); module scale `0.86 + 0.14 pr`, translate y `-(1 - pr) x 36 pt`, opacity `map(pr, 0, 0.6, 0, 1)`; transform origin = module's top-centre |
| Overshoot (p > 1) | content translates down by the rubber-banded overshoot and scales `1 + 0.08 x (p - 1)` from the top |

The module layer is composited as one group (group opacity) while `p < 1` so
modules do not show through each other.

### 4.3 Page 1 layout (FP4)

Grid: 4 columns. Unit `u = 68 pt`, gap `g = 16 pt`, side margin
`m = (W - 4u - 3g) / 2` = 36.5 pt on the FP4 (measured from the reference
figure: unit ~67 pt, gap ~17 pt, margin ~37 pt). On screens narrower than 360 pt
shrink `u` so that `m >= 20 pt`.

Vertical structure:

| Band | y (FP4) | Content |
|---|---|---|
| CC status row | 0 .. 44 | Left ear: carrier name (`Theme.footnote` DemiBold, e.g. "Mobile" or operator) + signal bars + Wi-Fi. Right ear: all indicators the main bar omits (rotation lock, alarm, Bluetooth, hotspot, VPN, DND), battery percentage as text + battery glyph. Same glyph set as 3.3. |
| Chrome row | 52 .. 84 | Left: **edit** button (32 pt glass circle, plus glyph) - opens edit mode (4.11, P2; hidden until implemented). Right: **power** button (32 pt glass circle, power glyph) - opens the power sheet (section 8). |
| Grid | from y = 100 | rows of `u` with gap `g` |

Default page-1 arrangement (columns 0..3, rows of unit height):

```
row 0-1 : [ Connectivity 2x2          ] [ Media 2x2                  ]
row 2   : [ Rotation 1x1 ] [ Ringer 1x1 ] [ Brightness 1x2 ] [ Volume 1x2 ]
row 3   : [ Do Not Disturb 2x1          ] [    (cont.)     ] [  (cont.)   ]
row 4   : [ Flashlight ] [ Timer ] [ Calculator ] [ Camera ]
row 5   : [ Appearance ] [ Night light ] [ Battery saver ] [ Screen record (P2) ]
```

FP4 y positions: row 0 at 100, row 2 at 268, row 3 at 352, row 4 at 436,
row 5 at 520; bottom of grid 588 pt, leaving the lower third free (it is the
tap-to-close area and room for page indicators).

### 4.4 Module shapes and surfaces

| Size | Shape | Corner radius |
|---|---|---|
| 1x1 (68 x 68) | circle | 34 |
| 2x1 (152 x 68) and 1x2 (68 x 152) | capsule | 34 |
| 2x2 (152 x 152) | rounded square | 30 (est.; measured ~29) |
| expanded platter | rounded rect | 34 |

Surface ("CC glass"): translucent white over the veil - `Theme.tileOff`
(white 16 % light / 12 % dark) plus a 0.5 pt inner stroke of white 14 % and a
very soft drop shadow (black 15 %, blur 12, y 2) (est.). The veil underneath
does the blurring; modules do not blur again.

Control states:

| Kind | Off | On |
|---|---|---|
| Connectivity buttons (inside the connectivity module) | dim circle (black 35 %), white glyph | solid colour circle, white glyph: airplane orange, mobile data green, Wi-Fi blue, Bluetooth blue, hotspot green, nearby share blue |
| Standalone toggles (1x1, 2x1) | CC glass, white glyph | white fill (`Theme.tileOn`), glyph in the control's tint: rotation lock red, ringer-silent red, DND indigo, appearance black, night light orange, battery saver yellow-on-black, flashlight black |
| Action buttons (timer, calculator, camera) | CC glass, white glyph | n/a (momentary: press darkens to white 30 %) |
| Unavailable (no backend, e.g. no flashlight) | 40 % opacity, no tap | |

State change: fill cross-fades 0.15 s; the glyph swaps with a 0.2 s
scale-through (0.8 -> 1.0) (est.). 2x1 toggles show title (`Theme.subheadline`
DemiBold) and value ("On", "Off", "Until 7:00") to the right of a 44 pt
glyph circle.

### 4.5 Controls catalogue (page 1)

| Control | Glyph (own art) | Tap | Long press | Locked |
|---|---|---|---|---|
| Airplane | plane silhouette | toggle `Network.airplaneMode` (turns Wi-Fi/BT off, restores them when off) | expand connectivity | allowed |
| Mobile data | 4 rising bars | toggle `Network.cellularEnabled` | expand connectivity | allowed |
| Wi-Fi | arcs + dot | toggle `Network.wifiEnabled` | expand connectivity | allowed |
| Bluetooth | rune-like B | toggle `Bluetooth.enabled` | expand connectivity | allowed |
| Media | artwork + transport | play/pause/prev/next | expand media (4.7) | allowed (no app launch) |
| Rotation lock | circular arrow around a padlock | toggle `ShellState.rotationLocked` | none | allowed |
| Ringer | bell (slashed when silent) | toggle `Audio.silentMode` | none | allowed |
| Do Not Disturb (2x1) | crescent moon | toggle `ShellState.doNotDisturb` | expand: options "1 hour", "Until this evening", "Until I leave" (later), "Settings..." | allowed |
| Brightness (1x2) | sun, rays lengthen with level | drag | expand brightness (4.6) | allowed |
| Volume (1x2) | speaker + 0..3 waves, slashed at 0 | drag | expand volume (4.6) | allowed |
| Flashlight | torch | toggle `Flashlight.on` | expand: 4-step intensity slider (when backend supports levels) | allowed |
| Timer | stopwatch | launch Clock app (timer tab) | expand: preset durations (P2) | hidden |
| Calculator | keypad grid | launch Calculator | none | hidden |
| Camera | camera body | launch Camera | none | hidden (P2: allowed when a lock-safe camera exists) |
| Appearance | half-filled circle | toggle `ShellState.darkMode` | none | allowed |
| Night light | sun-moon | toggle `Display.nightShift` | none | allowed |
| Battery saver | battery outline | toggle `ShellState.lowPowerMode` | none | allowed |

App-launching controls write `ShellState.launchOrigin` (the control's rect in
scene coordinates) and `launchingAppId` before `AppModel.launch`, so the app
zooms out of the control. Controls hidden while locked leave their grid cell
empty (no reflow) so muscle memory holds.

### 4.6 Sliders

Collapsed slider: 1x2 capsule, 68 x 152.

| Behaviour | Spec |
|---|---|
| Fill | from the bottom, white (`Theme.tileOn`), flat top edge; when the fill height is within one radius of the top, its top corners round off to follow the capsule |
| Drag | relative: `value = v0 - dy / trackHeight` (the finger does not need to be on the fill); updates the service on every move |
| Tap without drag | no value change (no jump to finger) |
| Over-drag past 0 or 1 | the slider stretches along its long axis: `scaleY = 1 + 0.12 x rb(o, 152)/152`, anchored at the opposite end; width narrows by the same factor x 0.25. Release: `slider.release` spring back |
| Haptics | `impact(Rigid)` once when the value arrives at 0 or 1; **no intermediate detents** |
| Glyph | 26 pt, centred horizontally, 18 pt above the bottom; colour dark grey (`#4D4D52`) while covered by the fill, white otherwise, switching when the fill top passes the glyph centre |
| Volume glyph states | 0 or muted: slashed speaker; (0, 0.33): 1 wave; [0.33, 0.66): 2 waves; >= 0.66: 3 waves |
| Brightness glyph | sun whose rays lengthen from 2 pt to 4.5 pt with the value |
| Minimum brightness | 0.01 (never fully black) |
| Readout | none while collapsed |
| Press hint | while pressed (before a drag starts) scale 1.0 -> 1.04 with `cc.press`; long press 0.4 s expands |

**Expanded brightness** (long press): platter 320 x 440 pt centred on screen;
a tall slider 112 x 300 pt centred near the top; below it a row of three
56 pt circular toggles with labels: Appearance (dark mode), Night light,
Auto-brightness (disabled until a sensor backend exists). Title above the
slider: "Brightness" (`Theme.headline`, white).

**Expanded volume**: same platter; tall slider; below it the output device
row ("Phone speaker", headphones, Bluetooth devices from services) as a
list of 44 pt rows with a check mark on the active output (P2 until the audio
service exposes outputs).

### 4.7 Connectivity and media modules

**Connectivity collapsed (2x2)**: four 56 pt circles in a 2x2 grid, 13 pt
padding, centred: airplane (top-left), mobile data (top-right), Wi-Fi
(bottom-left), Bluetooth (bottom-right). A tap on a circle toggles it; long
press on a circle or the module background expands.

**Connectivity expanded**: platter 320 pt wide, height to content (max
`H - 200`), at the module's position animated to x = m, y = 100. Content: a
2-column grid of six entries, each a 56 pt circle with a two-line label right
of it (title `Theme.subheadline` DemiBold white; value `Theme.footnote` white
60 %): Airplane Mode / Off; Mobile Data / technology; Wi-Fi / network name;
Bluetooth / On or device name; Hotspot / Off or "n devices"; VPN / Not
Connected. Tapping the Wi-Fi or Bluetooth label (not the circle) drills into a
list: a back chevron + title row, then networks / devices as 48 pt rows with
signal glyph and a check mark on the connected one, a spinner while scanning,
"Settings..." as the last row. Drill-in slides horizontally (push from the
right, `snappy`).

**Media collapsed (2x2)**: padding 16 pt. Artwork 48 x 48 pt, radius 10, top-
left (placeholder: note glyph on dim square). Output button ("Play on"), 28 pt
circle, top-right (P2). Title (`Theme.subheadline` DemiBold) and artist
(`Theme.footnote`, 60 %) under the artwork, one line each; text that overflows
scrolls (marquee) after a 1.5 s pause, with an 8 pt fade mask at both edges
so glyphs are never cut hard. Bottom row: previous / play-pause / next glyphs
(22 / 28 / 22 pt) evenly spread, 18 pt above the bottom edge. Nothing
playing: title "Not Playing", transport at 30 % opacity and inert.

**Media expanded**: artwork 72 pt, title + artist, scrubber (4 pt track,
elapsed/remaining times in `Theme.caption2`), transport (28 / 36 / 28 pt), a
volume slider (horizontal, 6 pt track), output row. Tapping the artwork opens
the player app (unlocked only).

### 4.8 Long-press expansion mechanics

1. Touch down on an expandable module: press hint starts - the module scales
   toward 1.06 with `cc.press` (it "leans" toward its expanded state), glyph
   unchanged.
2. Finger moves > 10 pt before 0.4 s: hint reverts; the drag goes to the
   slider (sliders) or to the CC close drag (others).
3. At 0.4 s: `Haptics.impact(Medium)`; the module becomes the expanded
   platter. Geometry springs (`cc.expand`) from the module rect to the platter
   rect (x, y, width, height interpolated, content laid out at final size and
   scaled - never relayout per frame). Expanded content fades in over the
   second half of the spring.
4. Everything else: opacity -> 0.15, scale -> 0.96, input disabled.
5. Collapse: tap outside the platter, swipe up outside it, or the back action
   of a drilled-in list returns to the platter first. The spring runs back to
   the module rect; a second tap outside closes CC.
6. A finger still down after expansion may slide straight onto a control in
   the platter (e.g. into the tall slider) and drag it without lifting (P1).

### 4.9 Locked behaviour

CC opens on the lock screen. App-launching controls are hidden (cells stay
empty). Connectivity, sliders, media transport, toggles work. Expanded lists
work, except "Settings..." rows which are hidden. Edit mode is unavailable.

### 4.10 Pages (P2)

Additional pages below page 1: page 2 = media (full-size player), page 3 =
connectivity (all radios, large). A vertical column of page glyphs (16 pt,
white 50 %, current 100 %) sits at x = W - 18, vertically centred on the grid.
Tapping a page glyph or dragging vertically **starting on that column** pages
with `snappy` (page = full grid height). Generic swipe-up on empty space keeps
closing CC (avoids an ambiguous gesture).

### 4.11 Edit mode (P2)

Enter with the edit button or a 0.6 s long press on empty space. Modules show a
22 pt "minus" badge at their top-left and (if resizable) a resize corner at
bottom-right; dragging a module moves it, others reflow with `snappy`; an
"Add a control" capsule at the bottom opens a gallery sheet of all controls by
group (Connectivity, Display, Sound, Apps, Accessibility). Tap empty space or
the edit button to finish. Layout persists in
`~/.config/tessera/controlcenter.json` (ignored when `TESSERA_EPHEMERAL=1`).

### 4.12 Appearance, accessibility, edge cases

- Light and dark: the veil is dark in both (overlay material); module glass is
  white 16 % (light) / 12 % (dark); text and glyphs on glass are white in both.
- Every control: accessible role (Button / CheckBox / Slider), name, value
  ("Wi-Fi, on, Home"), and an accessible action for long press ("More").
- Reduce Motion: no stagger, no scale; modules cross-fade with the veil; the
  expansion cross-fades (`Motion.fast`) instead of zooming.
- The volume / brightness HUD (section 7) must never appear while CC is open.
- Opening CC while the keyboard is up: CC covers it; the app keeps focus;
  closing CC restores the keyboard state untouched.
- Rotation: CC follows `ShellState.orientation`; landscape uses 6 columns
  (est.) and the status row stays at the top.

---

## 5. Home indicator and bottom-edge gestures

Travel, thresholds and release velocity for these gestures are revised in
`gestures-home-bar.md` (edge strip, classification cone, release table, pause
lift guard, velocity tracking, current vs target). Where the numbers differ,
that document wins until both are reconciled after tuning on the FP4.

### 5.1 Home indicator

| Property | Value |
|---|---|
| Size | 134 x 5 pt capsule (radius 2.5) |
| Position | centred, bottom edge 8 pt above the screen bottom |
| Shown | while an app is visible and the shell is idle; hidden on the home screen and while locked (the lock screen draws its own) |
| Colour | adaptive: white over dark content, black 82 % over light content. Sample the mean luminance of the 160 x 20 pt area behind it; go dark above 0.62, light below 0.48 (est.); cross-fade 0.25 s |
| Opacity in normal apps | 100 %, always (no idle dimming) |
| Full-screen apps | shown when the app enters full screen, fades out (0.3 s) after 3 s without touches in the bottom 60 pt; any touch in the bottom 60 pt fades it back in; the gesture works whether it is shown or not |
| During gestures | fades out with the card (`opacity = 1 - min(1, d / 40)`) and is hidden while the switcher is open |

Optional (P2, needs a client hint): "deferred edge" for games - while the
indicator is hidden in full screen, the first swipe only reveals it, a second
swipe within 3 s performs the gesture.

### 5.2 Gesture start and classification

Touch-down inside the bottom 24 pt strip, anywhere along the width. After
10 pt of total travel the gesture is classified once:

| Condition (at 10 pt) | Class |
|---|---|
| `abs(lateral) > 1.25 x up` and `up < 50 pt` and a window is active or recent | **quick switch** (5.6) |
| otherwise, `up > 0` | **home family** (5.3) |
| moving down | ignored (no reachability) |

### 5.3 Home family: the card under the finger

From touch-down the active app window is drawn as a card (same pixels, only
transformed; the client never relayouts). With `d` = upward distance and `l`
= lateral offset of the finger:

| Quantity | Mapping |
|---|---|
| Scale `s(d)` | `t = clamp(d/320, 0, 1)`; for `d <= 320`: `1 - 0.38 x (1 - (1-t)^2)`; beyond: `0.62 - 0.27 x clamp((d-320)/300, 0, 1)` (min 0.35) |
| Vertical position | anchor rule: the point of the card that was under the finger at touch-down stays under the finger vertically while `s >= 0.62`; above that the card rises at 0.8 x finger speed. (The current `yOf(d) = 0.3 d + 0.8 max(0, d - 260)` is an acceptable approximation.) |
| Horizontal | centre x follows `0.95 x l` |
| Corner radius | 0 -> `displayCornerRadius` (36 pt) over the first 40 pt, then scales with `s` but never below 22 pt on screen |
| Home screen behind | visible from the first point; it sits at scale 0.94 and fades from 0.6 to 1 opacity as `d` grows to 200 pt (homescreen reads `switcherProgress`) |
| Switcher hint veil | blur + dim of the home screen: 0 for `d < 120`, ramps to 0.4 by `d = 300`; jumps (spring `smooth`) to 1 when the switcher arms (5.4) |
| `switcherProgress` | `clamp(d / 160, 0, 1)` while dragging, 0 on release |

### 5.4 Pause detection (switcher arming)

The switcher arms when the finger stops, not after a fixed wait:

- `d >= 70 pt`, and either
  - the finger speed drops from >= 400 pt/s to < 60 pt/s within 60 ms (a hard
    stop: arm immediately), or
  - the speed stays below 60 pt/s for 100 ms (a gentle stop) (est.).
- On arming: `Haptics.impact(Light)`, the card flies (`snappy`, inheriting its
  velocity) to its switcher slot (6.1), neighbour cards slide in from the left
  (`snappy`), veil -> 1, `switcherProgress = 1`.
- After arming the card keeps following the finger loosely: lateral 0.95 x,
  vertical rubber-banded upward (`rb(up, 260)`), and dragging back down grows
  it toward full size (scale x up to 1.4 at 140 pt below the pause point).
- Moving more than 90 pt further up after arming disarms (cards slide out,
  veil back to the hint level): the user decided on home.

### 5.5 Release decisions (home family)

Let `v` = upward release velocity, `vl` = lateral release velocity, `d` = up
distance, `l` = lateral offset, `armed` = switcher armed.

| Order | Condition | Outcome |
|---|---|---|
| 1 | `armed` and (`d < pauseD - 60` or `v < -250`) | back into the app |
| 2 | `armed` and `v > 900` | home |
| 3 | `armed` | switcher |
| 4 | **arc**: `abs(vl) > 500`, `abs(vl) > abs(v)`, `sign(l) == sign(vl)`, `abs(project(l, vl)) > 0.5 W`, and a neighbour exists in that direction | quick switch to the neighbour (5.6 commit) |
| 5 | `v < -250` | back into the app |
| 6 | `v > 250` and `d > 40` | home |
| 7 | `abs(v) <= 250` and `d >= 110` | switcher |
| 8 | otherwise | back into the app |

Outcomes:

- **Home**: the card flies into its home-screen icon rect
  (`Registry.object("homescreen").iconRect(appId)`) with `appClose`, seeded
  with the release velocity in x, y and scale; corner radius morphs to the icon
  radius; at 20 % size the card cross-fades into the icon. Without an icon rect
  (other page, launched from search): shrink to 0.3 at screen centre and fade.
  `ShellState.goHome()` at commit time.
- **Back into the app**: card springs to full size (`appLaunch`), radius to 0.
- **Switcher**: see 6.
- Keyboard focus stays with the app until the outcome is "home" or "switcher".

### 5.6 Quick switch (horizontal along the bottom edge)

| Aspect | Spec |
|---|---|
| Hero | the current app card follows the finger 1:1 laterally; y fixed |
| Scale | `1 - 0.1 x min(1, abs(off) / (W + 20))` |
| Radius | 0 -> card radius over the first 12 pt |
| Neighbour | enters from the side the finger moves away from, `W + 20 pt` from the hero's centre, mirrored scale; finger right -> the **previous** (older) app from the left; finger left -> the newer app (only exists after a previous quick switch) |
| No neighbour | rubber band: `rb(off, W, 0.45)` |
| Commit | neighbour exists, `sign(project(off, vl)) == direction`, `abs(project(off, vl)) > 0.5 (W + 20)`, and `abs(off) > 20 pt` or `abs(vl) > 400` |
| Commit animation | hero continues off-screen and the neighbour lands at rest with `snappy`, both seeded with `vl`; `Haptics.selection()`; activation happens when the spring settles, input already goes to the incoming app |
| Order freeze | the stack order is snapshotted at the first quick switch and kept for 3 s after the last switch (or until a home / switcher gesture), so repeated flicks walk back through history instead of toggling between two apps |
| Grab mid-flight | a new touch in the strip while the switch settles takes over whichever app is nearer its rest position |

### 5.7 Bottom-edge gestures from the home screen

The home gesture area is enabled on the home screen too (unlocked, no
overlay open, setup done):

| Gesture on home | Result |
|---|---|
| Swipe up and pause (5.4 thresholds, no app card) | switcher opens: cards rise from below the screen (each card from y + 240 pt, `snappy`, 25 ms stagger per index, est.), veil -> 1, focus on the most recent app |
| Quick flick up | no switcher; the home screen returns to page 1 / closes an open folder / leaves edit mode (homescreen reacts to a "home pressed while home" signal, task H-1) |
| Swipe right along the edge | the most recent app slides in from the left exactly like 5.6 (the home screen plays the hero role and slides right) |
| Swipe left along the edge | rubber band, nothing |

### 5.8 Other overlays and the bottom edge

- CC, NC or search open: a bottom-edge swipe up closes that overlay (the
  overlay owns it; already working) and never goes through the home gesture.
- Keyboard up in an app: the home gesture works unchanged (the strip lies
  over the keyboard's bottom row padding; the keyboard must keep 24 pt of
  non-key padding below its last row).
- Locked: the bottom edge belongs to the lock screen (unlock).

### 5.9 Interruptions (must all work)

- Grab the card while it zooms into its icon: continues from its current pose.
- Grab the app while it launches from an icon: the launching card becomes the
  hero (switcher, home, quick switch all available).
- Tap an icon while the previous app is still closing: the new launch starts
  immediately from the tapped icon.
- Start a quick switch while a previous one settles.
- Reduce Motion: every outcome jumps to its end state with a 150 ms cross-fade;
  the gesture still tracks the finger (direct manipulation is not "motion").

---

## 6. App switcher

### 6.1 Layout

Cards are the app windows at a uniform scale. Order: the **newest app is the
rightmost card and on top**; older apps stack to the left, increasingly
compressed (they hide behind newer ones).

| Metric | Value (FP4) |
|---|---|
| Card scale `k` | 0.66 (est.; measured 0.687 of a full-height screen in the reference figure, Tessera windows are 807 pt tall) -> card 259 x 533 pt |
| Focus slot centre | x = 0.567 W = 223 pt, y = 0.49 H = 417 pt (measured) |
| Card centre for relative position `q` (q = 0 focus, q > 0 newer / to the right, q < 0 older / to the left) | `x(q) = 223 + cardW x f(q)` with `f(q) = 0.76 q` for `q >= 0`; `0.26 q` for `-1 <= q < 0`; `-0.26 - 0.10 (abs(q) - 1)` for `q < -1` (measured: newer neighbour +0.76 card widths, older neighbour -0.26, deeper cards pile up). Smooth the knot at 0 over +-0.15 so scrolling has no velocity jump (est.) |
| Card y | same for all cards |
| Card scale by position | `k x (1 - 0.03 x min(2, max(0, -q)))` (older cards very slightly smaller) |
| Visible depth | cards with `q < -3.2` are not drawn |
| Corner radius | 26 pt on screen (est.) |
| Shadow | each card casts a soft shadow onto the card to its left: offset x -4 pt, blur 24 pt, black 30 % (est.) |
| Depth dim | cards with `q < 0` get a black overlay of `0.12 x min(2, -q)` (est.) |
| Label | above each card's top-left: app icon 28 pt (`AppIcon`), 8 pt gap, app name `Theme.subheadline` DemiBold white, single line elided; baseline 10 pt above the card; opacity `map(q, -1, -1.5, 1, 0)` (labels of piled cards fade out); labels are never scaled |
| Background | home screen + wallpaper blurred (overlay material, full strength) and dimmed; the dock is hidden |

Initial focus:

- Opened from an app (pause or `switcherOpen = true` while an app is
  visible): focus = the **previous** app (index 1); the current app sits at
  `q = +1`, 37 % visible at the right edge. One tap switches back.
- Opened from the home screen: focus = the most recent app (index 0); nothing
  to its right.
- Only one app: it is the focus, from either entry.
- No apps: the switcher still opens over the blurred home screen with the
  label "No recent apps" (`Theme.headline`, white 60 %, centred); a tap or
  swipe anywhere goes home (est.).

### 6.2 Scrolling

- Horizontal drag anywhere on the row (8 pt threshold, more horizontal than
  vertical) scrolls. The card under the finger tracks the finger 1:1, so the
  scroll speed is `1 / (cardW x f'(q))` of the grabbed card.
- Release: `project(scroll, velocity)` with d = 0.998, snapped to the nearest
  integer focus index, spring `snappy` seeded with the velocity.
- Bounds `[0, n-1]`, rubber band beyond (`rb(o, cardW)`).
- A touch on a moving row stops it and does nothing else (no tap fires).

### 6.3 Closing a card

- Vertical drag on a card (more vertical than horizontal at 8 pt): the card
  follows the finger 1:1 upward; downward it rubber-bands (`rb(dy, 100)`).
- Close when `project(-dy, -vy) > 0.5 x cardH` (upward). The card flies off
  the top with the release velocity (`smooth`, no fade), then the window is
  closed (`AppWindowModel.close`). Neighbours close the gap with `snappy`.
- Not closed: the card springs back (`snappy`).
- Several cards can be flicked at once with several fingers (P2).
- Closing the last card returns home.
- Accidental close protection: a closed app's window removal is deferred
  3.5 s (existing `undismissMs`) only for the switcher bookkeeping; the client
  receives close immediately.

### 6.4 Leaving the switcher

| Action | Result |
|---|---|
| Tap a card | it becomes the hero and zooms to full screen (`appLaunch`), other cards slide outward horizontally by 0.3 W and fade, veil fades (`smooth`) |
| Tap empty background | home: cards scale to 0.92 and fade, veil fades, front card flies to its icon if visible |
| Bottom-edge swipe up (> 60 pt or > 500 pt/s) | home, same as above |
| Power key | lock (switcher closes without animation) |
| `ShellState.switcherOpen = false` from elsewhere | home |

`ShellState.switcherOpen` is true from the moment the switcher settles open
until a leave action starts.

---

## 7. Volume and brightness HUD (OSD)

### 7.1 Triggers

| Source | HUD |
|---|---|
| Hardware volume keys (each press = 1/16 step in the Audio service; hold auto-repeats every 100 ms after 400 ms, est.) | volume HUD |
| Hardware / dev brightness keys | brightness HUD |
| Brightness or volume changed by CC, Settings, the HUD's own drag, or automatic adjustment | **no HUD** |
| Any change while `ccOpen` or `powerMenuOpen` | no HUD (CC sliders show the change) |
| Silent-mode switch, rotation lock change | toast (7.4) |

### 7.2 Geometry

The HUD is a vertical capsule next to the physical keys (side from the device
profile; FP4: right).

| State | Size | Edge inset |
|---|---|---|
| Compact (key presses) | 10 x 148 pt, radius 5 (est.) | 6 pt from the screen edge |
| Expanded (finger on it) | 48 x 180 pt, radius 24 (est.) | 12 pt |

Vertical centre: aligned with the middle of the volume key pair
(`Session.device.volumeKeysCenterY`, new profile key; FP4 estimate 235 pt,
generic fallback 0.35 H) (est.). Expanded growth is horizontal only, toward
the screen centre, so the level under a finger never shifts.

Colours: track = dark glass (black 35 % over a thin material); fill = white
92 % in both appearances (est.); in expanded state a speaker glyph (16 pt) sits
12 pt above the bottom, dark over the fill, white over the track. A small red
slashed-bell badge (14 pt) appears at the top of the expanded capsule while the
ringer is silent.

### 7.3 Behaviour

- Appear: slides in from the edge (x offset `width + inset` -> 0) and scales
  in y from 0.8, `bouncy`.
- Level changes animate the fill with `snappy`.
- Pressing up at 100 % (or down at 0 %): the capsule stretches 6 % along its
  length away from the limit and springs back (`slider.release`); a single
  `impact(Rigid)` per limit arrival.
- Touch: the capsule expands (`cc.press`); dragging changes the level
  relative to the touch-down value, 1:1 over the capsule height; past the ends
  it rubber-bands like the CC sliders. Unmuting: any drag above 0 clears mute.
- Hide: 1.5 s after the last key press or 2.0 s after the finger lifts;
  slides out with `smooth`. While a finger is on it, it never hides.
- Swipe away: a horizontal flick toward the edge hides immediately.

### 7.4 Toasts

Capsule centred horizontally, top edge at `statusBarHeight + 6 pt`, height
40 pt, padding 16 pt, glyph 18 pt + 8 pt gap + text `Theme.subheadline`
DemiBold; light glass in light mode, dark glass in dark mode. Silent mode on:
red slashed bell, "Silent mode"; off: bell, "Ringer on". Rotation lock:
"Orientation lock on/off". Appear `bouncy` (y from -20 pt, scale 0.9),
auto-hide after 2.0 s, swipe up or tap dismisses. A new toast while one is
visible replaces the text with a 6 % pulse.

### 7.5 Accessibility

The HUD announces "Volume 50 percent" (polite, coalesced). Reduce Motion:
fade in/out only. The HUD sits at z 80: above CC and banners, below the power
sheet and keyboard.

---

## 8. Power-off sheet

### 8.1 Trigger and dismissal

- Open: power key long press (600 ms, `HardwareKeys.longPressMs`), or the CC
  power button. `Haptics.impact(Medium)` on appear.
- Dismiss: Cancel button, power key short press (cancel; the press does not
  also lock), 60 s without touches (est.), or an incoming call (call UI wins).

### 8.2 Layout (FP4)

Background: everything below blurs (overlay material at full strength) and
dims (black 45 %). The status bar is hidden.

| Element | Geometry |
|---|---|
| Power slider | track x 48 .. W - 48 (297 pt), height 72 pt, top at `statusBarHeight + 32` = 76 pt; capsule, dark glass (white 16 %) |
| Knob | 64 pt white circle, inset 4 pt; glyph: power symbol 30 pt in red (`Theme.red`) |
| Label | "slide to power off", `Theme.title3` (20 pt) white, centred in the track area right of the knob; shimmer: a 112 pt wide soft-edged light sweeps left to right every 2.4 s (text base opacity 0.5, peak 1.0) (est.) |
| Restart | capsule button under the power slider, same width, height 52 pt, 16 pt gap, label "Restart" |
| Emergency slider | same track style, top at 0.62 H (528 pt); knob red with a white handset glyph; label "Emergency call" |
| Cancel | 64 pt glass circle with a cross glyph, centred, bottom at `H - 56`; label "Cancel" (`Theme.footnote`) 8 pt below the circle |

No title text above the slider.

### 8.3 Slider behaviour

- The knob follows the finger 1:1 horizontally (clamped to the track); the
  track starts at the knob and gets shorter as it moves; the label stays where
  it is and the knob covers it.
- While the power knob moves, the other controls fade
  (`clamp(1 - progress / 0.6)`) and the screen darkens (black `0.6 x progress`);
  both come back as the knob springs home.
- `Haptics.selection()` when progress crosses 0.9 (armed) and when it falls
  back below 0.86.
- Release: commit if progress >= 0.9, or if `project(x, vx) >= 1.1 x travel`
  and progress > 0.35. Otherwise the knob springs home (`snappy` with the
  release velocity).
- Commit (power): `Haptics.impact(Heavy)`; all other elements fade out
  (0.25 s); the screen fades to black (0.5 s) with a small white spinner in the
  centre; then `PowerController.powerOff()`. Restart button: same sequence,
  `reboot()`. Emergency: `requestEmergency()` and hand over to the call UI.
- Touches outside the controls do nothing (no accidental dismiss).

### 8.4 Motion

Open: veil `smooth` 0 -> 1; power slider drops in from 40 pt above with
`bouncy`; restart, emergency and cancel rise 20 pt and fade in with 40 ms
stagger. Cancel reverses it with `smooth`. Reduce Motion: fades only.

---

## 9. System search

### 9.1 Entry and exit

| Entry | Notes |
|---|---|
| Pull down on the home grid (not from the top strip) | homescreen writes `searchProgress` 1:1 (travel 140 pt, est.) and `searchOpen` on release (`project > 70 pt`) |
| Tap the "Search" pill above the dock | opens with `smooth` |
| Hardware keyboard typing on home (P2) | opens with the typed character in the field |

| Exit | Notes |
|---|---|
| Cancel button | |
| Tap the empty backdrop below the results | |
| Bottom-edge swipe up | (works today) |
| Dismiss drag: drag the header or an empty area up | projected < 0.5 closes |
| Launching a result | search closes while the app zooms in |
| Lock | closes without animation |

Search is never available on the lock screen.

### 9.2 Visual progression

With `p` = shown (0..1): backdrop blur and dim `map(p, 0, 0.6, 0, 1)`; header
slides from y - 40 pt and fades in over `p 0..0.5`; the results area fades in
over `p 0.4..1`. The home grid scales 1 -> 0.94 behind (homescreen reads
`searchProgress`/`searchOpen`). The keyboard is requested as soon as opening
starts (field focus at `p > 0`), so it rises together with the field.

### 9.3 Header

| Metric | Value |
|---|---|
| Field | x 16 .. (W - 16 - Cancel width - 12), top at `statusBarHeight + 4`, height 36 pt, radius 10 pt, fill white 16 % on the veil |
| Magnifier glyph | 17 pt, 8 pt from the left, white 60 % |
| Text | `Theme.body` (17 pt) white; placeholder "Search" white 60 % |
| Clear button | 17 pt filled circle with a cross, 8 pt from the right, only when text is non-empty; tap clears and keeps focus |
| Cancel | `Theme.body` white text button, 16 pt from the right edge |
| Return key | labelled "Go"; launches the top hit, or the first row when there is no top hit; with an empty field it does nothing |

Placement note: the newest reference guidance prefers search fields near the
bottom for reach; system search keeps the field at the top (current Tessera)
for now. A bottom-docked variant is a P2 experiment.

### 9.4 Zero-query state (empty field)

1. **Suggestions**: 8 apps in 2 rows of 4 on one glass platter (icons 56 pt,
   labels `Theme.caption1`), ranked by `score = sum over launches in the last
   14 days of 0.5^(age_days / 3)`, plus +1 for apps launched within +-1 h of the
   current time of day on 3 or more previous days (est.). Ties: alphabetical.
   Fallback with no history: dock apps, then alphabetical.
2. **Recent searches**: up to 5 queries the user committed (pressed Go or
   activated a result), newest first, 44 pt rows with a clock glyph; section
   header with a "Clear" text button. Stored in
   `~/.local/share/tessera/search-recents.json` (not when ephemeral). Tapping a
   recent fills the field.
3. Nothing else. (No settings shortcuts in the zero-query state.)

### 9.5 Results

Searching starts on every keystroke. Sections, in order (a section is omitted
when empty):

| Order | Section | Rows | Max rows before "Show More" |
|---|---|---|---|
| 1 | Top hit (no header text, just the row) | the single best match when its score >= the strong-match threshold | 1 |
| 2 | Calculation / conversion (if not already the top hit) | `12*7+3 = 87`, `5 km = 3.11 mi` | 1 |
| 3 | Applications | app rows | 4 |
| 4 | Settings | deep links, subtitle = path ("Settings > Network") | 3 |
| 5 | Contacts | name, subtitle = phone or email; avatar with initials | 3 |
| 6 | Files (P2) | recent documents by name | 3 |
| last | Web | "Search the web for "query"" | 1 |

Section header: `Theme.headline` white, 16 pt left
inset, 20 pt above the platter, 8 pt below; "Show More" / "Show Less" text
button at the right (white 60 %) when the section has more rows.

Rows: one glass platter per section (radius 16 pt (est.), white 12 %);
row height 52 pt (single line) / 60 pt (with subtitle); icon 36 pt (apps:
rounded tile; settings: 36 pt grey rounded tile with white glyph; contacts:
circular avatar); title `Theme.body`, subtitle `Theme.footnote` white 60 %;
separators inset 64 pt, 0.5 pt, white 15 %. Top hit row: 76 pt, icon 52 pt,
title `Theme.title3` DemiBold. The part of the title that matches the query is
drawn at full white, the rest at 85 % (est.) - a subtle, own emphasis.

Ranking (per candidate, higher wins): exact name 100; name prefix 90; word
prefix inside the name 75; acronym of words ("cc" -> Control Center) 65;
substring 50; keyword / generic name / comment match 40; fuzzy (one typo,
query >= 4 chars) 30. App rows add `min(20, 4 x launches in 14 days)`.
Strong-match threshold for the top hit: 55 (current engine). Calculation
results score 200 when the whole query is a valid expression.

### 9.6 Interaction

- Rows highlight (white 10 %) on press; activate on release (2.2 rules).
- Activating an app: write `launchOrigin` = the row icon's rect and
  `launchingAppId`, then launch; the app zooms from the icon.
- Settings rows open the Settings app at the deep link; contacts open the
  Contacts app on that contact; the calculation row copies the result
  (`notification(Success)`, toast "Copied").
- Scrolling the results hides the keyboard; the results list bottom inset
  follows `keyboardHeight` with `smooth`.
- No results: "No Results" (`Theme.headline`, white 60 %) centred 80 pt below
  the header, then the web row.
- Long queries elide in the web row ("Search the web for "a very lo...""). The
  field scrolls horizontally.
- Clearing the field returns to the zero-query state without animation.

### 9.7 Accessibility

Results announce section and kind ("Top hit, Calculator, app"); "Show More" is
a button; hardware keyboard: Up/Down moves a visible selection through rows,
Enter activates, Escape closes (P2). Reduce Motion: the overlay fades.

---

## 10. Current Tessera vs spec

Observed with the prebuilt trunk binaries (`build/bin/tessera-shot`, mock
mode, FP4 profile, 2026-12-01). Screenshots referenced below were written to
`/tmp/spec-overlays/` while writing this spec (not committed).

### 10.1 BROKEN now (observed by running)

| # | Where | Observed | Expected |
|---|---|---|---|
| B1 | `modules/controlcenter` tiles + `modules/core` icon resolver | DND, appearance, flashlight and timer tiles render **empty**; the brightness slider has **no sun glyph** (`cc.png`, `cc-dark.png`). The committed `modules/controlcenter/screens/cc.png` still shows them, so this is a regression. Cause: `IconResolver::find` treats names as absolute paths and checks them with `SafeFile::isRegular`, which uses POSIX `open()` and cannot open Qt resource paths; CC passes `":/qt/qml/Tessera/ControlCenter/assets/*.svg"` to `Icon`. Introduced by core commit f0a49b4 ("bound client-supplied image paths"). | every CC glyph visible |
| B2 | `modules/osd/qml/Osd.qml` | Dragging the CC brightness slider pops the **brightness HUD over Control Center** (it covered the volume slider and battery-saver tile in `cc-slider-drag.png`): the OSD shows on any `Display.brightnessChanged` not caused by its own pill. | no HUD while CC is open; brightness HUD only for hardware/dev keys (7.1) |
| B3 | `modules/appswitcher` `homeGesture` | On the home screen, **swipe up and hold does nothing**; the switcher is unreachable from home (`homeGesture.enabled` requires `AppWindowModel.activeWindowId >= 0 || busy`). Scripted check: `expect switcherOpen true` failed. | switcher opens (5.7) |
| B4 | same | On the home screen, **swiping right along the bottom edge does nothing** (`expect appVisible true` failed). | most recent app slides in (5.7) |
| B5 | `modules/search` (focus) / harness | Opening search (pill tap, or forced open) and then tapping the field never raises the keyboard in tessera-shot (both xvfb and software backends): `Qt.inputMethod.visible` and `ShellState.keyboardVisible` stay false. It may be a harness limitation (window activation), but there is no test proving the keyboard rises, and search without a keyboard is unusable. | keyboard visible within 0.5 s of opening (9.2) |

### 10.2 Status bar (`modules/statusbar`)

Exists: cutout-aware ears, clock, call pill (green, mm:ss), privacy dots,
DND / rotation / alarm / location / airplane indicators, own glyphs, battery
colour precedence, fade with CC pull, hidden in full screen, `tapped()` and
`callPillTapped()` signals, adaptive-foreground properties.

Wrong / missing:

- Battery percentage is text beside the glyph ("82 %"); spec: inside the body
  (3.3).
- Technology label ("LTE") shown even with Wi-Fi connected; spec: only without
  Wi-Fi (3.2).
- Rotation lock, alarm and airplane-as-extra indicators sit in the right ear;
  spec: rotation/alarm only in the CC status row, airplane replaces the bars,
  DND / location beside the clock (3.2).
- Call pill replaces the clock with a separate green capsule; spec: capsule
  behind the clock, optional alternating duration (3.5).
- `tapped()` is not connected in `shell/Main.qml`; `backdropLuminance` is
  never bound, so a light wallpaper top gives white-on-white (3.4, 3.8).
- No overflow policy (3.2).

### 10.3 Control Center (`modules/controlcenter`)

Exists: one interruptible spring, top-right pull with projection, rubber band,
swipe-up / tap-empty close, veil blur ramp, connectivity 2x2 with long-press
expansion and Wi-Fi/Bluetooth drill-in lists, media module, rotation / DND /
appearance / night-light toggles, brightness / volume sliders, flashlight /
timer / calculator / camera / battery-saver tiles, app tiles hidden when
locked, launch origin for app tiles.

Wrong / missing:

- Grid metrics: margin 20 pt, gap 12 pt, unit 79 pt; spec 36.5 / 16 / 68 (4.3).
- Shapes: 1x1 tiles are rounded squares (radius 20) and small-row tiles are a
  5-column row of 61 pt squares; spec: 1x1 circles, 2x1/1x2 capsules, 2x2
  radius 30, all on one 4-column grid (4.4).
- No CC status row and no chrome row (edit, power button) (4.3).
- No ringer (silent) toggle; DND is a 1x1 instead of a 2x1 with title/value.
- On-state style: standalone toggles use solid colour fills (red / indigo /
  orange); spec: white fill with tinted glyph (4.4).
- Opening choreography is one group scaling from the top-right; spec: row
  stagger, per-module scale from 0.86 (4.2).
- No press hint before long press; only connectivity expands; sliders, media
  and DND have no expanded state (4.6-4.8).
- Sliders: quarter-step haptic detents (spec: none), a percentage readout on
  press, whole-slider scale 1.06 (overlaps neighbours) instead of over-drag
  stretch (4.6).
- Media title is cut mid-glyph before the marquee starts ("Morning Driv");
  needs an edge fade mask (4.7).
- Pages and edit mode do not exist (P2).

### 10.4 Home indicator and gestures (`modules/appswitcher`)

Exists: card follows finger (scale / translate / radius), pause -> switcher
with haptic, velocity-based release, interruptible springs everywhere,
quick switch with frozen stack and 3 s timeout, launch / close zooms with icon
rects and centred fallback, splash for slow clients, reduce-motion snapping,
adaptive indicator colour, 13 scripted e2e gestures + 44 QML tests.

Wrong / missing:

- Gestures disabled on the home screen (B3, B4).
- No arc switch: an up-then-sideways fling is classified "home" at 10 pt and
  can only end home / back / switcher (5.5 row 4).
- Pause detection is a fixed 150 ms timer with 6 pt tolerance; spec reacts to
  the deceleration (5.4).
- Indicator dims to 42 % after 3 s in every app; spec: 100 % in normal apps,
  auto-hide only in full screen, where Tessera instead hides it permanently
  (5.1).

### 10.5 App switcher (`modules/appswitcher`)

Wrong / missing (`switcher.png`, `home-paused.png`):

- Card scale 0.62 and focus at screen centre; spec 0.66 and 0.567 W (6.1).
- Opened from an app, the current app is the centred focus with nothing to its
  right; spec: previous app in focus, current app peeking at the right (6.1).
- Spacing is symmetric-ish (0.78 card step, 0.55 beyond) with +6 pt y and
  scale steps; spec: asymmetric (+0.76 right, -0.26 left, piling), same y.
- Card radius equals the display radius (36 pt) at card scale, which looks
  over-rounded; spec 26 pt on screen.
- No card shadows, no depth dim, no empty state.

### 10.6 OSD (`modules/osd`)

Exists: pill at the key side, drag to change, rubber band, silent badge,
toasts for silent mode / rotation lock, grow while keys held.

Wrong / missing: B2; the pill appears in its large state (48 x 200 pt, grown
x 1.12) on the first key press and covers home icons (`osd.png`), spec:
compact 10 x 148 until touched (7.2); vertically centred on the screen rather
than on the keys (needs a device-profile key); `Haptics.selection()` on every
key press (spec: none); no limit stretch on key presses at 0 / 100 %.

### 10.7 Power (`modules/power`)

Exists: long-press sheet with blur, power and emergency sliders with spring
knob, armed haptic, flick commit, Restart, Cancel, logind calls.

Wrong / missing (`power.png`): "Power" heading (remove); knob glyph black
(spec red); no label shimmer; no commit sequence (fade to black + spinner);
Cancel is a full-width white capsule (spec: glass circle + label); no idle
timeout; power-key cancel behaviour to verify; emergency slider position.

### 10.8 Search (`modules/search`)

Exists: interruptible spring pull and dismiss, blurred backdrop, field +
Cancel, top hit, Applications / Settings / Contacts sections, safe calculator
and unit conversion, web row, suggestions row (4 apps), recents with Clear,
calculation copy with haptic, keyboard inset following.

Wrong / missing: B5; zero-query shows a "Settings" section (Wi-Fi, Bluetooth,
Mobile Network) - remove (9.4); suggestions are 4 apps, spec 8 ranked by
recency-weighted launches; no per-section limits / "Show More"; no match
emphasis; no "No Results" state; return-key label; large gap between the top
hit and the next section.

---

## 11. Implementation tasks

Each task is scoped to one directory. Sizes: S < 1 day, M 1-3 days, L > 3
days. "Acceptance" lists the tests / screenshots / scripted checks that must
exist and pass (`scripts/test.sh` green, no QML warnings).

### P0 - broken or core to the feel

**C-1 (modules/core, S, owner: architect) - Icon resolver accepts Qt resource
paths.** In `IconResolver::find` (or the image provider), accept names
starting with `:/` or `qrc:/` and read them with `QFile` (size-capped like
`SafeFile`); keep the regular-file check for filesystem paths.
Acceptance: QtTest that `image://tessera/icon/:/qt/qml/Tessera/ControlCenter/assets/moon.svg?color=ffffff`
returns a non-null image; CC screenshot shows all glyphs. (Spec B1.)

**CC-1 (modules/controlcenter, S) - Glyph regression guard.** Add a test that
every `CCTile`/`CCSlider` glyph `Image` reaches `Image.Ready` (expose the
inner Image via objectName `glyphImage`). Until C-1 lands, load module SVGs
with a local tinted `Image` (`qrc:` URL + `MultiEffect` colorization) instead
of `Icon`. Regenerate `cc.png`, `cc-dark.png`. (Spec B1, 4.5.)

**OSD-1 (modules/osd, S) - HUD only for hardware keys.** Show the brightness
HUD only from `HardwareKeys` brightness events (dev F-keys); never from
`Display.brightnessChanged`. Suppress every HUD while `ShellState.ccOpen` or
`powerMenuOpen`. Acceptance: tst_osd cases - (a) `ccOpen = true`,
`Display.brightness = 0.3` -> `osdHud.visible == false`; (b) brightness change
from Settings path -> no HUD; (c) volume key while CC open -> no HUD, volume
still changes. Screenshot `cc-brightness-drag.png` in controlcenter screens
shows no HUD. (Spec B2, 7.1.)

**SW-1 (modules/appswitcher, M) - Bottom-edge gestures on the home screen.**
Enable `homeGesture` when unlocked, setup complete, home visible and no
overlay open. Swipe up + pause opens the switcher with cards rising from below
(focus = most recent app, 6.1); flick up emits the "home while home" request
(H-1; until then: no-op); swipe right along the edge brings the most recent
app in as a quick switch. Acceptance: new gesture scripts
`tests/gestures/home-hold-switcher.json` (expect `switcherOpen: true`),
`home-quick-switch.json` (expect `appVisible: true`, `foregroundAppId` = most
recent), `home-flick.json` (expect `appVisible: false`, `switcherOpen: false`)
registered in CMakeLists; QML tests for the empty-history case (no apps:
"No recent apps" label, tap returns). (Spec B3, B4, 5.7.)

**SW-2 (modules/appswitcher, M) - Switcher layout to spec.** Card scale 0.66,
focus slot (0.567 W, 0.49 H), asymmetric `f(q)` positions with smoothed knot,
same y for all cards, older-card scale/dim, 26 pt radius, shadows, labels with
fade for piled cards; initial focus = previous app when opened from an app.
Acceptance: tst cases asserting card centres for 4 windows at rest (within
1 pt of the 6.1 formula), initial focus index (1 from app, 0 from home);
screenshots `switcher.png`, `switcher-dark.png`, `switcher-from-home.png`.
(Spec 6.1-6.4.)

**SR-1 (modules/search, S) - Keyboard rises with search (prove or fix).**
Add an e2e script `tests/search-keyboard.json` run by ctest through
tessera-shot: tap the home Search pill, wait 600 ms,
`{"expect": {"searchOpen": true, "keyboardVisible": true}}`. If it fails
because of the harness, file the harness fix (window activation) in
`docs/core-requests/search.md` and add a QML test that `searchInput.activeFocus`
is true within one frame of `searchOpen = true`; if it fails in the shell,
fix the focus path. (Spec B5, 9.2.)

**SH-1 (shell, S, owner: architect) - Wire status bar signals.** Bind
`StatusBar.backdropLuminance` to the sampled luminance of the top 44 pt of the
current backdrop (wallpaper on home/lock, 0 behind apps); route
`StatusBar.tapped()` to `scrollToTop()` of the topmost shell surface that
offers it (search results, NC). Acceptance: tst_shell case with a white
wallpaper -> `statusBar` foreground is dark; screenshot
`statusbar-light-wallpaper.png`. (Spec 3.4, 3.8.)

### P1 - fidelity of what users touch most

**CC-2 (modules/controlcenter, L) - Grid, shapes and page-1 arrangement.**
4-column grid (u 68, g 16, margin computed), circles / capsules / radius-30
squares, the default arrangement of 4.3 (adds Ringer 1x1 writing
`Audio.silentMode`, DND as 2x1 with title/value), on-state styles of 4.4,
hidden app controls keep their cell. Acceptance: tst asserts geometry of each
module (x/y/w/h) on the FP4 profile and that `ringerTile` toggles
`Audio.silentMode`; screenshots `cc.png`, `cc-dark.png`, `cc-locked.png`.

**CC-3 (modules/controlcenter, M) - CC status row and chrome row.** Own row of
glyphs built from Services (carrier text, bars, Wi-Fi, indicators omitted
from the main bar, battery % + glyph). Power button: needs
`ShellState.powerMenuOpen` write permission for controlcenter (core-request in
`docs/core-requests/controlcenter.md`; until granted, hide the button). Edit
button hidden until CC-8. Acceptance: tst that the row shows
`rotationLockIndicator` when `ShellState.rotationLocked`; screenshot `cc.png`.

**CC-4 (modules/controlcenter, M) - Opening choreography and press hint.**
Row-staggered reveal per 4.2, overshoot behaviour, press hint growth toward
1.06 for expandable modules, cancel on 10 pt movement. Acceptance: tst at
`ccProgress = 0.3` asserts row 0 opacity > row 3 opacity; screenshot
`cc-pull-40.png`, `cc-pull-mid.png`; reduce-motion test (no scale, cross-fade).

**CC-5 (modules/controlcenter, M) - Slider behaviour and expanded sliders.**
Remove quarter detents and readout, add over-drag stretch with
`slider.release`, glyph rules, expanded brightness (with appearance / night
light toggles) and expanded volume (output list stub). Acceptance: tst drag
past the top asserts `sliderTrack` scaleY > 1 during the drag and 1 after
settle, exactly one `Rigid` haptic recorded; long-press on brightness
expands (`ccExpanded` visible); screenshots `cc-brightness-expanded.png`.

**CC-6 (modules/controlcenter, M) - Media module to spec.** Layout of 4.7,
edge-fade marquee, "Not Playing" state, expanded player (scrubber, transport,
volume). Acceptance: tst with `Media.hasPlayer = false` shows "Not Playing" and
inert transport; screenshot `cc-media-expanded.png`.

**SW-3 (modules/appswitcher, M) - Arc switch and deceleration-based pause.**
Release rule row 4 of 5.5; pause detection per 5.4 (hard-stop immediate arm,
gentle-stop 100 ms). Acceptance: gesture scripts `arc-right.json` (up 120 pt
then right 220 pt in 250 ms -> foreground = previous app) and `hard-stop.json`
(fast up then hold 70 ms -> `switcherProgress` 1 before release); existing
13 scripts still pass.

**SW-4 (modules/appswitcher, S) - Home indicator visibility rules.** No idle
dimming in normal apps; full-screen auto-hide after 3 s and reveal on touch in
the bottom 60 pt; luminance hysteresis. Acceptance: tst - after 5 s in a
normal app `homeIndicator.opacity == 1`; with `appFullscreen` the indicator is
visible at t = 0, hidden at t = 3.5 s, visible again after a press at y = H - 30.

**SB-1 (modules/statusbar, M) - Item set and layout to spec.** Percentage
inside the battery body (knock-out), technology label only without Wi-Fi,
airplane replaces bars, DND / location beside the clock, rotation / alarm
removed from the main bar, overflow policy, call pill behind the clock.
Acceptance: tst cases for each rule (`technology.visible` false with Wi-Fi
connected; `rotationLockIndicator` absent from the bar; overflow with all
indicators on a 320 pt-wide profile drops `technology` first); screenshots
`statusbar-home.png`, `statusbar-app-light.png`, `statusbar-lowbattery.png`,
`statusbar-call.png`.

**OSD-2 (modules/osd, M) - Compact / expanded HUD and key alignment.**
Geometry of 7.2, compact on key presses, expanded on touch, limit stretch,
no key haptics, hide timings. Needs `volumeKeysCenterY` in the device profile
(core-request C-2); fall back to 0.35 H. Acceptance: tst - after one
`volumeUp` the pill width is 10; on press it becomes 48; at volume 1.0 another
`volumeUp` records one `Rigid` haptic; screenshots `osd-volume.png`,
`osd-volume-held.png`, `osd-volume-dark.png`.

**PW-1 (modules/power, M) - Power sheet to spec.** Layout of 8.2 (no heading,
red glyph knob, shimmer, round Cancel), commit sequence (fade to black +
spinner before `powerOff()`), 60 s idle cancel, power-key cancel without lock.
Acceptance: tst - committing the power slider emits `powerOffRequested` only
after the fade (>= 500 ms), idle timer closes the sheet (use a test-settable
timeout), power short press while open sets `powerMenuOpen = false` and leaves
`locked` unchanged; screenshots `power-sheet.png`, `power-sheet-dark.png`,
`power-sheet-drag-mid.png`.

**SR-2 (modules/search, M) - Zero-query and result presentation.** Remove the
zero-query settings section; 8 suggestions with the recency score (engine:
`SearchEngine.suggestions(8)` using launch history - launch-count source is a
core-request already filed); per-section limits with Show More / Show Less;
match emphasis; "No Results"; "Go" return key; spacing per 9.5. Acceptance:
tst_searchengine cases for the score and section caps; tst_search - with an
empty query `quickSettings` is absent and `suggestions` has 8 delegates;
query "zzzz" shows `noResults` and the web row; screenshots `search.png`,
`search-results.png`, `search-dark.png`.

**C-2 (modules/core, S, owner: architect) - Tokens and profile keys.**
`Motion.ccExpand`, `Motion.ccPress`, `Motion.sliderRelease`; `Theme.cc`
(unit 68, gap 16, radii 34 / 30); device profile `volumeKeysCenterY`
(FP4 235 est., generic omitted); ShellState: allow controlcenter to set
`powerMenuOpen = true`; a `homePressedWhileHome` signal emitted by
`goHome()` when nothing is open (for H-1). Acceptance: existing core tests
plus a tst for the new signal.

### P2 - completeness

**CC-7 (modules/controlcenter, L) - Pages and page indicator** (4.10).
Acceptance: tst tapping page glyph 2 shows the full media page; swipe-up on
empty space still closes; screenshots `cc-page2.png`.

**CC-8 (modules/controlcenter, L) - Edit mode with persistence** (4.11).
Acceptance: tst removes a control, restarts the component, layout persists
(non-ephemeral temp config dir); screenshot `cc-edit.png`.

**SW-5 (modules/appswitcher, S) - Multi-finger card close and empty state
polish** (6.3). Acceptance: tst with two simultaneous touch points closing
two cards.

**H-1 (modules/homescreen, S) - React to "home while home".** On the core
signal from C-2: close a folder, leave edit mode, else animate to page 1.
Acceptance: tst on page 2 -> signal -> `homePage == 0`.

**SB-2 (modules/statusbar, S) - Additional pills** (recording red, hotspot
blue, background microphone orange) once services expose the states;
accessibility names/values for every glyph. Acceptance: tst for accessible
names.

**SR-3 (modules/search, M) - Files provider and keyboard navigation** (9.5
row 6, 9.7). Acceptance: tst_searchengine with a temp XDG data dir returns a
file row; tst Up/Down/Enter activates the second row.

**OSD-3 (modules/osd, S) - Toast restyle** per 7.4 (40 pt capsule, glass by
appearance, pulse on replace). Acceptance: screenshots `osd-toast.png`,
`osd-toast-dark.png`.

### Task summary

| ID | Module | Priority | Size | Spec |
|---|---|---|---|---|
| C-1 | modules/core | P0 | S | 10.1 B1, 4.5 |
| CC-1 | modules/controlcenter | P0 | S | 4.5, 4.6 |
| OSD-1 | modules/osd | P0 | S | 7.1 |
| SW-1 | modules/appswitcher | P0 | M | 5.7, 6.1 |
| SW-2 | modules/appswitcher | P0 | M | 6.1-6.4 |
| SR-1 | modules/search | P0 | S | 9.2 |
| SH-1 | shell | P0 | S | 3.4, 3.8 |
| CC-2 | modules/controlcenter | P1 | L | 4.3-4.5 |
| CC-3 | modules/controlcenter | P1 | M | 4.3 |
| CC-4 | modules/controlcenter | P1 | M | 4.2, 4.8 |
| CC-5 | modules/controlcenter | P1 | M | 4.6 |
| CC-6 | modules/controlcenter | P1 | M | 4.7 |
| SW-3 | modules/appswitcher | P1 | M | 5.4, 5.5 |
| SW-4 | modules/appswitcher | P1 | S | 5.1 |
| SB-1 | modules/statusbar | P1 | M | 3.1-3.5 |
| OSD-2 | modules/osd | P1 | M | 7.2, 7.3 |
| PW-1 | modules/power | P1 | M | 8 |
| SR-2 | modules/search | P1 | M | 9.4, 9.5 |
| C-2 | modules/core | P1 | S | 2.1, 4.3, 7.2 |
| CC-7 | modules/controlcenter | P2 | L | 4.10 |
| CC-8 | modules/controlcenter | P2 | L | 4.11 |
| SW-5 | modules/appswitcher | P2 | S | 6.3 |
| H-1 | modules/homescreen | P2 | S | 5.7 |
| SB-2 | modules/statusbar | P2 | S | 3.5, 3.9 |
| SR-3 | modules/search | P2 | M | 9.5, 9.7 |
| OSD-3 | modules/osd | P2 | S | 7.4 |

Ordering advice: C-1 / CC-1 and OSD-1 first (visible regressions), then SW-1
and SW-2 (they change how the switcher feels and are tested by e2e scripts),
then CC-2 before CC-3..CC-6 (they build on the new grid).
