# Apps: Camera, Photos, Music — functional specification

> **Removed in 0.7.6:** the built-in Music app (`apps/music`) was replaced by
> [v3ai/music](https://github.com/v3ai/music), preinstalled as `tessera-app-music`. The Music parts
> of this document are kept for history.

Status: clean-room spec, written for implementers who do not read the reference corpus.
Scope: `apps/camera`, `apps/photos`, `apps/music` (plus the Kit / shell requests they depend on).
Everything here is described in our own words. "Reference platform" means the phone OS whose
behaviour inspires Tessera. Numbers marked **(est.)** are engineering values chosen for Tessera where
the sources give none; all other numbers come from the reference material or from measuring the
current Tessera build.

---

## 0. Conventions used in this spec

* **Units**: points (pt) in the 393 x 807 pt app window (`KitTheme.screenWidth`, app area of the
  FP4). `y = 0` is the top of the app window (the shell status bar sits above it). The bottom 21 pt
  (`KitTheme.safeBottom`) is the home-indicator zone: nothing tappable there.
* **Springs** are written `(response s, damping)` = `KitSpring { response; dampingFraction }`.
  Existing presets: `smooth (0.50, 1.00)`, `standard (0.55, 0.825)`, `snappy (0.35, 0.90)`,
  `bouncy (0.50, 0.70)`, `gentle (0.80, 1.00)`, `interactive (0.15, 0.86)`. Where this spec names a
  new pair, define it as a local `readonly property var` in the app (e.g. `MediaMotion.qml`) and file
  a Kit token request if two apps need it.
* **Damping rule** (reference design guidance on fluid interfaces): a transition started by a
  *tap* has no momentum in its direction, so it uses damping 1.0 (no overshoot). A transition
  finished by a *flick* that carries momentum in the same direction gets damping ~0.8 so it settles
  with a slight give. Every gesture-ended animation receives the release velocity
  (`KitSpring.animateTo(target, velocity)`).
* **Gesture constants** used throughout:

  | Constant | Value | Notes |
  |---|---|---|
  | Touch slop (pan starts) | 10 pt | reference "hysteresis" for drags; direction is decided at this moment |
  | Axis lock | the axis with the larger travel at slop; locked for the rest of the gesture | |
  | Double-tap window | 300 ms, second tap within 40 pt (est.) | a single tap on a double-tap surface is delayed by this window |
  | Long press | 500 ms, cancelled by > 10 pt movement | context menus; 300 ms where noted |
  | Flick velocity | > 500 pt/s along the axis (est.) | commits a page / dismiss independently of distance |
  | Momentum projection | `KitMotion.project(pos, v, 0.998)` | pick the snap target from the projected end, not the finger position |
  | Rubber band | `KitMotion.rubberBand(offset, dimension, 0.55)` | past any limit |
* **Haptics**: `KitHaptics.selection()` = detents, toggles, mode changes; `impact()` = snaps,
  commits (shutter, lock); `notification("success"|"warning"|"error")` = outcomes.
* **objectNames** listed in backticks are the test contract: keep the existing ones, add the new.
* **Reduce motion** (`KitSettings.reduceMotion`): hero/zoom transitions become 200 ms cross-fades,
  parallax and animated backgrounds stop, springs jump (KitSpring does this already).
* **Text size** (`KitTheme.textScale`): labels in lists and the player scale; camera chrome and
  editor tool labels are capped at 1.3x so the viewfinder stays usable.

---

## 1. Overview and design intent

The three media apps are where people spend the most "touch time" on a phone, so their feel matters
more than their feature count.

* **Camera** is a single, black, full-window instrument. The viewfinder is the content; chrome is
  white glyphs on black, identical in light and dark. Launch-to-shutter must be immediate, every
  control is reachable by the right thumb, and the only things that move are the things the finger
  moves (mode strip, zoom dial, exposure handle).
* **Photos** is a continuous, zoomable space: a dense grid you can pinch between densities, a viewer
  that grows out of the tapped thumbnail and can be thrown back into it, and an editor that never
  touches the original file.
* **Music** is a library plus a persistent player. The mini player rides above the tab bar on every
  page; it expands into a full, always-dark, artwork-coloured Now Playing card that can be pulled
  down from anywhere.

Common rules: content first, chrome recedes; one finger always tracks 1:1; every release hands its
velocity to a spring; nothing blocks on I/O (thumbnails, covers and captures are asynchronous);
`TESSERA_MOCK=1` renders all of it with no hardware.

---

## 2. Camera (`apps/camera`)

### 2.1 Screen layout (portrait, 393 x 807)

All chrome is drawn on solid black (`cameraChrome`, Kit request 8). The viewfinder frame changes
height per aspect and springs between geometries.

| Element | objectName | Geometry (pt) | Notes |
|---|---|---|---|
| Top bar | `topBar` | y 0–60, full width | black; glyph buttons 44 x 44 targets, 24 pt glyphs, centres at x 42 / 196.5 / 351 |
| Flash button | `flashButton` | left slot | glyph: lightning bolt; struck-through when off; yellow fill disc behind when on (est. 30 pt) |
| Options chevron | `optionsButton` (new) | centre slot | small up/down chevron that opens the options strip (2.7) |
| Grid / aspect / timer | `gridButton`, `timerButton`, `aspectButton` (new) | inside the options strip | moved out of the top bar (P1); until then keep current placement |
| Viewfinder frame, 4:3 | `frame` / `viewfinder` | x 0, y 60, 393 x 524 | photo default |
| Viewfinder frame, 1:1 | same | x 0, y 125.5, 393 x 393 | centred inside the 4:3 area; black bars above/below |
| Viewfinder frame, 16:9 photo | same | x 0, y 0, 393 x 699 | top-aligned; bottom chrome overlays it on a 60 % black scrim |
| Viewfinder frame, video | same | x 0, y 0, 393 x 699 | 9:16 portrait video; same overlay rule |
| Zoom control | `zoomPill` | centred, bottom edge 14 pt above frame bottom (est.) | 2.4 |
| Mode strip | `modeCarousel` | y 640–676 (centre 658), full width | 2.2 |
| Shutter | `shutter` | 76 x 76, centre (196.5, 730) | centre = 807 − 21 − 18 − 38 |
| Last-capture thumbnail | `thumbnail` | 50 x 50 (est.), centre (56, 730) | radius 10 (est.), 1 pt white 35 % border |
| Flip camera | `flipButton` | 48 x 48 circle (est.), centre (337, 730) | fill white 16 %; glyph 26 pt |
| Recording timer pill | `recPill` / `recTimer` | centred, y 16, h 28, radius 6 | replaces the top bar content while recording |
| Toast / notices | `toast` | centred above the mode strip | black 60 % capsule, 13 pt white |

Width varies on other devices: frame width = window width, heights follow the aspect; the bottom
control block is fixed at 223 pt; the top bar at 60 pt.

### 2.2 Modes carousel

**Modes (left to right)**: `TIME-LAPSE` (P2), `VIDEO`, `PHOTO` (default, launch mode), and
nothing else in P0/P1. Square is no longer a mode: it becomes the 1:1 *aspect* of Photo (2.7),
matching the newer reference layout where aspect ratio is a setting, not a mode. The current
`mode_square` objectName is kept as an alias that sets Photo + 1:1 for one release so old tests can
be migrated.

Order rationale: Video sits left of Photo on the reference platform; people swipe right from Photo
to reach Video.

| Property | Value |
|---|---|
| Label style | uppercase, 13 pt, DemiBold, letter-spacing +1.0 pt, white |
| Selected label | `KitTheme.yellow` |
| Spacing | label centres are `labelWidth/2 + 26 + nextWidth/2` apart (content-sized, est. 26 pt gap) |
| Edge fade | labels fade over the outer 40 pt of the strip (est.); labels more than 1.5 steps away are at 0 % |
| Hit target | each label 44 pt tall, its text width + 16 pt |

**Gestures**

* Horizontal pan **anywhere on the viewfinder** or on the strip (single finger, axis-locked
  horizontal at 10 pt slop) moves the strip 1:1: one mode step per `stepWidth * 2.4` pt of finger
  travel (current factor, keep). Past the first/last mode: rubber band (factor 0.3).
* Release: target = the mode nearest the *projected* strip position, limited to **one step** from
  the mode at gesture start. A flick > 500 pt/s in a direction always tips one step.
* Tap a label: select it.
* Disabled while recording, during a self-timer countdown and while the zoom dial or exposure handle
  is being dragged.
* Strip spring: `snappy (0.35, 0.90)`; haptic `selection()` when the selected index changes
  (once per change, not per frame).

**Transition between modes**

1. On index change, freeze the last viewfinder frame (`grabToImage` or the backend's last frame).
2. The frame geometry springs to the new aspect: `smooth (0.50, 1.0)` on `y` and `height`.
3. The frozen frame is blurred (GL: radius 32 px est.) or, on the software renderer, covered by a
   60 % black scrim; it cross-fades back to live once the backend reports the new configuration
   (min 150 ms, max 600 ms est.).
4. The shutter colour changes (white disc for Photo, red disc for Video) with a 150 ms colour fade.
5. Zoom is preserved if the new mode supports it, else clamped.

### 2.3 Shutter

| Part | Photo | Video idle | Video recording |
|---|---|---|---|
| Outer ring | 76 pt, 4 pt white stroke | same | same |
| Gap | 3 pt black | same | same |
| Inner shape | white disc 62 pt | red disc 62 pt | red rounded square 28 pt, radius 6 |
| Press | inner scale 0.88, ring scale 0.96, `snappy` | same | same |

* **Photo capture fires on release** of a press shorter than 350 ms (hold threshold, est.). Tap
  feedback: shutter "blink" — a black overlay over the frame goes to 85 % within 40 ms and springs
  back to 0 with `snappy` (replace the current white flash: a white flash reads as a flash firing).
  Haptic `impact()` on capture.
* After the file is written, the thumbnail swaps to the new image with a pop: scale 0.6 → 1.0,
  `bouncy (0.5, 0.7)`, opacity 0 → 1.
* **Rapid taps** queue captures (max 3 outstanding, est.); each gets its own file name (already
  implemented by reserving names).
* **Hold-to-record (P1)**: in Photo mode a press held ≥ 350 ms starts a video recording without
  changing modes. While held: the inner disc turns red and shrinks to 54 pt; a lock target (a
  44 pt ring with a small padlock glyph) fades in at the flip-button position. Dragging the finger
  right beyond 70 % of the distance to the lock target "locks" (haptic `impact()`): the shutter
  becomes the stop button (rounded square) and a small white still-capture button (44 pt) appears
  where the thumbnail was. Releasing *without* locking stops and saves the clip. The frame does not
  change aspect for these clips (they are recorded at the current photo framing).
* **Self-timer**: 3 s or 10 s. Tap shutter → large countdown digits centred in the frame (thin
  weight, 120 pt est., white with 30 % black shadow), each new digit pops 1.4 → 1.0 with `bouncy`;
  inner disc red while counting; tap shutter again cancels (haptic `selection()`).
* Shutter disabled (40 % opacity) when no camera is available.

### 2.4 Zoom

**Preset buttons** (`zoomPill`, children `zoom<N>`):

* Presets come from the backend: `1` always; `2` when `maxZoom ≥ 2` (hardware or digital stills);
  `0.5` (P2) only when a second back camera with a wider field of view is detected — switching to it
  changes the device, not a crop.
* Capsule: black 35 % fill, height 40 pt (est.), padding 4 pt, button spacing 6 pt.
* Unselected button: 28 pt circle, black 50 %, label e.g. `2` (11 pt DemiBold white).
* Selected button: 36 pt circle, label with a multiplication sign, e.g. `1×` (12 pt DemiBold
  yellow). When zoom is between presets the nearest-below button shows the live value, e.g. `1.4×`
  (one decimal; integers without decimals).
* Tap a preset: zoom springs there (`snappy`), haptic `selection()`.

**Zoom dial (P1)**: long-press (300 ms) on the capsule, or a horizontal drag that starts on it,
opens a dial:

* An arc-shaped ruler, 393 pt wide, 96 pt tall (est.), rising from the bottom of the frame, on a
  black 50 % gradient. Ticks every 0.1×, longer ticks at presets with their labels; a fixed yellow
  centre needle; the current value above the needle (15 pt DemiBold yellow).
* Mapping is logarithmic: `log2(zoom)` changes by `−dx / 120 pt` (est.), so 1× → 2× is the same
  travel as 2× → 4×. Clamp to `[minZoom, maxZoom]` with rubber band.
* `selection()` haptic when crossing a preset.
* Release: the dial stays 1.5 s (est.), then fades and collapses (`smooth`); any touch on it
  restarts the timer.

**Pinch** on the viewfinder: `zoom = startZoom × pinchScale`, clamped with rubber band, shows the
dial while active (P1; P0: show the live value in the selected button). Two-finger pinch must not
also move the mode strip (`maximumPointCount: 1` on the swipe handler — already so).

**Digital vs hardware**: hardware zoom when the backend reports it; otherwise digital for stills
only (preview scaled, saved photo cropped). Video has no digital zoom and hides presets above the
hardware maximum (current behaviour, keep).

### 2.5 Focus and exposure

* **Tap** inside the frame (not on a control): focus + metering at that point.
  * Yellow square, 72 x 72 pt (est.), 1.5 pt stroke, with 5 pt tick marks at the middle of each
    side pointing inward. Appears at scale 1.4 → 1.0 with `(0.30, 0.75)` and opacity 1.
  * Haptic `selection()`.
  * After 1.2 s without interaction the square dims to 50 %; after 4 s (est.) it fades out. While
    dimmed the exposure handle is still draggable.
* **Exposure handle**: a vertical 1 pt yellow line 112 pt long, 10 pt to the right of the square
  (left if the square is within 60 pt of the right edge), with a 20 pt sun glyph that slides on it.
  The line segments are only drawn while dragging; at rest only the sun is visible.
  * **Drag vertically anywhere in the frame** while the square is visible (axis-locked vertical):
    `EV = startEV − dy / 56 pt` (est.: 56 pt of finger travel per EV), clamped to −2 … +2 EV; the
    sun glyph moves 28 pt per EV along the 112 pt line. The square does not move.
  * `selection()` haptic when crossing 0 EV.
  * Exposure bias resets on mode change, camera flip, or a new tap elsewhere.
* **Long press** (600 ms) in the frame: focus and exposure **lock**. The square appears larger
  (scale 1.25) and pulses twice (1.25 → 1.0 → 1.1 → 1.0, `bouncy`), a yellow capsule with black
  text `LOCKED` (12 pt DemiBold) appears centred 12 pt below the frame top. Haptic `impact()`. Lock
  persists through captures; a tap elsewhere unlocks (capsule fades out).
* Backend: `focusAt(x, y)` exists; add `setExposureBias(ev)` and `setLocked(bool)` to both
  viewfinder backends (mock records the values).

### 2.6 Front / back flip

* Tap `flipButton`: haptic `selection()`, the glyph rotates 180° (`bouncy`).
* The frozen frame rotates about the vertical axis (Y) 0 → 90° with `(0.25, 1.0)`; at 90° the
  device switches and the frozen image is mirrored; it continues 90° → 180° (i.e. presented as 0°)
  while blurred/dimmed, then cross-fades to live when the new stream runs.
* Front preview is mirrored; front captures are saved un-mirrored (est. default; a "Mirror front
  camera" setting is P2).
* Zoom resets to 1×; flash resets to off if the front device has none.
* Disabled (hidden) when there is only one camera.

### 2.7 Top bar and options strip

* **Flash** cycles Off → Auto → On on tap (`selection()` haptic). In video mode it is the torch:
  Off ↔ On. Hidden when unsupported.
* **Options chevron (P1)**: tapping it (or swiping up on the frame by > 40 pt, vertical axis-lock)
  slides a strip of option buttons over the mode strip (`snappy`); the mode strip fades out. Contents
  for Photo: Flash, Aspect (`4:3` / `1:1` / `16:9`, a text button), Timer (Off / 3 s / 10 s),
  Grid (on/off). Video: Torch, Grid. Each is a 44 pt target with a 24 pt glyph and a 11 pt caption
  under it showing the current value. Tapping the chevron again, swiping down, or taking a photo
  closes it.
* Settings persist across launches (`QSettings` in the app's config dir): aspect, grid, timer.
  Flash persists; mode does not (always launch in Photo).
* **Grid**: two vertical and two horizontal lines at thirds of the frame, white 35 %, 0.5 pt (est.).

### 2.8 Last-capture thumbnail and capture review (P0)

The thumbnail must take people to the photo they just took. Today it calls `xdg-open`, which does not
reach Tessera Photos (see 5.1 broken list). Spec:

* Thumbnail shows the newest capture of the Camera folders (photo or a video *poster frame*, never a
  generic glyph). Empty state: dark rounded square with no glyph.
* **Tap** opens the **capture review** inside Camera (`captureReview`, new): a full-window black
  viewer that grows from the thumbnail rect to the fitted photo with `(0.42, 0.90)`.
  * Contains the captures in the Camera folders, newest first; swipe horizontally to page (same
    paging rules as the Photos viewer, 4.7).
  * Pinch / double-tap zoom (same as Photos; reuse a local copy of `ZoomPhoto.qml` until the Kit
    `ZoomView` exists).
  * Swipe down (≥ 90 pt or > 500 pt/s) flies the photo back into the thumbnail with
    `(0.45, 0.80)`; tapping a `Done`/back button does the same with `(0.42, 1.0)`.
  * Bottom bar (white on black): Share (placeholder until the share service exists), Delete
    (confirm action sheet "Delete Photo", deletes the file; Photos will rescan), and `All Photos`
    (opens Tessera Photos once the shell supports launching an app with a file; hidden until then).
  * Videos show a play button and play inline with QtMultimedia (P1; P0 shows the poster frame).
* The viewfinder keeps running underneath only on GL; on the software renderer stop the preview
  while review is open.

### 2.9 Video recording

* Start: shutter in Video mode. Haptic `impact()`. The shutter morphs to the rounded square
  (`snappy`); thumbnail, mode strip, options and flip fade out (150 ms); the top bar is replaced by
  the timer pill: red fill, white text, `0:00` (m:ss; `h:mm:ss` after an hour; tabular digits),
  a 6 pt white dot blinking at 1 Hz (opacity 1 ↔ 0.3).
* Stop: shutter again (or app background / quit — finalise and save). Haptic `impact()`. Elements
  fade back; thumbnail pops with the poster frame.
* While recording: zoom (hardware only) and torch remain available; mode swipe is disabled; tap to
  focus works.
* Low storage: refuse to start below 200 MB free (est.) with a toast; stop at 50 MB free.

### 2.10 Orientation (P2)

The layout never rotates. When the device is held in landscape (accelerometer via core request),
glyphs, the zoom labels, the thumbnail image and the timer digits rotate in place by ±90° with
`smooth`, and captures are saved upright. Until a sensor API exists, captures are always portrait.

### 2.11 Lifecycle, permissions, errors

* Sensor stops when the window is hidden, unexposed or `backgrounded`; a recording finalises; a
  countdown cancels (implemented; depends on compositor request 6 to work on the device).
* No camera / permission denied: frame shows the "No camera available" state (`noCamera`), shutter
  disabled, modes still swipeable.
* Capture failure: toast "Couldn't save photo" + `notification("error")`; the reserved name is
  released.
* Mock mode: captures go to a fresh temporary directory **per process** (not a shared
  `$TMPDIR/tessera-camera-mock` that leaks between runs and tests).

### 2.12 Accessibility, dark mode, haptics summary

* Chrome is identical in light and dark (black + white + yellow + red).
* Accessible names: "Take photo" / "Record video" / "Stop recording", "Flash, auto", "Switch
  camera", "Last photo", "Zoom 1×"; mode strip items expose "Photo, selected".
* Volume-up/down hardware keys act as a shutter when the app is foreground (P2, needs a shell key
  forwarding API).
* Haptics: mode change, preset zoom, focus tap, flash/timer/grid toggle = `selection()`; capture,
  record start/stop, lock = `impact()`; failure = `notification("error")`.

---

## 3. Photos (`apps/photos`)

### 3.1 Structure

* Tabs (Kit `TabBar`, `tabBar`): **Library** (`list`-style glyph), **Albums** (stacked-squares
  glyph), **Search** (P2, magnifier). Tapping the current tab pops to root, then scrolls to the
  newest photos.
* The tab bar slides away (`snappy`) when the viewer opens, during selection (replaced by the
  selection bar) and on pushed pages that have their own toolbar.
* **Tab bar background must be opaque enough to hide content** (`chromeFill`, 94 %): see broken
  list — content currently shows through.

### 3.2 Library: All Photos grid

| Property | Value |
|---|---|
| Columns (zoom levels) | **3, 5 (default), 9, 13** (est.) for a 393 pt width; scale with width: columns chosen so cell ≈ 130 / 78 / 43 / 30 pt |
| Cell | square, aspect-fill crop of the photo, centred |
| Gap | 2 pt at 3 columns, 1 pt at 5, 1 pt at 9, 0.5 pt at 13 (est.) |
| Order | oldest top-left → newest bottom-right; opens scrolled to the **bottom** |
| Top | large title `Library` with a subtitle under it (13 pt secondary): the date span of the rows currently visible, e.g. `14 Oct – 28 Nov 2025` |
| Footer | `220 Photos, 6 Videos` (15 pt secondary, centred, 24 pt above the level control) |
| Badges | favourite: 12 pt filled heart, bottom-left, 4 pt inset, white with 30 % shadow; video: duration `0:12` bottom-right 11 pt white |
| Level control | `levelControl`: `Years / Months / All`, floating capsule 250 x 36, centred, bottom 10 pt above the tab bar, material/chrome fill |
| Fast scroll (P2) | dragging the scroll indicator shows a date bubble `Oct 2024` to its left |

**Pinch between column levels (All only)**:

* Pinch is anchored: the photo under the pinch centroid stays under it during and after the change.
* While pinching, the grid scales continuously (visual scale = `pinchScale`, clamped 0.5–2.0 with
  rubber band beyond), with the next level's layout cross-fading in once `pinchScale` passes
  1.15 / 0.87 (est.).
* Release: the level is chosen from the projected scale (`scale × (1 + vScale × 0.15)`, est.):
  ≥ 1.25 → one level larger cells (fewer columns), ≤ 0.8 → one level smaller cells (more columns);
  otherwise spring back.
  Only one level per pinch. Spring `smooth (0.5, 1.0)`; haptic `selection()` on a level change.
* A pinch never changes Years / Months / All (current behaviour does; see 6.2). Those change by the
  level control or by tapping a card.

**Tap a cell** → viewer (3.6). **Long press** (500 ms) → context menu with a preview (3.5).

### 3.3 Years and Months

* **Years**: one card per year, newest at the bottom, full width minus 2 x 16 pt, height 220 pt
  (est.), radius 14 (est.), key photo aspect-filled, year in 28 pt Bold white bottom-left (16 pt
  inset) over a bottom gradient (black 0 → 45 %). Tap → Months, scrolled to January of that year
  (or the first month that has photos); the card zooms into the month grid (scale + cross-fade,
  `smooth`).
* **Months**: one card per month (single column, est.), 361 x 240 pt (est.), radius 14, key photo
  plus up to 3 smaller thumbnails along the right third (P2), title `October` 22 pt Bold white,
  subtitle `2025 · 34 photos` 15 pt white 80 %. Tap → All, scrolled so the first photo of that month
  is at the top of the viewport.
* Switching levels by the control keeps the time in view (already implemented; keep).
* Cards scroll under the nav bar; the collapsed nav bar has a solid chrome background (no ghosted
  large title over the cards — see 6.2).

### 3.4 Selection

* `Select` (top-right, `selectButton`) enters selection; it becomes `Cancel`. The title becomes
  `Select Items` / `3 Photos Selected`.
* Tap toggles a cell: selected cells show a 22 pt blue disc with a white check at the bottom-right
  (2 pt white ring), and a 20 % white veil.
* **Drag-select (P1)**: in selection mode a horizontal drag that starts on a cell selects (or, if the
  first cell was selected, deselects) every cell between the start cell and the cell under the
  finger in reading order. Moving vertically extends by rows. Autoscroll when the finger is within
  60 pt of the top/bottom of the grid, speed proportional to depth, up to 1200 pt/s (est.).
  `selection()` haptic per newly covered cell is too noisy: fire one per row instead.
* Selection bar (`selectionBar`) replaces the tab bar: Share (left), count label (centre),
  Add to Album / Favourite in a `…` menu, Delete (right, red). Delete asks "Delete 3 Photos" in an
  action sheet.

### 3.5 Context menu (grid long press)

* Preview: the photo at its own aspect, max 340 x 440 pt, radius 13, lifted (shadow), the rest
  blurred (GL) / dimmed (software).
* Items: Share, Favourite / Unfavourite, Add to Album…, Copy (P2), Delete (destructive). Tapping the
  preview opens the viewer.
* Haptic `impact()` when the menu appears.

### 3.6 Viewer

**Open (hero)**: the tapped cell's image grows from the cell rectangle to the fitted rectangle while
the background fades in; spring `(0.42, 0.90)`. The grid cell hides while its photo is out. The
full-resolution image cross-fades over the thumbnail when loaded. Tab bar slides away.

**Chrome** (`viewerTopBar`, `viewerBottomBar`):

| Element | Spec |
|---|---|
| Background | `KitTheme.background` (white / black) with chrome; **black** in both appearances when chrome is hidden |
| Top bar | 44 pt + translucent chrome fill. Left: back chevron (`viewerBack`). Centre: date `19 October 2025` (15 pt DemiBold) over time `00:36` (12 pt secondary) (`viewerTitle`). Right: `…` menu (Copy, Duplicate (P2), Hide (P2), Add to Album, Adjust Date (P2)) |
| Filmstrip (P1) | `viewerStrip`: 44 pt tall strip directly above the bottom bar; see below |
| Bottom bar | 49 pt + safe area. Five evenly spaced 44 pt glyph buttons: Share (`viewerShare`), Favourite heart (`viewerFavorite`), Info (`viewerInfo`), Edit (sliders glyph, `viewerEdit`, moved here from the top bar), Delete (`viewerDelete`, red) |
| Toggle | single tap anywhere on the photo toggles chrome (`smooth` fade, 0.25 s feel); the tap is delayed by the double-tap window |

**Paging**: horizontal pan (axis-locked) moves pages 1:1 with a 20 pt gap between pages (est.).
Release: go to the next/previous page if the projected offset passes half a page width or the
velocity exceeds 500 pt/s in that direction; otherwise snap back. Spring `(0.35, 1.0)`; at the
first/last photo rubber-band. Disabled while zoomed beyond 1.03× (the zoomed photo pans instead;
when its edge is reached, further pan does **not** hand over to paging within the same gesture;
a new gesture from the edge does — reference behaviour).

**Zoom**:

* Pinch anchored under the fingers (implemented). Max zoom: the scale at which one image pixel equals
  one screen pixel, times 2, but at least 3× and at most 12× (est.). Beyond max: rubber band,
  springs back on release `(0.38, 0.86)`.
* Below 1×: rubber band (factor ~0.45). Release below 0.75× with the fingers still closing
  (scale velocity < 0) → **pinch-to-close**: the photo flies to its grid cell like a swipe-down
  dismiss (P1). Otherwise spring to 1×.
* Double tap: if at 1×, zoom to `max(2.5×, aspect-fill scale)` centred on the tap point; else back
  to 1×. `selection()` haptic.
* Pan while zoomed has normal scroll deceleration (0.998) and rubber-bands at the edges.

**Dismiss by drag** (implemented; tune to these numbers):

* A downward pan (vertical axis-lock at 10 pt; only when not zoomed) detaches the photo: it follows
  the finger 1:1 in **both** x and y, scale = `1 − clamp(dy / 800, 0, 0.45)` (est.), background
  alpha = `1 − clamp(dy / 260, 0, 1)` (est.), chrome fades out within the first 40 pt. The grid with
  the tab bar becomes visible behind as the background fades (the tab bar slides back in
  proportionally — currently missing).
* Release: dismiss if `dy > 90 pt` or `vy > 500 pt/s` downward; the photo flies into its cell with
  `(0.45, 0.80)` carrying the release velocity. Otherwise it springs back with `(0.40, 0.80)` and
  chrome returns.
* If the cell is no longer on screen, the grid first scrolls (no animation) so the cell is visible;
  if impossible (deleted), the photo shrinks to 0.6 and fades.
* Upward pan: **Info panel (P1)** instead of rubber band. The photo slides up so its top third stays
  visible; a panel rises from the bottom following the finger, settling at 50 % height if released
  past 80 pt or > 500 pt/s upward. Panel contents (15 pt rows on a grouped background): weekday and
  date, time; file name; dimensions `4032 × 3024 · 12 MP`; file size; folder; albums the photo is
  in; `Add a caption` (P2). Pan down or tap the photo closes it. The Info button opens the same panel.

**Filmstrip (P1)**: thumbnails 30 x 44 pt (aspect-fill), 2 pt gaps; the current item expands to its
aspect width (44 x aspect, clamped 30–80 pt) with 4 pt extra margin each side, springing
`snappy` as the current page changes. Dragging the strip scrubs the viewer: the item under the
centre line becomes the current page immediately (no paging animation). Tap an item jumps to it.

**Delete in viewer**: confirm action sheet ("Delete Photo", destructive) → the photo scales to 0.9
and fades (`smooth`), the next photo (or the previous one if it was the last) slides in from the side.
Toast "Moved to Recently Deleted" (2 s). When nothing is left, the viewer closes.

**Favourite**: heart toggles filled/outline with a 1.0 → 1.25 → 1.0 pop (`bouncy`), `selection()`.

### 3.7 Editor

Entered from `viewerEdit`. Always **black** background and white chrome, in both appearances (the
photo's colours must be judged on neutral black).

**Layout**

| Region | Geometry (pt) | Contents |
|---|---|---|
| Top bar | y 0–52 | `Cancel` (17 pt white, left 16), centre: undo/redo arrows (P2), `Done` (17 pt DemiBold yellow, right 16). `Revert` (red, 15 pt) replaces the centre when the photo already had saved edits and nothing changed yet |
| Canvas | y 52 – (807 − 21 − 190) = 52–596 | photo aspect-fit with 16 pt side margin |
| Tool area | y 596–752 | depends on the selected tool (below) |
| Tool tabs | y 752–786 | three text tabs `Adjust` · `Filters` · `Crop`, 13 pt DemiBold uppercase, selected white, others white 45 %; `editTab0..2` |

Entry animation: the viewer photo moves into the canvas rect `smooth`; tools slide up 40 pt and fade
in. **Press and hold on the canvas** shows the original (unedited) image while held, with a small
`ORIGINAL` capsule at the canvas top (11 pt, black text on white 85 %).

**Adjust** (`adjustTools`):

* Tools, in a horizontally scrolling carousel that snaps the nearest tool to the centre:
  Auto, Exposure, Highlights, Shadows, Contrast, Brightness, Black point, Saturation, Vibrance,
  Warmth, Tint, Sharpness, Vignette.
* Each tool is a 44 pt circle (1.5 pt white 40 % ring) with a 22 pt glyph. A non-zero value draws a
  yellow arc on the ring proportional to `|value|/100` (clockwise from 12 o'clock for positive,
  counter-clockwise for negative) and replaces the glyph with the number (`+35`, 13 pt DemiBold).
* The centred tool's name is shown above the carousel (12 pt uppercase white 70 %).
* Below: a **ruler dial**, full width, 36 pt tall: ticks every 5 units, long ticks every 25, a fixed
  white centre needle; values −100…+100 (Vignette and Sharpness 0…100). Drag horizontally:
  1 unit per 2.4 pt (est.), with deceleration after release (0.996, est.). `selection()` haptic when
  passing 0 and at the ends. Double-tap the tool circle resets it to 0.
* Auto sets Exposure, Contrast, Highlights, Shadows, Saturation from the image histogram (the
  existing auto-enhance pass, decomposed); its own value (0…100) scales the result.
* Preview updates live at ≤ 30 fps on a screen-sized proxy (GL `ShaderEffect` for colour ops;
  software path: CPU on a 1/4-size proxy in a worker thread, est.). Full-resolution render happens in
  the image provider only (thumbnails/viewer), never on the UI thread.

**Filters** (`filterStrip`): a strip of 64 x 64 pt (est.) previews of the current photo with each
filter: Original, Vivid, Warm, Cool, Dramatic, Faded, Mono, Ink, Sepia (our own names), caption under
each (11 pt uppercase). Selected preview has a 2 pt yellow border (est.). Below, an intensity dial
0…100 (default 100) with the same ruler.

**Crop** (`cropTools`):

* The crop box is shown with white L-shaped corner handles (20 pt arms, 3 pt thick) and short edge
  handles (20 x 3 pt) at the middle of each side; a thirds grid (white 30 %) appears only while
  dragging. Outside the box: black 60 %.
* Drag a corner or edge: resizes (respecting the aspect lock). Drag inside: pans the *image* under
  the box. Pinch inside: zooms the image under the box.
* 0.6 s (est.) after the last drag ends, the box and image spring together so the box is centred
  and as large as fits the canvas (`smooth`).
* **Straighten dial** under the canvas: −45°…+45°, a tick per degree, long ticks every 15°, value
  label `0°` above the needle; `selection()` at 0°. The image rotates around the box centre and
  scales up just enough that the box never shows empty corners.
* Buttons row (above the dial): Rotate 90° counter-clockwise, Flip horizontal, Aspect, Reset
  (`RESET` text, yellow, only when changed).
* **Aspect** opens a chip row: Original, Freeform, Square, 16:9, 4:3, 3:2, 5:4, plus a
  portrait/landscape toggle. Selecting animates the box `smooth`.
* Perspective (vertical/horizontal keystone) is P2.

**Done / Cancel**

* Done: saves the edit record (non-destructive; see below), the viewer shows the edited image,
  haptic `notification("success")` is **not** used (too loud) — `selection()` only.
* Cancel with changes → action sheet "Discard Changes" (destructive) / Cancel. Without changes →
  leave immediately.
* Revert (when previously edited): action sheet "Revert to Original" (destructive).

**Edit record**: keep the existing compact spec string (part of the image URL) and extend it
backward-compatibly, e.g. `r1_c0.1,0.1,0.8,0.8_e` + `_s-3.5` (straighten degrees) + `_fh` (flip) +
`_a<key><value>` per adjustment (`_aex+30_aco-10`) + `_f<filter>,<intensity>`. Unknown tokens are
ignored on read. Unit tests round-trip every token.

### 3.8 Albums

* Large title `Albums`; `+` at top-left (`newAlbumButton`) — "New Album" alert with a text field
  (Kit `TextField` once available), `Save` disabled while empty, then a photo picker sheet (the All
  grid in selection mode) "Add photos to <name>".
* **My Albums**: horizontally scrolling two-row grid of square tiles, 170 pt (est.), radius 10,
  title 15 pt under it, count 13 pt secondary; `See All` (accent, right of the section header) pushes
  a vertical 2-column grid with Edit (rename / delete / reorder (P2)).
* **Collections** (grouped list, glyph-only icons in accent colour, no colour tiles in the newer
  look — P2 cosmetic): Favourites, Camera, Videos (P2), Screenshots (P2), Recently Deleted.
* **Album page**: 3-column grid, title, `Select`; the same viewer; Remove from Album in the context
  menu and in the viewer's `…` menu (P1; today only from the grid menu).
* **Recently Deleted**: cells show the days remaining (`29 days`, 11 pt white on a gradient,
  bottom-left). Selection bar: `Recover` / `Delete`; with nothing selected the bar offers `Recover
  All` / `Delete All`. Items older than 30 days are purged at start (implemented).

### 3.9 Video items (P2)

Videos in the Camera folder appear in the grid with a duration badge; the viewer shows the poster
frame with a 64 pt play button; playing shows a scrubber strip in place of the filmstrip and hides
chrome after 3 s. Uses QtMultimedia; mock mode shows a poster only.

### 3.10 Accessibility, dark mode, edge cases

* Grid cells: accessible name "Photo, 19 October 2025, 00:36, favourite". Viewer buttons named.
* Dark mode: grid/background black, chrome dark; viewer black; editor always black.
* Empty library: `emptyLibrary` state with a message and no level control.
* Very large images: thumbnails decode at reduced size (implemented), the viewer decodes at screen
  size first, then full size only when zoomed beyond 1.5×.
* A file deleted outside the app while open in the viewer: the page shows "This photo is no longer
  available" and the viewer moves on.

---

## 4. Music (`apps/music`)

### 4.1 Structure

* Tabs (`tabs`): **Library**, **Search** (existing); **Home** (P2: recently played, recently
  added, most played).
* The **mini player** is a bottom accessory above the tab bar on every page of every tab whenever a
  queue exists.
* The **Now Playing** card covers the whole window when expanded.
* Accent colour: `KitTheme.pink` (kept).

### 4.2 Library pages

* **Library root** (`libraryPage`): large title `Library`, top-right `Edit` (P2: choose which rows
  show) instead of the current rescan glyph; rescanning moves to pull-to-refresh (Kit
  `PullToRefresh`) and to the empty state's `Scan Again`.
  * Rows (`playlistsRow`, `artistsRow`, `albumsRow`, `songsRow`, later `genresRow`): 22 pt accent
    glyph (no tile), 20 pt regular title (est.), chevron, 48 pt row height, plain (not inset)
    separators inset to the title.
  * `Recently Added` header (22 pt Bold), 2-column grid of album tiles: tile width
    `(W − 2·16 − 12) / 2` = 170.5 pt, artwork square radius 8, title 13 pt DemiBold one line, artist
    13 pt secondary one line, 16 pt between rows. Max 12 tiles.
* **Albums** (`AlbumsPage`): same 2-column tile grid, sorted by title (P2: sort menu).
* **Album** (`albumPage`):

  | Element | Spec |
  |---|---|
  | Artwork | `min(W − 2·64, 270)` pt square, centred, radius 10, shadow (y 8, blur 24, 25 %) |
  | Title | 20 pt DemiBold, centred, 2 lines max, 16 pt below art |
  | Artist | 20 pt regular accent, tap → artist page |
  | Meta | `Genre · 2024` 12 pt secondary uppercase (P2 genre) |
  | Buttons | Play and Shuffle side by side, each `(W − 2·16 − 16)/2` x 48 pt, radius 12 (est.), `secondaryFill`, accent glyph + 17 pt DemiBold accent label |
  | Tracks | rows ≥ 44 pt: track number 17 pt secondary in a 28 pt column, title 17 pt, trailing `…` button (44 pt target) instead of the duration (duration shown only when the title fits, est.); the playing row shows an animated 3-bar equaliser in place of the number |
  | Footer | `5 songs, 17 minutes` 15 pt secondary, release date line above it |

* **Artists** → **Artist** (Play/Shuffle, albums grid, top songs), **Songs** (indexed list with a
  right-edge A–Z index), **Playlists** → **Playlist** (implemented; keep).
* Swipe actions and long-press menus on songs: keep (Play Next, Add to Queue, Add to Playlist, Go to
  Album/Artist, Remove from Playlist).

### 4.3 Mini player (`miniPlayer`)

| Property | Value |
|---|---|
| Shape | capsule, x 12 → W − 12, height 52 pt (est.), radius 26 |
| Position | 8 pt above the tab bar top |
| Fill | chrome material (blur on GL, `chromeFill` on software) + 0.5 pt separator stroke + soft shadow (y 4, blur 16, 12 % light / 30 % dark) |
| Artwork | 36 pt, radius 8, 8 pt from the left edge (`miniArt`) |
| Text | title 15 pt DemiBold (`miniTitle`) over artist 13 pt secondary, one line each, eliding |
| Controls | play/pause (`miniPlayPause`) and next (`miniNext`), 44 pt targets, 22 pt glyphs, 8 pt right margin |
| Not playing | play glyph; title stays |

* **Tap** (not on a control): opens Now Playing with the artwork morph (4.4), spring
  `(0.50, 1.0)` — no overshoot because a tap has no momentum.
* **Drag up** on the capsule: the Now Playing card follows the finger 1:1 from the capsule position
  (the card's top edge = finger). Release: open if the projected position passes 35 % of the travel
  or `vy < −500 pt/s`, with `(0.50, 0.80)` and the release velocity; otherwise collapse back.
* **Horizontal swipe** on the capsule (P2): the title/artwork slide 1:1; past 40 % of the width or a
  flick → next/previous track with a slide-in of the new metadata.
* Play/pause glyph swap: cross-fade + scale 0.6 → 1.0 (`snappy`). No haptic for transport.
* **Tab bar minimise on scroll (P2)**: scrolling a page down by > 40 pt collapses the tab bar to a
  single compact tab button and moves the mini player inline (beside it), reduced to artwork +
  title + play/pause; scrolling up restores. `smooth`.
* Page bottom insets: every page reserves `tabBar.height + mini height + 8` (implemented through
  `Chrome.bottomInset`).

### 4.4 Now Playing (`nowPlaying`)

Replace the Kit `Sheet` with a custom full-window card in the app (`NowPlayingCard.qml`), because
the Kit sheet only drags by its header (Kit gap) and cannot morph from the mini player.

**Presentation**

* Card: x 0, y 10 pt, full width, height `H − 10`, top corners radius 12; beneath it the app content
  scales to 0.94 around its top centre, gets top radius 12 and a 30 % black dim (both driven by the
  same progress value `p`, 0…1).
* Opening from the mini player: the card's top edge travels from the mini player's top to y = 10;
  the mini artwork rectangle morphs into the big artwork rectangle (position, size, radius 8 → 12)
  using the same `p`; other card content fades in over `p` 0.3…1.0; the mini player fades out over
  `p` 0…0.2.
* Grabber: 36 x 5 pt, radius 2.5, white 40 %, centred 6 pt below the card top.

**Dismiss**

* A downward vertical pan that starts **anywhere on the card except** the scrubber, volume slider,
  queue/lyrics lists that are not scrolled to their top, and buttons (buttons cancel on > 10 pt
  movement and hand the gesture over) drags the card 1:1 (`p` follows).
* Release: close if the card moved > 120 pt (est.) or `vy > 500 pt/s` downward → spring to the mini
  player with `(0.50, 0.80)` (slight give, momentum in the direction of travel) and the velocity;
  else back to open with `(0.40, 0.90)`.
* Grabber tap and system back also close (`(0.50, 1.0)`).
* While the card is being dragged, upward drags past the open position rubber-band.

**Background**: always dark, independent of the app appearance. Two colours derived from the artwork
(dominant + second most frequent hue; for generated covers, from the seed), converted to HSL with
lightness clamped to 0.18–0.32 and saturation ≤ 0.55. Painted as a vertical gradient plus two large
soft radial blobs that drift slowly (one cycle per ~20 s, est.); drifting stops when paused, when
reduce motion is on, and on the software renderer. Colour changes between tracks cross-fade over
0.6 s. All text and glyphs inside are white (primary) and white 60 % (secondary).

**Layout (card coordinates; card height = 797 on the 807 pt window)**

| Element | objectName | Geometry | Notes |
|---|---|---|---|
| Artwork, playing | `bigArt` | 337 x 337 (W − 2·28), x 28, y 52 (est.) | radius 12, shadow (y 16, blur 40, 40 %) |
| Artwork, paused | same | scale 0.82 about its centre | `(0.45, 0.72)` both ways; shadow shrinks to 20 % |
| Title | `npTitle` | x 28, y = art bottom + 36, width W − 28 − 28 − 76 | 20 pt DemiBold white, one line; long titles scroll horizontally (marquee, 30 pt/s, 2 s pause) after 1.5 s (P2), else elide |
| Artist | `npArtist` | under the title | 20 pt regular white 60 %; tap → closes the card and opens the artist page |
| Favourite (P2) and More | `favButton`, `moreButton` | 28 pt circles, white 15 % fill, right-aligned at x W − 28 | More opens a menu: Go to Album, Go to Artist, Add to Playlist…, Share (placeholder) |
| Scrubber | `scrubber` | x 28, width W − 56, y = artist bottom + 28 | 4.5 |
| Times | `elapsedLabel`, `remainingLabel` | 6 pt under the track | 12 pt tabular digits white 60 %; remaining with a leading minus, e.g. `−3:52` |
| Transport | `prevButton`, `playPauseButton`, `nextButton` | centre y = scrubber + 96 (est.); x centres W/2 − 100, W/2, W/2 + 100 | glyphs 34 / 44 / 34 pt, white |
| Volume | `volumeSlider` | x 28 … W − 28, centre y 86 pt above the bottom row (est.) | small speaker glyphs (14 pt) at both ends, white 60 % |
| Bottom row | `bottomRow` | bottom = card bottom − 21 − 8; three 44 pt buttons at W/2 − 100, W/2, W/2 + 100 | Lyrics (`lyricsToggle`), Play on (`outputButton`), Queue (`queueToggle`) |

Shuffle (`shuffleToggle`) and Repeat (`repeatToggle`) move from the bottom row into the queue view
(4.6). Keep their objectNames.

**Transport behaviour**

* Press: glyph scales to 0.85 and a 72 pt circular white 12 % highlight fades in behind it
  (`snappy`); release fades it out. Play ↔ pause swap: cross-fade + scale 0.6 → 1.0.
* Previous: restarts the song if elapsed > 3 s, else previous track (implemented). Next: next
  track; at the end of the queue with repeat off, stops and shows the first track paused.
* Long press previous/next (500 ms, P2): seek backward/forward at 4× while held (est.).
* Track change: the artwork is replaced in place (no horizontal slide): a 250 ms cross-fade with a
  0.98 → 1.0 scale on the new art (est.).

### 4.5 Scrubber and volume slider

Both are knob-less media sliders:

| State | Track height | Colours |
|---|---|---|
| Rest | 7 pt (est.), radius 3.5 | fill white 100 % up to the value, remainder white 25 % |
| Dragging | 12 pt (est.), grows with `snappy` | fill white, remainder white 30 %; times turn white 100 % |

* Touch area: 44 pt tall centred on the track.
* **Relative drag**: touching does not jump to the touch point; the value changes by
  `dx / trackWidth × range` from where the finger landed (fine control near the thumb). A **tap**
  (no movement) on the scrubber does nothing; on the volume slider a tap does nothing either.
* While scrubbing, the elapsed/remaining labels show the scrub position; the player seeks on release
  (real backend: also throttled seeks at 4 Hz for audible preview, est.). The time labels move 4 pt
  down while dragging so the finger does not cover them (est.).
* Haptic `selection()` when hitting either end.
* Volume controls the player volume today; on the device it should drive the system output volume
  (shell audio service; request) and follow hardware volume keys.
* Accessibility: scrubber adjustable in 10 s steps ("Track position, 1 minute 12 seconds of 3 minutes
  52"); volume in 10 % steps.

### 4.6 Queue view

Toggled by `queueToggle` (filled white capsule background when active, glyph inverts to black).

* The artwork animates (same `p` style morph, `smooth`) from the big rect to a 64 pt square at
  (28, 40) with radius 8; title and artist move to its right (17 pt DemiBold / 15 pt white 60 %),
  forming the header row (`queueHeader`).
* Under the header: section header **Playing Next** (17 pt DemiBold white) with subtitle
  `From <album or playlist name>` (13 pt white 60 %); right-aligned on the same line, two capsule
  toggles 44 x 30 pt: Shuffle and Repeat (repeat cycles off → all → one; the "one" state shows a
  small `1` badge). Inactive: white 15 % fill, white glyph. Active: white fill, black glyph.
  `selection()` haptic.
* List (`queueList`): rows 56 pt: artwork 44 pt radius 6, title 15 pt white, artist 13 pt white
  60 %, trailing drag handle (three horizontal 1.5 pt lines, white 40 %).
  * Tap a row: plays it (queue items before it are skipped). 
  * Swipe left: `Remove` (red) — implemented.
  * **Drag the handle to reorder** (P1): the row lifts (scale 1.03, shadow), follows the finger
    vertically 1:1, other rows slide out of the way with `snappy`; `selection()` when the target slot
    changes; drop with `snappy`. Autoscroll at the list edges.
  * `Clear` (accent-free, white 60 %, top-right of the section) empties *Playing Next* (keeps the
    current track).
* History (P2): scrolling up past the top reveals `History` (previously played tracks).
* The scrubber, transport and volume stay visible at the bottom; the bottom row remains.
* Closing the queue reverses the morph.

### 4.7 Lyrics (placeholder now, real lyrics P2)

Toggled by `lyricsToggle`; mutually exclusive with the queue view (opening one closes the other).

* Same header morph as the queue (artwork to the 64 pt header).
* **No lyrics** (P0/P1): centred in the free area: a speech-bubble glyph 40 pt white 40 %,
  `No lyrics for this song` (17 pt DemiBold white 60 %), and under it `Put a .lrc file with the same
  name next to the song to see lyrics here.` (13 pt white 40 %). Object `lyricsEmpty`.
* **Lyrics present** (P2): sources in order: a sidecar `<song basename>.lrc` (timed), an embedded
  unsynchronised lyrics tag (ID3 `USLT`, Vorbis `LYRICS`), else none.
  * Timed lines: 28 pt Bold white, left-aligned with 28 pt margins, 12 pt line spacing; the current
    line is 100 %, others 35 %. Auto-scroll keeps the current line at 30 % of the area height with
    `(0.6, 1.0)`; the user can scroll freely, auto-scroll resumes 3 s after the last touch. Tap a
    line → seek to its time.
  * Untimed text: plain scrolling text, 22 pt DemiBold white 80 %.
* The `lyricsToggle` is always enabled (it shows the placeholder); it gets the active capsule style
  while open.

### 4.8 Play on (output) (P2)

`outputButton` opens a small menu card anchored above the bottom row: `This Phone` (checkmark),
`Headphones` when wired/Bluetooth output exists, other PipeWire sinks by name. Needs a shell/audio
service request. Mock shows `This Phone` only.

### 4.9 Playback rules and integration

* Starting playback from a list builds the queue from that list starting at the tapped row
  (implemented). Shuffle keeps the current track first (implemented).
* Audio interruptions (incoming call, another player taking focus) pause; resume automatically only
  for resumable interruptions (call ended) when we were playing (needs shell audio-focus API; P2).
* Headphones unplugged → pause immediately (P1, when the backend reports the device change).
* MPRIS: keep; the lock screen and Control Center media widgets drive the same player.
* The app keeps playing when its window is hidden; it must not stop on `backgrounded`.

### 4.10 Accessibility, dark mode, edge cases

* Library pages follow light/dark. Now Playing is always dark (art-derived).
* Accessible names: "Play", "Pause", "Next track", "Previous track", "Shuffle, on", "Repeat all",
  "Queue", "Lyrics", "Now playing: Golden Hour by Mira Solano" on the mini player.
* Missing artwork: generated gradient cover from the album seed (implemented) — also feeds the
  background colours.
* Empty library: empty state with `Scan Again`; no mini player.
* A queued file that disappeared: skip with a toast `Couldn't play "<title>"` (implemented as an
  error + skip; add the toast).

---

## 5. Current Tessera vs spec

Observed by running the prebuilt binaries (`apps/tools/app-shot.sh`, `TESSERA_MOCK=1`, software
renderer, scale 2) and by reading the code. All 12 ctests of the three apps pass
(`ctest -L "app\.(camera|photos|music)"`), so the gaps below are behaviour and polish, not test
failures.

### 5.1 Broken now (observed)

1. **Camera → Photos hand-off does not work.** `MediaStore::openInPhotos` (apps/camera/src/mediastore.cpp)
   calls `QDesktopServices::openUrl(file://...)` (xdg-open). Tessera Photos has no `MimeType=` in
   its `.desktop` (apps/cmake/app.desktop.in has no `%u`/`%f`) and takes no file argument, so on the
   device the thumbnail opens some other viewer or nothing; in mock mode it only records
   `lastOpened`. Expected: tapping the thumbnail shows the photo just taken and swiping down returns
   to the viewfinder (2.8).
2. **Camera mock captures leak between runs.** Captures go to the shared
   `$TMPDIR/tessera-camera-mock`; a fresh launch of `app-shot.sh camera` showed a stale video
   capture from an earlier test run as the thumbnail (a generic dark tile with a play triangle,
   `/tmp/spec-apps-media/camera.png`). Expected: a per-process temporary directory in mock mode; a
   poster frame for videos.
3. **Music Now Playing cannot be swiped down from the artwork/body.** A 200 pt downward drag starting on
   the artwork (y 300) left the card unmoved (`m-np.png` and `m-npdrag.png` identical). Only the
   ~20 pt header strip of the Kit `Sheet` drags. Expected: drag anywhere outside the sliders (4.4).
4. **Photos tab bar shows the content beneath it.** In the Albums tab (light and dark) the
   `Recently Deleted` row is clearly readable *through* the tab bar and overlaps the `Library` tab
   label (`p-albums.png`, `p-albums-dark.png`); the Months view shows the cards through it as well.
   Expected: an opaque-looking chrome background (Kit `chromeFill` is 94 % opaque, so something in
   the Photos stacking/opacity is wrong; diagnose in `apps/photos/qml/Main.qml` first, then
   `apps/kit/qml/TabBar.qml`).
5. **Photos editor follows the light theme.** In light mode the editor is light grey with blue
   Cancel/Done (`p-edit.png`). Expected: always black with white/yellow chrome (3.7).
6. **Music Now Playing follows the light theme.** In light mode it is a pale lavender sheet with black
   glyphs and a pink artist name (`m-np.png`). Expected: always dark, art-coloured (4.4).

Documented but not observable on the host (must be verified on the FP4):

7. Camera never stops the sensor after going home on the device because the compositor does not send
   `activated`/`suspended` toplevel states (`docs/core-requests/kit-camera.md` request 6).
8. Real camera path (libcamera through the GStreamer plugin) is untested on hardware; zoom range,
   focus point, flash/torch are unknown there.

### 5.2 Camera

| Area | Exists | Wrong / missing |
|---|---|---|
| Layout | top bar 60, 4:3 frame at y 60, controls 222, shutter centre y 730 — matches 2.1 | thumbnail 56 pt radius 12 (spec 50/10); flash/timer/grid all in the top bar (spec: options strip, P1) |
| Modes | PHOTO, VIDEO, SQUARE; 1:1 finger tracking; one step per swipe; label tap; haptic | order (Photo first; spec Video left of Photo), Square should be an aspect; fixed 76 pt spacing (spec content-sized); no frozen/blurred frame during the switch |
| Shutter | ring + disc, press springs, red in video, morph to square while recording, self-timer | white flash (spec black blink), capture on click OK; no hold-to-record; no thumbnail pop with the new image source wait |
| Zoom | 1x/2x pill, pinch, digital stills | no dial, no live value label in the button, unselected style |
| Focus | yellow square on tap with spring and haptic | no exposure handle, no lock, no dim-then-hide timing |
| Flip | squeeze animation, disabled with one camera | spec: Y-axis flip with frozen frame |
| Thumbnail | newest capture, opens "Photos" | broken hand-off (5.1.1); videos show a glyph not a poster frame |
| Recording | red pill timer, chrome hides, swipe locked | OK; add blinking dot, low-storage guard |

### 5.3 Photos

| Area | Exists | Wrong / missing |
|---|---|---|
| Grid | 4 fixed columns, starts at newest, favourite badge, count footer, level control | no column zoom levels (pinch switches Years/Months/All instead); no date-span subtitle; gaps 2 pt everywhere |
| Years / Months | cards, tap zooms in, time kept when switching | months are a 2-column grid of tall cards without radius; nav bar shows a ghosted large title over cards in some scroll states |
| Selection | select mode, selection bar, favourite / delete | no drag-select |
| Viewer | hero open/close, dismiss drag with velocity, paging, double-tap 2.6x, pinch with rubber band, chrome toggle, info sheet, delete/recover | Edit is a top-bar text button (spec: bottom bar); no filmstrip; no swipe-up info; no pinch-to-close; tab bar does not slide back during a dismiss drag (chrome-hidden background is already black) |
| Editor | rotate quarter turns, crop with corner handles and aspect chips, auto-enhance, non-destructive spec string | light theme (broken); no Adjust tools, no Filters, no straighten, no edge handles, no flip, no compare-original, no discard confirmation |
| Albums | album cards, Favourites/Camera/Recently Deleted, new album sheet | album tiles are a vertical 2-column grid (spec: horizontal 2-row + See All); no days-remaining labels in Recently Deleted; no Remove from Album in the viewer |
| Search | — | P2 |

### 5.4 Music

| Area | Exists | Wrong / missing |
|---|---|---|
| Library | root rows with colour tiles, counts, Recently Added grid, Artists/Albums/Songs/Playlists, search, swipe actions, context menu | rescan glyph in the nav bar (spec: Edit + pull-to-refresh); colour tiles (spec: accent glyphs); no Home tab |
| Album page | art, title, artist, Play/Shuffle, numbered tracks, now-playing equaliser | durations instead of `…` buttons (minor); footer OK |
| Mini player | card above the tab bar, art, title/artist, play/pause, next, tap and upward flick open | 56 pt rounded rect (spec 52 pt capsule, 12 pt side insets); upward drag is a 24 pt trigger, not 1:1 |
| Now Playing | Kit Sheet, art shrink on pause (bouncy), scrubber that thickens, transport, volume, shuffle/queue/repeat row, queue pane with remove/clear | not draggable from the body (broken); no morph from the mini player; light-themed (broken); bottom row has shuffle/repeat instead of lyrics/output; volume slider has a knob; no lyrics view; queue lacks header row, shuffle/repeat placement and reorder |
| Playback | queue, shuffle, repeat, 3 s previous rule, MPRIS, mock engine | headphones-unplug pause, interruptions (P1/P2, need services) |

---

## 6. Implementation tasks

Every task is scoped to one directory, respecting AGENTS.md / APPS-AGENTS.md ownership. App tasks
that need Kit or shell changes build a local workaround and file the request in
`docs/core-requests/kit-<app>.md`. Acceptance commands use the prebuilt tools:
`apps/tools/app-shot.sh <app> <out.png> [--dark] --script '<json>'` (exit 6 on a failed expect) and
`scripts/test.sh -L app.<app>`.

### P0 — broken or core to the feel

**T1. Camera: in-app capture review (apps/camera, M)** — 2.8.
Add `CaptureReview.qml` (local zoom/pager copied from the Photos pattern), hero from/to the
thumbnail, swipe-down dismiss, delete with confirmation, poster frames for video captures
(`MediaStore::posterFor(path)`; mock writes a PNG poster). Remove the `xdg-open` path from the
thumbnail tap (keep `openInPhotos` for a future `All Photos` button).
Acceptance: `tst_camera.qml` cases `test_reviewOpensOnThumbnail` (tap thumbnail → `captureReview.open`
true), `test_reviewSwipeDownCloses` (press/move ×8/release 200 pt down → closed, thumbnail visible),
`test_reviewDelete`; screenshots `screens/review.png`, `screens/review-dark.png`; app-shot step
`[{"tap":[196,730]},{"wait":1200},{"tap":[56,730]},{"wait":800},{"expect":{"objectName":"captureReview","property":"open","value":true}}]`.

**T2. Camera: hermetic mock storage (apps/camera, S)** — 5.1.2.
Mock captures in a `QTemporaryDir` owned by `MediaStore` (removed at exit) unless
`TESSERA_CAMERA_ROOT` is set. Acceptance: two consecutive `app-shot.sh camera` runs show an empty
thumbnail on launch; `tst_mediastore` case `mockRootIsPerProcess`.

**T3. Music: custom Now Playing card with body drag and mini-player morph (apps/music, L)** — 4.3, 4.4.
Replace the Kit `Sheet` in `NowPlaying.qml` with `NowPlayingCard.qml` driven by one progress
`KitSpring` (`p`); underlying content scale 0.94 + dim; artwork morph from `miniArt`; drag-to-dismiss
from anywhere except sliders and scrolled lists; 1:1 upward drag from the mini player; damping 1.0
for taps, 0.8 for flick-dismiss. Keep `nowPlaying`, `presented`, `open()`, `close()`.
Acceptance: `tst_music.qml`: `test_dismissByDraggingArtwork` (drag from `bigArt` centre 200 pt down,
slow moves → `presented` false), `test_dragBelowThresholdSpringsBack` (60 pt → still presented),
`test_miniDragOpens1to1` (drag mini 150 pt up without release → card `y` within 2 pt of finger),
`test_flickOpens`; screenshots `screens/nowplaying.png`, `screens/nowplaying-dark.png`,
`screens/nowplaying-drag.png` (mid-drag, `release:false`); app-shot expect
`{"expect":{"objectName":"nowPlaying","property":"presented","value":false}}` after a 250 pt drag from
(196, 300).

**T4. Music: always-dark art-coloured Now Playing and new control layout (apps/music, M)** — 4.4, 4.5.
Background from artwork colours (C++ helper `Art.palette(url)` in `src/`, cached per album, unit
tested; seed-derived for generated covers), white text, knob-less 7 → 12 pt sliders with relative
drag, bottom row Lyrics / Play on / Queue, shuffle and repeat moved into the queue header.
Acceptance: `tst_player`/new `tst_palette.cpp` (dominant colours of synthetic images, lightness
clamp); `tst_music.qml` `test_scrubberRelativeDrag` (press at 50 % of the track, move +30 pt → value
changes by 30/trackWidth, not to the press point), `test_bottomRowButtons`; screenshots
`nowplaying.png` in light and dark look identical in chrome colours.

**T5. Photos: fix the see-through tab bar (apps/photos, S; may become apps/kit)** — 5.1.4.
Find why content renders through the tab bar (z-order, opacity, or the Albums Loader stacking) and
fix it locally; if the cause is `TabBar.qml`, file `docs/core-requests/kit-photos.md` and work around
it with an opaque backing rectangle in `Main.qml`. Acceptance: screenshot
`screens/albums-scrolled.png` and `albums-dark.png` show no list text inside the tab bar band;
`tst_photos.qml` `test_tabBarOpaque` (grab the window image, sample pixels at the `Library` label
row under a scrolled list; they equal `chromeFill` within tolerance).

**T6. Photos: editor always dark + Adjust tools (apps/photos, L)** — 3.7 (Adjust, tool tabs,
compare, discard confirmation, edit-record extension).
Acceptance: `tst_library.cpp` round-trip of the new spec tokens (`_aex+30_aco-10`, `_s-3.5`, `_fh`,
`_fmono,80`) and colour-op correctness on a synthetic image (exposure +100 brightens the mean
luminance, saturation −100 gives grey); `tst_photos.qml` `test_adjustDial` (select Exposure, drag the
dial −48 pt → value +20 ±1), `test_cancelWithChangesAsks`, `test_holdShowsOriginal`; screenshots
`screens/editor-adjust.png`, `screens/editor-adjust-dark.png` (both black).

**T7. Photos: grid column zoom levels (apps/photos, M)** — 3.2.
Columns 3/5/9/13 with anchored pinch, level persistence (`QSettings`), pinch no longer changes
Years/Months/All, date-span subtitle. Qt Quick Test cannot pinch: expose `setColumnsAnimated(n,
anchorX, anchorY)` used by the PinchHandler and test that; keep a manual pinch check in the README.
Acceptance: `test_columnLevelKeepsAnchor` (cell under (200, 400) before = after), default 5 columns;
screenshots `screens/library.png` (5 columns), `screens/library-3col.png`, `screens/library-13col.png`;
app-shot `{"call":{"objectName":"allGrid","method":"setColumnsAnimated","args":[3,196,400]}}` then
`{"expect":{"objectName":"allGrid","property":"columns","value":3}}`.

**T8. Camera: mode order, aspect setting and mode-switch freeze (apps/camera, M)** — 2.2, 2.7 (aspect only).
Modes `VIDEO`, `PHOTO` (Photo index default), `mode_square` alias → Photo + 1:1; aspect cycles
4:3 / 1:1 / 16:9 from a top-bar `aspectButton` until the options strip exists; frozen + dimmed frame
during the switch. Acceptance: update `tst_camera.qml` (swipe right from Photo → `mode` "video";
aspect cycling sets frame heights 524 / 393 / 699 ±1 after settle); screenshots `photo.png`,
`photo-square.png`, `photo-16x9.png`, `video-mode.png`.

### P1 — expected by people who know the reference platform

**T9. Camera: focus/exposure handle and lock (apps/camera, M)** — 2.5. Backend `setExposureBias`,
`setLocked` on both viewfinders. Tests: tap then vertical drag 56 pt up → `exposureBias` +1.0 ±0.05;
long press 700 ms → `locked` true and `lockBadge` visible; tap elsewhere → unlocked; mode change
resets EV. Screenshots `photo-exposure.png`, `photo-locked.png`.

**T10. Camera: zoom dial and live zoom label (apps/camera, M)** — 2.4. Tests: long press on
`zoomPill` → `zoomDial.visible`; drag −120 pt → zoom ×2 ±0.05 (log mapping); dial hides after 1.5 s
(use a shortened timer in tests via a property). Screenshot `photo-zoom-dial.png`.

**T11. Camera: shutter blink, thumbnail pop, hold-to-record with lock (apps/camera, M)** — 2.3.
Tests: press shutter 500 ms in Photo → `recording` true, release → saved video and `recording`
false; press, slide to the lock target, release → still recording, `stillButton` visible; tap stop →
saved. Screenshot `photo-hold-record.png`.

**T12. Camera: options strip (apps/camera, M)** — 2.7. Chevron + swipe-up opens; flash / aspect /
timer / grid with captions; persisted settings. Tests: swipe up 60 pt on the frame → `optionsStrip.open`;
settings survive re-creating the screen. Screenshots `photo-options.png`, `video-options.png`.

**T13. Photos: viewer chrome rework, filmstrip, swipe-up info, pinch-to-close (apps/photos, L)** — 3.6.
Edit to the bottom bar; `viewerStrip`; info panel by swipe up; tab bar slides back proportionally
during a dismiss drag; black background when chrome hidden. Tests: `test_stripTapJumps`,
`test_swipeUpShowsInfo` (drag 120 pt up → `infoPanel.open`), `test_chromeHiddenIsBlack`
(regression guard: `viewerBackground.color` == black after a single tap + 400 ms), `test_pinchToCloseApi` (call the
pinch-release path with scale 0.6). Screenshots `viewer-light.png`, `viewer-dark.png`,
`viewer-info.png`, `viewer-nochrome.png`.

**T14. Photos: Filters and Crop rework (apps/photos, L)** — 3.7 Filters/Crop (edge handles, straighten,
flip, auto-recentre, aspect list with orientation). Tests: straighten +10° keeps the crop box inside
the rotated image (C++ geometry unit test); edge-handle drag; `test_filterSelect`. Screenshots
`editor-filters.png`, `editor-crop.png`.

**T15. Photos: drag-select and selection polish (apps/photos, M)** — 3.4. Tests: in select mode drag
from `cell0` across to `cell6` (5 columns) → 7 selected; starting on a selected cell deselects the
range; autoscroll moves `contentY` when held at the bottom edge.

**T16. Photos: Albums layout and Recently Deleted labels (apps/photos, M)** — 3.8. Horizontal
two-row My Albums with See All; days-remaining labels; Remove from Album in the viewer menu. Tests:
`test_seeAllPushesGrid`, `test_deletedShowsDaysLeft` (mock entry deleted 1 day before "now" shows
`29 days`). Screenshots `albums.png`, `albums-dark.png`, `recently-deleted.png`.

**T17. Music: queue header, shuffle/repeat in the queue, reorder by drag (apps/music, M)** — 4.6.
Local drag-reorder in the app (Kit request already filed). Tests: `test_queueHeaderShowsCurrent`,
`test_reorderMovesItem` (drag the handle of row 0 down 2 rows slowly → `Player.queue` order changes),
`test_repeatCycleInQueue`. Screenshots `queue.png`, `queue-dark.png`.

**T18. Music: lyrics view with placeholder (apps/music, S)** — 4.7 (no-lyrics state; header morph;
mutually exclusive with queue). Tests: `test_lyricsPlaceholder` (`lyricsEmpty.visible`),
`test_lyricsAndQueueExclusive`. Screenshot `lyrics-empty.png`.

**T19. Music: mini player capsule and 1:1 drag (apps/music, S)** — 4.3 geometry and gesture
(builds on T3). Tests: geometry (x 12, height 52, radius 26), `test_miniTapOpens`. Screenshots
`mini.png`, `mini-dark.png`.

**T20. Music: Library root polish (apps/music, S)** — 4.2 (accent glyph rows, Edit placeholder,
pull-to-refresh rescan, album page `…` buttons). Tests: pull-to-refresh triggers `Library.rescan`
(mock counter). Screenshots `library.png`, `library-dark.png`, `album.png`.

### P2 — completeness

**T21. Camera: time-lapse mode (apps/camera, M)** — frames at 2 fps (est.) encoded at 30 fps; mock
writes a placeholder. **T22. Camera: front mirror setting, volume-key shutter, orientation-aware glyphs
(apps/camera, M)** — needs shell key forwarding and a sensor API (requests).
**T23. Photos: video items playback (apps/photos, M)** — 3.9. **T24. Photos: Search tab (apps/photos, M)**
— by month name, year, album name, file name. **T25. Photos: fast-scroll date bubble, months collage
cards (apps/photos, S)**.
**T26. Music: synced lyrics from `.lrc` and embedded tags (apps/music, M)** — parser in C++ with unit
tests (timestamps `[mm:ss.xx]`, multiple stamps per line, offsets). **T27. Music: Home tab (recently
played / most played; play counts persisted) (apps/music, M)**. **T28. Music: mini player horizontal
swipe to skip, tab bar minimise on scroll (apps/music, M)**. **T29. Music: Play on output menu
(apps/music, S, needs audio service)**. **T30. Music: long-press seek on previous/next, marquee titles
(apps/music, S)**.

### Kit / shell / core requests (owned elsewhere; app tasks work around them)

**T31. Kit: Sheet body-drag hand-off and `ZoomView` (apps/kit, M)** — a `Sheet` option to drag
from the whole body when the content Flickable is at its top; a shared zoomable image container
(Photos and Camera review use local copies until then). Acceptance: Kit tests in
`tst_kitoverlays.qml`, gallery entries.
**T32. Kit: `TextField`, `Toast`, `TabBar` opacity check, camera chrome tokens, media motion tokens
(apps/kit, M)** — requests already in `docs/core-requests/kit-photos.md` / `kit-camera.md`; add
`KitMotion.heroOpen (0.42, 0.90)`, `heroFlick (0.45, 0.80)` once both Photos and Camera use them.
**T33. Shell: launch an app with a file/URL and send `activated`/`suspended` toplevel states
(shell, M)** — the compositor/launcher side of 5.1.1 and 5.1.7 (Camera request 2 and 6). Photos then
accepts a file argument (separate small Photos task) and Camera shows `All Photos`.
**T34. Apps CMake: `MimeType=` and `%U` in generated desktop files (apps/cmake, S)** — per-app
`MIME_TYPES` argument to `tessera_add_app`; Photos registers `image/jpeg;image/png;image/webp`,
Music `audio/*`.
**T35. Services: system output volume, audio focus/interruptions, headphone events (modules/services, L)**
— D-Bus API for apps (via a core request; apps must not import Tessera.Services): `org.tessera.Audio`
`Volume`, `SetVolume`, `RequestFocus(app)`, signals `FocusLost(resumable)`, `RouteChanged`.

---

## 7. Test and screenshot contract summary

New objectNames introduced by this spec (keep existing ones):

| App | objectNames |
|---|---|
| Camera | `captureReview`, `reviewPager`, `reviewDelete`, `optionsButton`, `optionsStrip`, `aspectButton`, `zoomDial`, `exposureHandle`, `lockBadge`, `stillButton`, `lockTarget` |
| Photos | `viewerStrip`, `infoPanel`, `editTab0..2`, `adjustTools`, `adjustDial`, `filterStrip`, `cropTools`, `straightenDial`, `newAlbumButton`, `seeAllAlbums`, `daysLeft` |
| Music | `nowPlayingCard`, `miniArt`, `elapsedLabel`, `remainingLabel`, `lyricsToggle`, `lyricsEmpty`, `outputButton`, `queueHeader`, `favButton` |

Screenshots per app live in `apps/<app>/screens/` (light and `-dark` variants of the main states),
regenerated by each app's screenshot script; look at every one before committing (APPS-AGENTS.md
rule 16). Drags in Qt Quick tests: press + ≥ 6 moves at ≥ 80 ms each + release unless a flick is
intended; flicks: 3 moves within 60 ms.
