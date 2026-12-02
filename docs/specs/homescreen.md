# Home Screen, icons, folders, widgets, App Library: functional spec

Status: clean-room specification, written for implementers who do not read the reference
material. Everything here is described in our own words. Numbers are facts taken from the
reference platform where it publishes them; numbers marked **(est.)** are engineering values
chosen to match the reference feel where no published value exists. Tune (est.) values only
with a screenshot or a test that shows the improvement.

Modules covered: `modules/homescreen`, `modules/applibrary`, `modules/widgets`,
`modules/wallpaper` (plus the core/shell requests they need).

Conventions used below:

- All sizes are logical points (pt). The FP4 is 393 x 851 pt; the reference geometry in this
  spec was measured for a 393 x 852 pt portrait phone, so the metrics apply 1:1.
- A spring is written `spring(response s, damping d)`; response is the undamped period in
  seconds, damping the damping fraction (1 = no overshoot). This is exactly the `Motion`
  preset format (`{response, dampingFraction}`); where a Tessera preset matches, its name is
  given.
- "Project" means `Motion.project(position, velocity)` (deceleration 0.998 per ms unless
  stated): the resting point a flick would reach. Decisions on release always use the
  projected position, never the raw position alone.
- "Release velocity" is the finger velocity at lift; it is 0 if the finger rested more than
  80 ms before lifting (same rule as `EdgeSwipeArea`).
- Haptic names: `selection` (detent tick), `impact(light|medium|heavy)` (snap),
  `notification(success|warning|error)` (outcome), all through `Haptics`.
- "Home content" = everything the home screen draws above the wallpaper: page layer (icons,
  folders, widgets), page indicator/search pill, dock.

---

## 1. Overview and design intent

The Home Screen is a direct-manipulation surface. People recognise it in a few hundred
milliseconds, so the most important properties are:

1. **Spatial stability.** Every app has a place. Items never move unless the person moves them
   (or an install/uninstall forces it), and every transition (launch, close, folder, App Library,
   unlock) visibly comes from and returns to that place.
2. **Physical motion.** Everything that moves is driven by springs and by the finger. Pages,
   icons under drag, stacks and folders follow the finger 1:1 and take the release velocity.
   Any animation can be caught mid-flight by a new touch.
3. **One gesture vocabulary.** Tap launches. Touch-and-hold shows a menu of actions for the
   item. Holding longer, or starting to drag after the menu appeared, enters edit mode with
   the item already picked up. Horizontal swipes page; a downward pull opens search.
4. **Glanceable widgets** that share the icon grid, so icons and widgets line up on every page.
5. **The App Library** as the always-complete, automatically organised list of apps, so the
   Home Screen pages can stay curated (apps can be removed from pages without uninstalling).

Page model (left to right):

```
 [ Today page ]  [ page 0 ] [ page 1 ] ... [ page n-1 ]  [ App Library ]
   position -1      0          1              n-1             n
```

The dock is shared by all home pages and is hidden on the Today page and the App Library.

---

## 2. Layout and metrics

### 2.1 Screen regions (portrait, 393 x 851)

| Region | y from | y to | Notes |
|---|---|---|---|
| Status bar band | 0 | 44 (`Theme.statusBarHeight`) | owned by statusbar; home content never draws controls here |
| Edit-mode top bar | 50 | 82 | only in edit mode; 32 pt pills, 6 pt below the status band **(est.)** |
| Icon grid | 72 | 622 | 6 rows; first icon top at 72 **(est.)**; last label ends at ~640 |
| Page indicator / search pill | 700 | 730 | centred; one control, see 2.5 **(est.)** |
| Dock platter | 747 | 839 | 92 tall, 12 from the bottom edge **(est.)** |
| Home indicator zone | 827 | 851 | bottom 24 pt; owned by appswitcher, overlaps the dock bottom |

### 2.2 Icon grid

The reference publishes widget sizes for this screen (small 158 x 158, medium 338 x 158,
large 338 x 354). Widgets span whole grid cells and line up with icon edges, which fixes the
grid exactly:

| Quantity | Value | Derivation / note |
|---|---|---|
| Columns x rows | 4 x 6 | per page |
| Icon tile | 60 x 60 | 158 = 98 + 60 (widget spans two rows from icon top to icon bottom) |
| Column pitch | 90 | 338 = 3 x 90 + 60 + 2 x 4 |
| Row pitch | 98 | 354 = 3 x 98 + 60 |
| Column centres (x) | 61.5, 151.5, 241.5, 331.5 | symmetric about 196.5 |
| Icon left edges | 31.5, 121.5, 211.5, 301.5 | |
| Row icon tops (y) | 72, 170, 268, 366, 464, 562 | first top 72 **(est.)** |
| Widget horizontal overhang | 4 per side | a widget is 8 pt wider than the icons it covers |
| Gap between widgets | 22 horizontal, 38 vertical | 158 + 22 = 180 = 2 x 90; 2 x 98 - 158 |
| Label | 12 pt, medium weight, `Theme.onWallpaper`, centred | top at icon bottom + 5 **(est.)** |
| Label max width | 80 (column pitch - 10) **(est.)** | single line, tail ellipsis |
| Label shadow | 0 x 1, blur 2, black 30 % **(est.)** | keeps labels legible on light wallpapers |

Widget rectangle for an item at (col, row) spanning (w, h) cells:

```
x = 31.5 + col * 90 - 4
y = 72 + row * 98
width  = (w - 1) * 90 + 60 + 8
height = (h - 1) * 98 + 60
```

Tessera note: Tessera currently uses a 62 pt tile, 88.25 pt column pitch, 96 pt row pitch and
square widget cells. Adopting the values above is task CORE-1 / HS-4 (section 12).

### 2.3 Icon anatomy

| Part | Spec |
|---|---|
| Tile | 60 x 60 continuous-corner square ("squircle"), corner radius 22.5 % of the side (13.5 pt), drawn by the core `appicon` provider |
| Shadow | none at rest; while lifted (menu or drag): 0 x 8, blur 20, black 25 % **(est.)** |
| Pressed | tile darkens by a 20 % black veil **(est.)** within 1 frame of touch-down; no scale change for a plain tap; released with a 150 ms fade |
| Badge | red (`Theme.destructive`) capsule, min 22 x 22, white 13 pt semibold number, centred on the tile's top-right corner shifted 4 pt inward on both axes **(est.)**; "99+" above 99; grows to fit 2-3 digits with 6 pt side padding |
| Badge animation | appears with `spring(0.35, 0.6)` from scale 0.4; count change bumps scale 1.15 -> 1 **(est.)** |
| New-app marker | a 6 pt blue dot left of the label for apps installed since the last time the Home Screen was shown; cleared after first launch **(est.)** |
| Label off | `LiveSettings.homeLabels = false` hides labels; geometry does not change |

### 2.4 Dock

| Quantity | Value |
|---|---|
| Platter | x 12 .. 381 (369 wide), y 747 .. 839 (92 tall) **(est.)** |
| Corner radius | concentric with the display corners: `displayCornerRadius - 12`, min 26 **(est.)** |
| Material | `Material { kind: "dock"; source: Backdrops.wallpaper }` |
| Capacity | 4 items (apps or folders) |
| Icons | 60 pt, no labels, vertically centred in the platter |
| x positions, 4 items | same column centres as the grid (61.5, 151.5, 241.5, 331.5) |
| x positions, n < 4 items | evenly spaced: centre_i = 12 + 369 * (i + 0.5) / n **(est.)** |
| Badges | shown like grid icons |
| Visibility | opacity 1 on pages 0..n-1, fades linearly to 0 over the first half page towards Today or the App Library and slides down 24 pt over the same distance **(est.)** |

### 2.5 Page indicator and search pill (one control)

Above the dock sits a single capsule that has two faces:

- **Search face** (idle): material capsule 96 x 30, magnifier glyph 13 pt + "Search" in
  `Theme.footnote`. Tap opens search (`ShellState.searchOpen = true`).
- **Dots face**: one 7 pt dot per home page, pitch 16 pt, current dot opacity 1, others 0.35;
  the highlight interpolates with the fractional page position while paging. Capsule padding
  8 pt horizontally; the capsule material is shown only while the person touches the dots.

Rules:

| Situation | Face |
|---|---|
| Idle, 1 page | search face only (no dots ever) |
| Idle, >1 page | search face |
| A horizontal page drag starts, or the pager animates | cross-morph to dots within 150 ms (width springs `Motion.snappy`, the two faces crossfade) |
| Pager settled | stay on dots for 1.5 s **(est.)**, then morph back to search |
| Finger touching the dots face (scrub) | dots, capsule material visible, haptic `selection` per page crossed; each page change jumps without the page-slide animation |
| Tap left/right of the current dot | previous/next page (animated) |
| Edit mode | always the dots face, material capsule always visible (even with 1 page); tap opens the page editor (8.7) |
| Today page / App Library | control fades with the dock |

There is no dot for the Today page or the App Library.

### 2.6 Widget sizes on the grid

| Size | Cells (cols x rows) | Points |
|---|---|---|
| small | 2 x 2 | 158 x 158 |
| medium | 4 x 2 | 338 x 158 |
| large | 4 x 4 | 338 x 354 |

Widget frame: continuous-corner rectangle, radius 22 pt (`Theme.radius.widget`) **(est.)**;
standard content margin 16 pt, tight margin 11 pt for layouts built from inner shapes; inner
shapes near the edge use a concentric radius (`22 - margin`). Text never smaller than 11 pt.

### 2.7 Packing rules

- Items on a page are an ordered list. Layout is first-fit, row-major: each item takes the
  first free position where it fits; widgets can only start at column 0 or 2 (small) or
  column 0 (medium, large).
- Icons never leave holes in front of them: after any removal the list re-packs.
  (Free placement with holes is an optional later mode, P2.)
- If an item does not fit on its page, it spills to the start of the next page (creating one
  if needed). Spills are visible to the person only while dragging; at drop time the layout
  is committed.
- New apps installed later go to the end of the last page (or only to the App Library when
  `LiveSettings.newAppsToHome` is false).
- Empty pages are removed when edit mode ends. At most 15 pages **(est.)**.

---

## 3. Paging

### 3.1 Pager model

One `SpringValue` `pos` holds the fractional page position (-1 = Today, 0..n-1 home pages,
n = App Library). Everything that depends on paging (page layer x, dots highlight, dock fade,
Today blur, App Library reveal) is a pure function of `pos.value`, so all of it stays in sync.

| Parameter | Value |
|---|---|
| Settle spring | `spring(0.36, 1.0)` (current Tessera value; matches the reference's crisp, no-overshoot page snap) |
| Drag start | travel >= 10 pt; before that the touch is still a tap/long-press candidate. A stroke with \|dy\| > \|dx\| goes to a vertical gesture if one wants it (stack paging, Today scroll, pull-down search); everything else pages, including a stroke that starts steeply upwards (a thumb's arc often does) **(est.)** |
| Tracking | 1:1: `pos = start - dx / width` |
| Ends | past -1 (Today) and past n (App Library) the offset is rubber-banded with `Motion.rubberBand(offset, width, 0.55)`; in edit mode the ends are 0 and n-1 (no Today/App Library while editing) |
| Release | the same rule mirrored for both directions: if \|v\| >= 250 pt/s, the finger moved >= 10 pt that way and the stroke is within ~63° of horizontal (\|dx\| >= \|dy\| / 2), go one page that way (motion spec 3.5 velocity override); else `target = start + sign(d) x round(\|d\|)` with `d = project(pos, v) - start` (no rounding bias at exactly half a page). Clamped to `start ± 1` (a flick moves at most one page), then to the ends |
| Catch | a touch-down while the pager is still moving stops it where it is (`pos.stop()`); the touch does not launch anything; if it is released without dragging, the pager settles to the nearest page |
| Velocity hand-off | release velocity (pages/s) is passed to `animateTo` so a fast flick arrives faster without overshoot (capped at `omega x distance`, omega = 2π / response). The velocity is the finger's from the press on (VelocityTracker), not only the samples after the drag threshold: touch moves arrive once per frame, so a quick flick may cross the threshold on its last frame |
| Haptics | none for normal paging |

`ShellState.homePage` is written when the target page changes (not continuously);
`ShellState.appLibraryOpen` is true exactly when the target is n.

### 3.2 Home button / home gesture while home is visible

On `ShellState.homeRequested()` (core emits it when no app is in front):

1. If the long-press menu, a folder, the page editor, or the widget gallery is open: close it
   (only that, step done).
2. Else if in edit mode: leave edit mode (commit the layout).
3. Else if not on page 0 (including Today, App Library, App Library list mode): animate to
   page 0.
4. Else (already idle on page 0): nothing **(est.)**.

### 3.3 Pull down for search

- Starts when the first 10 pt of travel are mostly downward (|dy| > |dx|) on a home page
  (not Today, not App Library, not in edit mode, no overlay open), anywhere below the
  status-bar band. The top-edge strips still belong to Notification Center / Control Center
  (`EdgeSwipeArea` claims them first).
- Progress `searchProgress = clamp(dy / 260, 0, 1)` written continuously (1:1).
- Haptic `selection` once when progress crosses 0.5 in either direction.
- Release: open if `progress > 0.2 && project(progress, v, 0.99) > 0.5`; write `searchOpen`,
  reset `searchProgress` to 0. The search module animates the rest.
- While pulling, home content follows: scale 1 -> 0.96 and opacity 1 -> 0.6 at progress 1
  **(est.)**; the wallpaper dims (see 11).

---

## 4. Launching and returning

### 4.1 Tap

- A tap is: touch-down and touch-up within 0.5 s, finger moved < 10 pt **(est.)**, and the
  pager was not moving at touch-down.
- On a tap on an app icon: write `ShellState.launchOrigin` (icon tile rect in scene
  coordinates) and `ShellState.launchingAppId`, then call `AppModel.launch(appId)`, then emit
  `launchRequested(appId)`. No haptic.
- On a folder: open the folder (section 7).
- On a widget: launch the widget's app (`WidgetCatalog.entry(id).appId`) with the widget frame
  as launch origin; widgets may expose inner tap targets (section 9.4).
- A second tap on another icon during a launch animation is ignored until the app window is
  visible **(est.)**.

### 4.2 Home content during launch and close

The app window zoom itself belongs to the appswitcher. The home content reacts:

| Event | Home content | Spring |
|---|---|---|
| launch starts (`launchingAppId` set, then `appVisible` true) | scale 1 -> 1.12 about the launched icon's centre, opacity 1 -> 0; the launched icon itself hides (opacity 0) as soon as the window starts growing out of it | `Motion.appLaunch` (0.42, 0.88) |
| app closes to home (`appVisible` false) | scale 1.12 -> 1 about the target icon (`iconRect(appId)` centre), opacity 0 -> 1; the target icon reappears when the window has landed (window progress > 0.95) | `Motion.appClose` (0.38, 0.92) |
| close gesture interrupted (back into app) | reverses from the current value | same springs, current velocity kept |

The wallpaper zoom (1.1 while an app is in front) already exists and stays.

### 4.3 Unlock fly-in

When the lock screen is dismissed, the home content arrives from "above":

- Interactive: while the unlock drag is in progress, home content scale = `mix(1.25, 1, u)`
  and opacity = `u`, where `u` is the unlock progress (0 = locked, 1 = unlocked) as published
  by the lock screen through `ShellState.lockProgress`.
- On commit, spring to scale 1 / opacity 1 with `spring(0.5, 0.85)` **(est.)**, taking the
  remaining drag velocity.
- Optional (P2): per-item stagger, each item delayed `12 ms x ring` where `ring` is its
  Chebyshev distance (in cells) from the grid centre **(est.)**, dock last.
- Reduce motion: plain 200 ms opacity fade, no scale.

---

## 5. Touch-and-hold menu (quick actions)

### 5.1 Timeline

| Time after touch-down | What happens |
|---|---|
| 0 .. 0.15 s | nothing visible except the press veil (still a tap) |
| 0.15 .. 0.5 s | "peek": the item scales to 0.95 and the rest of the home content begins to blur and dim proportionally, `t = (time - 0.15) / 0.35`: blur radius `t x 6` pt, dim `t x 0.1` **(est.)** |
| 0.5 s (commit) | haptic `impact(medium)`; the item springs to scale 1.0 and gains the lifted shadow; background blur goes to 24 pt and dim to 0.25 with `Motion.snappy`; the menu springs out of the item (5.3) |
| finger moved >= 10 pt before commit | long press cancelled; peek reverts with `Motion.snappy`; the movement becomes a page/search drag |
| finger released before commit | normal tap (launch) |
| after commit, finger moves >= 10 pt from the press point | menu closes, **edit mode starts with this item already picked up** under the finger (section 8.3); haptic `impact(light)` |
| after commit, finger keeps still for another 1.0 s **(est.)** | menu closes, edit mode starts, item picked up (follows the finger if it moves later); haptic `impact(light)` |
| after commit, finger lifts | menu stays open; the item stays lifted |

The lifted item is drawn above the blurred layer, sharp, at its home position. For widgets the
whole widget frame is the lifted item (today Tessera blurs the widget together with the
background: bug B-3).

### 5.2 Menu content

Order is defined from the item outward (the row nearest the item first):

1. Up to 4 app quick actions (from the app's desktop actions; section 12 CORE-2). Each row:
   title (one line, `Theme.body`), optional subtitle (`Theme.footnote`, secondary colour),
   glyph 20 pt. Hidden for apps without actions.
2. Group separator (8 pt band of `Theme.separator` at 50 % **(est.)**).
3. System rows for the item kind:

| Item | System rows (in order outward) |
|---|---|
| App on a page or in the dock | Edit Home Screen; Remove App (destructive) |
| Folder | Rename; Edit Home Screen; Remove Folder (destructive) |
| Widget | Edit Widget (only if configurable); size choices "Small / Medium / Large" as one row of three glyph buttons (only sizes the widget supports, current one highlighted) **(est.)**; Edit Home Screen; Remove Widget (destructive) |
| Widget stack | Edit Stack; Edit Home Screen; Remove Stack (destructive) |
| App in the App Library | app actions; Add to Home Screen (only when the app is not on any page) |

Destructive rows use `Theme.destructive` for text and glyph and are always last (farthest from
the item). Rows that cannot apply are hidden, never dimmed.

### 5.3 Menu geometry and motion

| Quantity | Value |
|---|---|
| Width | 250 pt **(est.)**; never closer than 16 pt to a screen side |
| Row height | 44 pt, 56 pt with a subtitle |
| Row text inset | 16 pt leading; glyph centred 22 pt from the trailing edge |
| Hairline between rows | 0.5 pt `Theme.separator` |
| Corner radius | 14 pt **(est.)** |
| Material | `Material { kind: "thick" }` light/dark (over the blurred home it reads as a near-opaque pale or dark panel) |
| Gap to item | 10 pt |
| Vertical side | below the item if the item's centre is in the upper half of the screen, else above |
| Horizontal anchor | item in columns 0-1: menu leading edge aligned to the item's leading edge; columns 2-3: trailing edge to the item's trailing edge; full-width widgets: centred |
| Glyph side | glyphs on the trailing side for menus anchored left, on the leading side for menus anchored right **(est.)** |
| Open | scale 0.3 -> 1 from the corner nearest the item, opacity 0 -> 1, `spring(0.35, 0.8)` **(est.)** |
| Close | scale -> 0.6, opacity -> 0, `spring(0.25, 1.0)`; blur/dim return with `Motion.snappy`; lifted item settles to scale 1 and loses the shadow |
| Row press | row background `Theme.fill` while the finger is on it; finger may slide across rows (highlight follows, haptic `selection` per row change); action fires on lift over a row |

### 5.4 Dismissal

- Tap anywhere outside the menu and the lifted item: closes; the tap is consumed (does not launch).
- Tap the lifted item: closes the menu and launches the app (folder: opens; widget: launches) **(est.)**.
- A drag starting outside the menu: closes, consumed.
- Home key/gesture, lock, an app coming to front, CC/NC opening: close immediately.

---

## 6. Edit mode (jiggle)

### 6.1 Entering

- "Edit Home Screen" in any long-press menu.
- Touch-and-hold on empty wallpaper (no item under the finger) on a home page for 0.5 s;
  haptic `impact(light)` **(est.)** (missing today: bug B-4).
- Holding or dragging after a long-press menu commit (5.1).
- In the App Library, dragging an icon out (10.6).
- Edit mode is `ShellState.editMode = true`; it is a home-screen-wide state (every page, the
  dock and open folders jiggle).

### 6.2 Leaving

Done button; tap on empty wallpaper (not on an item, not on a control); home key/gesture
(3.2); locking; an app coming to front. Leaving commits the layout, removes empty pages and
persists. Items stop jiggling by springing their rotation to 0 (`Motion.snappy`).

### 6.3 Visuals

| Element | Spec |
|---|---|
| Jiggle | each icon/folder rotates sinusoidally between -1.8 deg and +1.8 deg with period 0.26 s +- 10 % (random per item), plus a vertical bob of +-0.5 pt at the same frequency, random phase per item so neighbours never move in sync **(est.)** |
| Widget jiggle | +-0.7 deg, same period range **(est.)** (big rotations look wrong on large frames) |
| Start | amplitude ramps from 0 to full over 150 ms (no jump) |
| Minus badge | 22 pt circle, `Material { kind: "thick" }` grey with a 10 x 2 pt dark minus bar; centre at the tile's top-left corner shifted 4 pt inward; rotates with the item; appears with `spring(0.35, 0.7)` from scale 0.3; touch target 44 x 44 |
| Labels | stay visible |
| Badges | hidden in edit mode |
| Top bar | left: "+" capsule 44 x 32 (Add Widget, opens gallery); right: "Done" capsule, text `Theme.headline`; both material capsules centred in the status band (y 6..38 on the FP4), x inset 16, clear of the camera cutout and inside the display corners; they fade/scale in with `Motion.snappy`. The status bar fades out while the home screen is in edit mode (as the reference does), so the capsules never share the band with it. (Below the band, at y 50..82, they covered the remove badges of the first and last icons of the top row, which start at y 65.) |
| Dots | dots face always visible in a material capsule (2.5) |
| Search pill | hidden |
| Taps on items | do not launch; tap on a folder opens it (edit mode continues inside) |
| Widgets | tap on a configurable widget flips it to its configuration face (9.6) |

### 6.4 Removing

- Minus on an app: confirmation sheet with title "Remove "<App>"?", message "It stays in the
  App Library.", buttons "Remove from Home Screen" (destructive) and "Cancel". Confirm:
  item shrinks to scale 0 and fades (`spring(0.3, 1.0)`), the rest re-packs with springs,
  haptic `impact(light)`. The app goes to `layout.hidden` (App Library only). Uninstalling
  apps is not a Home Screen feature in Tessera.
- Minus on a folder: confirmation "Remove folder "<Name>"?", message "Its apps stay in the App
  Library."; confirm hides all its apps.
- Minus on a widget/stack: confirmation "Remove widget?"; no undo.
- The long-press menu's destructive rows go through the same confirmations.

### 6.5 Adding widgets: the gallery

"+" opens `Tessera.Widgets` `WidgetGallery` as a sheet (detents: large). Spec of the sheet:

- Header: grab handle, a search field filtering widgets by name/description, "Done".
- Top: up to 4 featured previews (one per widget, its most useful size), 2 per row, live
  previews at true size scaled 0.8 **(est.)**.
- List: one row per widget (glyph + name). Tapping a row pushes a detail page: horizontally
  paged previews, one per supported size, at true size, with page dots; name and one-sentence
  description above; "Add Widget" button below (full width, 50 pt, accent colour).
- Add Widget: the sheet closes, the widget lands at the top of the current page (existing
  items spill forward), haptic `impact(light)`, still in edit mode.
- Drag (P2): touch-and-hold on any preview lifts it; the sheet slides down; the widget then
  behaves like a picked-up widget on the grid (section 8).

### 6.6 Page editor (P2)

Tap the dots capsule in edit mode:

- Home content zooms out (`spring(0.45, 0.9)`) into a grid of page thumbnails (each a 0.3x
  live render of the page, 3 per row **(est.)**), on the blurred, dimmed wallpaper.
- Under each thumbnail a 24 pt check circle: checked = visible page, unchecked = hidden page.
  Hidden pages keep their layout but are skipped by paging and dots; at least one page stays
  visible.
- Hidden pages show a minus badge; minus deletes the page (its apps go to the App Library) after
  confirmation.
- Thumbnails can be dragged to reorder pages (same lift/spring rules as icons).
- "Done" or tap outside returns to edit mode on the page that was tapped last.

---

## 7. Folders

### 7.1 Folder tile (on the grid or in the dock)

| Part | Spec |
|---|---|
| Platter | 60 x 60 continuous-corner square like an app tile, `Material { kind: "thin", source: Backdrops.wallpaper }` (light translucent over the wallpaper) |
| Mini grid | 3 x 3 mini icons of 13 pt, gap 3.5 pt, block centred (7 pt inset) showing the first 9 apps of the first folder page |
| Label | folder name, like an app label |
| Badge | sum of its apps' badges **(est.)** |
| Pressed | same 20 % veil as icons |

### 7.2 Creating and naming

- Created only by drop-with-dwell in edit mode (8.5): app A dropped onto app B.
- Default name: the shared category of A and B (same category table as the App Library);
  otherwise the category of B; otherwise "Folder".
- A folder holds up to 9 apps per folder page and up to 15 pages (135 apps) **(est.)**.
- A folder never contains folders or widgets.
- When its last app leaves, the folder disappears (its place re-packs). A folder with one app
  stays a folder.

### 7.3 Open/close

| Quantity | Value |
|---|---|
| Panel | 312 x 312 pt, always this size regardless of app count **(est.)** |
| Panel position | horizontally centred; vertical centre at 45 % of screen height (y about 383) **(est.)** |
| Corner radius | 38 pt **(est.)** |
| Material | `Material { kind: "overlay" }`-style light veil: light mode white 30 %, dark mode black 35 % over the blurred home **(est.)** |
| Grid in panel | 3 x 3 app cells (60 pt icons with labels), column pitch 92, row pitch 98, content block centred **(est.)** |
| Pages | horizontal paging inside the panel with the same pager rules as 3.1 (no Today/App Library); dots (7 pt, white) 12 pt above the panel's bottom edge when >1 page |
| Title | folder name, `Theme.title1` (28 pt bold), `Theme.onWallpaper`, centred, baseline 20 pt above the panel |
| Background | home content (pages + dock) blurs to 30 pt and the wallpaper dims (`folderOpen`, 11); home content scales to 0.96 **(est.)** |

Open (tap on the tile, `ShellState.folderOpen = true`):

- The panel grows out of the tile: its frame interpolates from the tile rect (scale 60/312) to
  the panel rect; each mini icon flies from its mini-grid position/size to its full cell
  position/size; labels fade in during the last 40 % of progress; title fades in from 50 %.
- Spring `spring(0.45, 0.85)` **(est.)** (Tessera `Motion.appLaunch` 0.42/0.88 is acceptable).
- Only the first folder page animates out of the mini grid; other pages are off-panel.

Close (tap outside the panel, home key/gesture, launch of an app from the folder after the app
window covers the screen):

- Reverse geometry back into the tile, `spring(0.4, 1.0)` **(est.)**; the folder page shown at close
  time is the one that collapses (the mini grid always shows page 0 at rest).
- Interruptible: a tap on the tile while closing reopens from the current progress.

### 7.4 Inside an open folder

- Tap an app: launch (launch origin = the app's cell rect in the panel). The folder stays open
  underneath; it closes without animation when the app is in front, so returning home shows
  the folder closed **(est.)**.
- Long press an app: long-press menu as on the grid (Remove App removes it from the folder).
- Edit mode in the folder: apps jiggle, drag reorders within the folder (same dwell rules, no
  folder-in-folder), dragging to the panel's left/right edge flips folder pages, dragging past
  the panel bounds by >= 24 pt **(est.)** closes the folder (`spring(0.3, 1.0)`) and the app
  continues under the finger on the home page.
- Rename: in edit mode the title becomes a text field (rounded 10 pt material field with a
  clear button); outside edit mode, "Rename" in the folder's long-press menu does the same.
  Empty name reverts to the previous name.

### 7.5 Folders in the dock (P2)

Allowed: a folder occupies one dock slot; tapping it opens the same panel (panel is centred as
usual; it grows out of the dock tile).

---

## 8. Drag and drop (edit mode)

### 8.1 Pick-up

- In edit mode, a drag on an item starts after >= 6 pt of travel (no hold needed); outside
  edit mode, per 5.1.
- The item: scale 1 -> 1.15 (`Motion.snappy`) **(est.)**, label fades out in 100 ms, jiggle
  stops (rotation springs to 0), lifted shadow, drawn above everything including the dock.
- The touch offset inside the item is preserved; the item follows the finger 1:1.
- Haptic `impact(light)` at pick-up.

### 8.2 Target finding

On every move, using the dragged item's **centre** (not the finger):

| Hit | Candidate |
|---|---|
| inside the central 60 % (36 x 36) of another app tile, dragged item is an app | merge (create folder) |
| inside the central 60 % of a folder tile, dragged item is an app | merge (add to folder) |
| anywhere else in the grid area | insertion index = the slot whose cell rect contains the centre (for widgets: the nearest legal widget anchor) |
| inside the dock platter, dragged item is an app/folder | dock insertion index from x |
| within 24 pt **(est.)** of the left/right screen edge | page flip candidate |
| over the status band or the edit top bar | no change (keep last candidate) |

A candidate is applied only after it has been stable for a dwell time:

| Candidate | Dwell | Effect when applied |
|---|---|---|
| insertion (grid or dock) | 0.10 s **(est.)** | the layout is re-packed with a hole at the insertion index; neighbours spring to their new slots `spring(0.4, 0.85)` **(est.)** |
| merge | 0.45 s **(est.)** | target tile's backing platter appears behind it and grows to 1.2x the tile (`spring(0.3, 0.8)`); haptic `selection`; target stays highlighted while hovered |
| page flip | 0.55 s, repeating every 0.7 s while held | pager animates one page; haptic `selection`; flipping right from the last page creates a new empty page (and a new dot) |

Leaving a merge candidate shrinks the platter back. The current hover state is reverted if the
finger moves on before the dwell expires (no flicker).

### 8.3 Dock rules

- Dock not full (< 4): hovering the dock opens a gap; dock icons re-spread with
  `spring(0.4, 0.85)` (x positions from 2.4 for n+1 items).
- Dock full: nothing shifts; dropping there returns the item to its last grid slot.
- Dragging an item out of the dock closes its gap once the centre leaves the platter.
- Widgets can never go into the dock.

### 8.4 Drop

- On release: the item springs from its current position to its slot with `Motion.bouncy`
  (0.5, 0.7), scale 1.15 -> 1, label fades in, jiggle resumes; haptic `impact(light)`.
- Merge drop: the dragged icon scales to 0.25 into the target's mini-grid slot
  (`spring(0.35, 0.9)`); if a folder was created, the target app's tile cross-fades into the
  folder tile; the folder is not opened automatically **(est.)**; haptic `notification(success)`.
- The release velocity is not used for placement (no throwing).

### 8.5 Cancel rules

- Lock / screen off / an incoming app window (call) during a drag: the item returns to its
  original slot with `Motion.snappy`; edit mode ends.
- A second finger: ignored for the drag (multi-item pick-up is P2: while one item is held,
  tapping other items adds them to a stack under the finger with a count badge).
- Top-edge gestures (NC/CC) and the bottom home gesture must not start while an item is held
  (core arbitration: the homescreen claims `activeGesture` for the drag; see CORE-3).

---

## 9. Widgets

### 9.1 Content rules (all built-in widgets)

- Margins: 16 pt standard, 11 pt for layouts built from inner platters/rings.
- Minimum text size 11 pt; respect `Theme.textScale` with layouts that do not clip at 1.3x.
- At most four pieces of information in a small widget; larger sizes add information, not
  just bigger type.
- Light and dark appearance: light backgrounds in light mode, dark in dark mode; content colour
  never carries meaning alone.
- Placeholder: while data is not available (first load, no source), draw the static frame and
  semi-opaque rounded bars where text will appear; never an empty frame or a spinner.
- Data changes animate (numbers roll, bars grow) in <= 2 s.
- No app name and no app icon inside the widget (the widget gallery and label show it).
- Background: each widget may draw its own branded background (e.g. a sky gradient for
  weather); otherwise the frame is `Material { kind: "thin", source: Backdrops.wallpaper }`.

### 9.2 Built-in widget catalog (Tessera)

| Widget | Sizes | App launched on tap | Small shows | Medium adds | Large adds |
|---|---|---|---|---|---|
| Clock | S M L | clock | analog face, city | 4 world cities | day/night ring + list |
| Weather | S M L | weather | place, temperature, condition glyph, high/low | 6-hour strip | 5-day list |
| Calendar | S M L | calendar | weekday, date, next event | next 3 events | today + tomorrow agenda |
| Batteries | S M L | settings (battery page) | phone + up to 3 accessories as rings | 4 rings with %, names | list with names and % |
| Stack | S M L | (current widget's app) | see 9.5 | | |

Each catalog entry gets an `appId` field (task W-1).

### 9.3 Labels

Widgets on the Home Screen have no label in Tessera **(est.; the reference shows the app
name under widgets; keep off for a cleaner grid)**. Stacks have no label.

### 9.4 Interaction on the Home Screen

- Tap (anywhere without an inner target): launch the widget's app, launch origin = widget frame.
- Inner targets (medium/large only, P2): rows of the calendar agenda deep-link to that event
  (`AppModel.launch` with an argument, needs core support); minimum target 44 pt tall.
- Press feedback: whole widget scales to 0.97 with `Motion.snappy` and back (exists).
- Vertical swipe on a stack pages the stack (9.5) and does **not** start search; a vertical
  swipe on a plain widget starts search as anywhere else.
- Horizontal swipe on any widget pages the Home Screen.
- Long press: menu per 5.2.

### 9.5 Widget stacks

- A stack is one grid item of one size holding 2..10 widgets of that size.
- Created in edit mode by dropping a widget onto another widget of the same size after the
  merge dwell (0.45 s); the target shows a stacked-cards platter (two offset frames) while
  hovered **(est.)**. Also available as "Stack" in the gallery (default contents: Weather,
  Calendar, Clock, Batteries).
- Paging: vertical, 1:1 with the finger, rubber band at the first/last widget
  (`Motion.rubberBand(offset, height, 0.55)`); release target = `round(project(pos, v))`
  limited to +-1; spring `spring(0.36, 1.0)`; haptic `selection` on each settled page change.
- Indicator: a vertical column of 5 pt dots, 4 pt apart, placed 6 pt outside the widget's
  trailing edge, visible while touching/animating and for 1.0 s after **(est.)**; on the
  rightmost column it is drawn inside the frame instead.
- Smart rotation: when the Home Screen becomes visible (unlock, app close), the stack may move
  to the most relevant widget (time-of-day rules exist: weather in the morning, calendar 30 min
  before an event, batteries when the phone is below 20 %). It never rotates while visible,
  at most once per 15 min **(est.)**, and never within 10 min of the person paging it manually.
  A rotation animates like a normal page change.
- Edit Stack (long-press menu or tap on a stack in edit mode): sheet listing the stack's widgets
  as previews; drag handles reorder, swipe-left deletes, minus removes; two switches:
  "Rotate automatically" (default on) and "Suggest widgets" (default off; reserved). Removing
  down to one widget turns the stack back into that widget. Dragging a widget out of the sheet
  onto the grid (P2) moves it out of the stack.
- UI text must not use the reference platform's name for stacks; use "Stack" (the current
  gallery label in `WidgetCatalog.qml` borrows that name and is to be renamed, W-5).

### 9.6 Configurable widgets

Weather (place), Clock (city, analog/digital), Calendar (which calendars) are configurable.

- In edit mode, tap the widget (or "Edit Widget" in its menu): the widget flips about its
  vertical axis (`spring(0.45, 0.9)`, 0 -> 180 deg; the back face shows when the angle passes
  90 deg) into a configuration card that grows to 338 x 354 centred on screen **(est.)** over a
  dimmed, blurred home. The card lists the widget's options as rows (pickers push a list
  inside the card). Tap outside: the card shrinks and flips back, showing the new data.
- Configuration is stored per placed instance in the layout (`config` object on the widget item).

### 9.7 Today page

| Part | Spec |
|---|---|
| Position | page -1, left of page 0; swipe right on page 0 |
| Background | wallpaper blurred 30 pt and dimmed 0.2 in proportion to how far the Today page is on screen (`t = clamp(-pos, 0, 1)`) **(est.)** |
| Header | a search field (36 pt tall, radius 10, material) at y 56 **(est.)**; tapping it opens search (`ShellState.searchOpen = true`) |
| Content | widgets on the same 4-column grid (same x positions as the home pages), vertical scroll when taller than the screen, rubber band at both ends |
| Footer | "Edit" capsule button centred 24 pt below the last widget; enters edit mode for the Today page (widgets jiggle, minus badges, "+" adds via the gallery, drag reorders) |
| Persistence | `layout.today` list in the home layout JSON (default: Clock S, Batteries S, Weather M, Calendar M) |
| Date line | none (the status bar shows the time); the current Tessera date heading may stay as a P2 decision |
| Dock/dots | faded out (2.4) |

---

## 10. App Library

### 10.1 Placement

Page n (after the last visible home page). Swiping left from the last page reveals it with the
same pager. Home key returns to page 0. The dock and dots fade out. `ShellState.appLibraryOpen`
is true while it is the pager target.

### 10.2 Grid mode (default)

| Part | Spec |
|---|---|
| Search field | x 16 .. 377, y 52 .. 88 (36 tall), radius 10, `Material { kind: "thin" }`, magnifier glyph + placeholder "App Library" in `Theme.body` secondary colour **(est.)** |
| Card grid | 2 columns; card 158 x 158 (same as a small widget); x 27.5 and 207.5; first card top y 104; row pitch 158 + 36 (label) + 12 = 206 **(est.)** |
| Card platter | radius 22 (`Theme.radius.widget`), `Material { kind: "thin", source: Backdrops.wallpaper }` |
| Card slots | 2 x 2 slots inside 14 pt padding with 10 pt gap -> slots 60 x 60 |
| Large icon | 60 pt app tile in a slot; tap launches; no label |
| Cluster | the 4th slot shows a 2 x 2 cluster of 26 pt icons (gap 8) when the category has more than 4 apps; tap opens the category view |
| Card label | category name, `Theme.footnote` semibold **(est.)**, `Theme.onWallpaper`, centred, 8 pt below the card |
| Scrolling | vertical, whole page incl. the search field; rubber band at both ends; scroll offset is kept while the library stays open and resets to top when it is left |
| Badges | shown on large icons (2.3) |

Card rules:

1. **Suggestions** (always first): 4 large icons, no cluster. Ranking: launches in the last
   14 days, weighted by how close the launch time-of-day is to now (+-2 h window counts double)
   **(est.)**; padded with default apps when history is short.
2. **Recently Added** (second): newest installs first; 3 large + cluster; hidden if empty.
3. Category cards: apps grouped by category (10.3). Order of cards: by total launches of the
   category's apps in the last 14 days, descending; ties by name **(est.)**. Within a card,
   apps ordered by launches (most used = first large icon), ties by name.
4. A category with <= 4 apps shows all of them as large icons and no cluster; empty categories
   are hidden.
5. Each app appears in exactly one category card (plus possibly Suggestions/Recently Added).

### 10.3 Categories

Mapped from the freedesktop `Categories` key; the first matching row wins (specific before
generic):

| Card | freedesktop categories |
|---|---|
| Social | Chat, InstantMessaging, Telephony, Email, ContactManagement, VideoConference, Network+Chat |
| Productivity | Office, Calendar, ProjectManagement, WordProcessor, Spreadsheet, Presentation, TextEditor, Finance |
| Utilities | Utility, System, Settings, FileManager, Calculator, Clock, Accessibility, Security, TerminalEmulator, PackageManager |
| Entertainment | Game, AudioVideo, Audio, Video, Music, Player, TV |
| Creativity | Graphics, Photography, Camera, 2DGraphics, 3DGraphics, Recorder |
| Information & Reading | News, Education, Science, Reference, Dictionary, Maps, Geography, Weather, Viewer |
| Other | everything else |

(Current Tessera mapping is equivalent; keep `Library.js` pure and tested.)

### 10.4 Category view (cluster tap)

- A folder-like panel grows out of the card (same motion as 7.3), 352 pt wide, height up to
  70 % of the screen, radius 38, title (category name) above as in folders **(est.)**.
- Apps in a 4-column grid of icons with labels (pitch 82 x 98) **(est.)**, vertical scroll
  inside the panel when they do not fit.
- Tap app: launch. Long press: library menu (10.5). Tap outside / home: close back into the card.

### 10.5 List mode (search)

Entered by tapping the search field (keyboard appears, field focused) or by pulling the grid
down when it is scrolled to the top by >= 60 pt **(est.)** (no keyboard).

| Part | Spec |
|---|---|
| Background | wallpaper blurred 40 pt + dimmed (dark mode 0.45 black, light mode 0.25 white veil) **(est.)** |
| Field row | search field shrinks to make room for "Cancel" (text button, accent colour) on the right; `spring(0.35, 1.0)` |
| List | all apps alphabetically, grouped by first letter (non-letters under "#"); section header 28 pt tall, `Theme.footnote` semibold secondary, translucent (not opaque white bars); rows 60 pt: 40 pt icon at x 16, name `Theme.body` at x 72; hairline separators inset 72 |
| Index | A-Z + "#" column at the right edge, 11 pt semibold accent; scrubbing jumps to the section (haptic `selection` per letter); letters without apps are drawn at 40 % and jump to the next section |
| Filtering | as the person types: case-insensitive match on name (prefix of any word ranks first, then substring), then keywords/generic name; sections collapse to a flat ranked list while a query is non-empty **(est.)** |
| Keyboard | scrolling the list dismisses the keyboard; Enter launches the first result |
| Exit | "Cancel" (clears query, returns to grid), home key, swiping right to the last home page |

### 10.6 App Library long press and drag

- Long press (0.5 s) on any app (card icon, category view, list row): menu with that app's quick
  actions and "Add to Home Screen" (only if the app is not on any page; it calls
  `Registry.object("homescreen").addApp(appId)` and the app goes to the end of the last page;
  haptic `notification(success)`) **(missing today: bug B-6)**.
- Long press then drag >= 10 pt: the menu closes, the App Library slides away to the right
  (pager animates to page n-1), edit mode starts, the app follows the finger as a picked-up
  icon and is placed wherever it is dropped (8.4). If the app was already on a page, this drag
  moves it **(est.)**; otherwise it un-hides it.

---

## 11. Wallpaper

### 11.1 State table (home variant)

| State (ShellState) | Wallpaper dim (black veil) | Wallpaper blur | Wallpaper zoom | Driver |
|---|---|---|---|---|
| idle home | 0 | 0 | 1.0 | |
| Today page visible fraction t | 0.2 t | 30 pt x t | 1.0 | pager position (needs CORE-4) |
| folderOpen | 0.35 | 30 pt | 1.0 | spring `Motion.snappy` |
| appLibraryOpen (grid) | 0.35 | 30 pt | 1.0 | spring |
| App Library list mode | 0.45 | 40 pt | 1.0 | (homescreen/applibrary veil above the wallpaper) |
| search progress p / open | 0.3 p | 30 pt x p | 1.0 | 1:1 while dragging |
| long-press menu (peek t / committed) | (handled by the homescreen blur of its own content plus) 0.1 t / 0.25 | | 1.0 | 5.1 |
| app in front | n/a | n/a | 1.1 | spring `Motion.gentle` |
| locked, unlock progress u | lock wallpaper | | 1 + 0.1 (1 - u) | 1:1 |

When several apply, take the maximum dim and maximum blur. Blur of the wallpaper is a GPU
effect on the cached layer, never a shader re-render (existing rule). With the software
renderer, blur is replaced by an increased dim (+0.15) **(est.)**.

### 11.2 Parallax

- Wallpaper translates up to +-10 pt on each axis in proportion to device tilt relative to a
  slowly adapting rest pose (existing `Parallax` singleton); the art is oversized by 12 pt per
  side so no edge shows.
- Icons, widgets and the dock do not move with tilt.
- Off: reduce motion, app in front, no accelerometer, lock screen idle with display dimmed.

### 11.3 Dark appearance

- Each wallpaper has a dark palette (exists). Optional setting "Dim wallpaper in dark mode"
  adds a 0.2 black veil to the home variant in dark mode **(est.)** (P2).

---

## 12. Cross-cutting

### 12.1 Accessibility

| Element | Role / name / description |
|---|---|
| App icon | `Accessible.role: Button`, name = app name, description = "N notifications" when badged; double-tap launches; long-press action "Show actions" |
| Folder | Button, name = "<Name> folder", description = "N apps" |
| Widget | `Accessible.role: Grouping`, name = widget name, description = its main text (e.g. "Lakeside, 21 degrees, partly cloudy") |
| Stack | name = "Stack", description = current widget; increment/decrement actions page it |
| Dots | `Accessible.role: Slider`-like: name "Page x of y", increment/decrement actions page |
| Search pill | Button "Search" |
| Minus badge | Button "Remove <name>" |
| Edit bar | "Add widget", "Done" buttons |
| App Library card | Grouping named by category; each icon a Button; cluster "More <category> apps" |

Also:

- Every interactive element has a touch target >= 44 x 44 pt.
- Labels scale with `Theme.textScale` up to 1.3 and then truncate; the grid does not change.
- **Reduce motion**: launch/close/folder/category zooms become 200 ms crossfades; jiggle is
  replaced by static minus badges and a 2 pt upward offset of items; parallax off; unlock
  fly-in off; springs are applied as `snapTo` where `Motion` says so (existing `timeScale`).
- **Reduce transparency** (when core exposes it, CORE-5): every Material uses its opaque
  fallback colour.

### 12.2 Dark mode

- Labels, badges, dots: unchanged (they sit on the wallpaper).
- Dock / pill / folder / menu materials switch to their dark tints (`Theme.materials`).
- App icons (P2, CORE-6): a dark icon variant in dark mode: the tile background is darkened to
  15-20 % luminance and the glyph keeps its hue, generated by the `appicon` provider from the
  normal icon when the app ships no dark icon (`?appearance=dark`). Optional "tinted" variant:
  greyscale glyph tinted with one accent colour on a dark tile.
- Widgets switch palettes with `ShellState.darkMode` (exists).

### 12.3 Edge cases

| Case | Behaviour |
|---|---|
| App uninstalled while visible | its icon shrinks and fades (`spring(0.3, 1.0)`), the page re-packs; inside a folder the folder re-packs; empty folder disappears |
| App reappears within 3 s (AppModel reload) | keeps its old slot (grace period, est.) |
| App installed while in edit mode | appended after edit mode ends |
| Layout file corrupt | default layout, previous file kept as `homescreen.json.bak` |
| Pages > 15 | further apps go to the App Library only |
| Rotation | Home Screen stays portrait; ignore orientation changes |
| RTL locale (P2) | grid fills right-to-left; Today page on the right of page 0, App Library on the left; swipe directions mirror |
| Notification banner arrives during a drag | banner shows; drag continues |
| CC/NC opened during a long-press peek | peek cancelled |
| Two fingers on the pager | first finger owns the drag; second ignored |
| Screen off during folder open | folder closes; edit mode ends |

---

## 13. Current Tessera vs spec

Observed with the prebuilt trunk binaries (`build/bin/tessera-shot`, xvfb/GL, mock mode,
2026-06-01 10:30 fake time). Screenshots used for this section were written to
`/tmp/spec-homescreen/` and are not committed.

### 13.1 What exists and is right (keep)

- Paged 4 x 6 grid, Today page (-1) and App Library (n) on one spring; 1:1 tracking, rubber
  band, flick projection limited to one page, catching a moving page; home key returns to page 0
  (verified: `homePage` 1 -> 0 after `{"key":"home"}`).
- Dock (4 apps, no labels, material), badges on icons, dock/dots fade towards Today/Library.
- Pull-down search with 260 pt travel, 20 % + projection rule, detent haptic (verified:
  drag 200 pt -> `searchOpen` true).
- Long-press menu at 0.5 s with medium impact, blurred home, lifted icon sharp (icons only),
  "Edit Home Screen" and destructive "Remove App"; long-press then drag enters edit mode with
  the icon picked up (verified: menu.png, drag-end.png).
- Edit mode: wiggle (+-1.5 deg, 100-136 ms per half period), minus badges, "+" and "Done",
  live reorder with neighbour springs, edge page flip (0.55 s), new page past the last,
  drop-with-dwell creates a folder (0.45 s) (verified: Photos dropped on Music -> "Media" folder).
- Folders: zoom out of the tile, rename, drag reorder, drag out onto the grid; tap outside closes
  (verified `folderOpen` true -> false).
- App Library: search field, Suggestions / Recently Added / category cards with 3 big + 4 mini,
  category folder, A-Z list with scrubber.
- Widgets: frame, clock, weather, calendar, batteries, stack with time-of-day rotation, gallery
  sheet.
- Wallpaper: procedural art, light/dark palettes, dim/zoom rules from ShellState, tilt
  parallax, cached layer.

### 13.2 What is wrong (exists but differs from the spec)

| Area | File / component | Now | Spec |
|---|---|---|---|
| Grid metrics | core `Theme.grid` / `Theme.iconSize`, homescreen `HomeScreen.qml` | 62 pt tiles, 88.25 column pitch, 96 row pitch, first row at 76 | 60 / 90 / 98, first row 72 (2.2) |
| Widget heights | homescreen `widgetHeight()`, widgets `WidgetFrame` (square `cell`) | large widget 337 x 337 (square) | 338 x 354; height = (rows-1) x 98 + 60 (2.6) |
| Dots and search pill | `HomeScreen.qml` `PageDots` + `SearchPill` | both drawn at once, stacked (dots at y 678, Search pill at y 711..740) | one control with two faces (2.5) |
| Folder panel | `FolderView.qml` `panelH = rows * cellH + pads` | panel height shrinks with app count (3 apps: one row, about 134 pt tall) | fixed 312 x 312 (7.3) |
| Folder capacity | `HomeLayout.js` | max 9 apps, one page | 9 per page, up to 15 pages (7.2) |
| Menu order/placement | `ContextMenu.qml` | system rows only; menu always left-anchored for column 0; glyph always trailing | 5.2 / 5.3 rules (anchor by column, above/below by half, order from item outward) |
| Peek | `HomeScreen.qml` long press | no progressive blur before the commit; blur pops in at 0.5 s | progressive peek 0.15-0.5 s (5.1) |
| Edit top bar | `HomeScreen.qml` `editBar` | pills at y 40..68: top 4 pt inside the 44 pt status band | in the band with the status bar faded out (6.3; first fixed as y 50..82, which covered two remove badges) |
| Folder mini grid in edit mode | `FolderIcon.qml` + minus badge | minus badge covers the top-left mini icon (drag-end.png) | badge sits on the tile corner; mini grid inset 7 pt keeps the first mini icon visible |
| App Library Suggestions | `Library.js` / `CategoryCard.qml` | 3 large + cluster | 4 large, no cluster (10.2) |
| App Library card size | `CategoryCard.qml` | 172 pt cards, about 65 pt big icons | 158 pt cards, 60 pt slots (10.2) |
| App Library list | `AlphaList.qml` | opaque white section bars over a light veil; dark-mode look not checked | translucent headers over a blurred, dimmed wallpaper (10.5) |
| Widget stack name | `WidgetCatalog.qml` | gallery label uses the reference platform's feature name | "Stack" (9.5) |
| Today page | `TodayPage.qml` | fixed 4 widgets, date heading, no blur, no search field, no edit, no scroll | 9.7 |
| Dark icons | core appicon provider | icons identical in light and dark | dark variant (12.2, P2) |

### 13.3 What is missing

- Home content zoom/fade on app launch and close; unlock fly-in (4.2, 4.3).
- Long press on empty wallpaper -> edit mode; hold-to-edit after the menu (5.1, 6.1).
- App quick actions in the menu (needs core AppModel actions).
- Widget tap launches its app; inner targets; stacks swipeable on the Home Screen (9.4).
- Widget long-press menu: lifted sharp widget, "Edit Widget", size choices (5.2).
- Configurable widgets and the flip-to-configure card (9.6).
- Stack creation by drop and the Edit Stack sheet (9.5).
- Page editor (6.6).
- App Library long-press menu and drag to Home Screen (10.6); usage-ordered categories.
- Folders in the dock, folder badge sums, new-app dot.
- Accessibility metadata: no `Accessible.*` property exists in any QML file of homescreen,
  applibrary or widgets.
- Wallpaper blur (only dim exists) for folder/App Library/Today/search.

### 13.4 Broken when run (observed)

| # | What | Repro (prebuilt trunk) | Observed | Expected |
|---|---|---|---|---|
| B-1 | Adding a weather widget to the Home Screen renders a clock | `tessera-shot --script "[{\"js\":\"Registry.object('homescreen').addWidget('weather','small')\"},{\"wait\":600}]"` | layout JSON has `{"type":"widget","widget":"weather","size":"small"}` but the tile shows the analog clock; same when a medium calendar is added first (calendar renders correctly, the later weather small still shows a clock). `Tessera.Widgets/WeatherWidget` alone renders correctly, so the fault is in `modules/homescreen` (`HomeItem.qml` -> local `WidgetHost.qml`: the `widget` binding / `_create()` ordering on a recycled delegate) | the widget named in the layout |
| B-2 | Widgets on the Home Screen are inert | add a widget, `{"tap":[110,160]}` | `foregroundAppId` stays "" (`HomeItem.qml` sets `enabled: false` on the WidgetHost; touch layer has no widget branch) | weather app launches with the widget frame as origin; a stack pages vertically |
| B-3 | Widget long-press menu blurs the widget itself | add a medium calendar, `{"press":[196,160]},{"wait":900}` | widget is blurred together with the background; menu has only Edit Home Screen / Remove Widget | widget stays sharp and lifted; Edit Widget (if configurable) + sizes |
| B-4 | Long press on empty wallpaper does nothing | `{"press":[300,600]},{"wait":1200},{"release":[300,600]},{"expect":{"editMode":true}}` | exit 6: `editMode` false (`handleLongPress` returns when `hit()` is empty) | edit mode |
| B-5 | Holding an icon still never enters edit mode | `{"press":[152,107]},{"wait":2500},{"release":[152,107]},{"expect":{"editMode":true}}` | exit 6: menu stays open, `editMode` false | edit mode after 0.5 + 1.0 s |
| B-6 | App Library icons have no long-press menu; removed apps cannot be put back from the UI | swipe to the App Library, `{"press":[62,147]},{"wait":900}` | only the press dim; no menu, no drag-out | menu with "Add to Home Screen"; drag to a page |
| B-7 | Folder panel collapses to the app count | create a 2- or 3-app folder and open it (README script) | one-row panel about 134 pt tall with an empty band at the bottom of the panel's material | fixed 312 x 312 panel |
| B-8 | Dots and search pill overlap in meaning and space | default home with 2 pages (`addWidget('calendar','large')`) | dots row and the Search pill both visible, stacked above the dock | one control (2.5) |
| B-9 | Edit-mode buttons intrude into the status bar band | `--state '{"editMode":true}'` | "+"/"Done" capsules start at y 40 (status band ends at 44) | the status bar steps aside and the capsules sit centred in the band (6.3); y 50 covered the top row's remove badges |

---

## 14. Implementation tasks

Each task touches exactly one module/app directory. Core/shell changes are tasks for
`modules/core` or `shell` (architect) and are marked as such; dependent module tasks keep a
local workaround until they land. Sizes: S < half a day, M about a day, L multi-day.
Every task adds QML tests under its module's `tests/` that simulate touches and assert state,
and updates the module README (Behavior, objectNames, Known gaps).

### P0 (broken or core to the feel)

**HS-1 (modules/homescreen, S) Fix widget type on the Home Screen (B-1).**
Make `HomeItem`'s widget host create the widget named in the layout regardless of delegate
reuse order (create on `slot` change, not on default values; drop the `"ClockWidget"` default).
Acceptance: `test_addedWidgetRendersItsType` adds `weather/small`, `calendar/medium`, `battery/small`
in that order and asserts each loader item's `objectName`/type; screenshot
`screens/home-widgets.png` shows weather + calendar; tessera-shot step
`{"js":"Registry.object('homescreen').addWidget('weather','small')"}` renders the weather tile.

**W-1 (modules/widgets, S) Catalog `appId` and tap signal.**
Add `appId` to each `WidgetCatalog` entry (clock, weather, calendar, settings for batteries) and
an `appFor(widgetId, widgetItem)` helper (stack: current child). Acceptance:
`test_catalogEntriesHaveApps`; existing gallery tests pass.

**HS-2 (modules/homescreen, M) Interactive widgets on the Home Screen (B-2, 9.4).**
Tap on a widget launches `WidgetCatalog.appFor(...)` with the widget frame as `launchOrigin`;
vertical drags that start on a stack are routed to the stack (not search); horizontal drags
still page. Acceptance: `test_tapWidgetLaunchesItsApp` (asserts `AppModel.launch` /
`ShellState.launchingAppId`), `test_verticalSwipeOnStackPagesStack` (stack `currentIndex` 0 -> 1,
`searchProgress` stays 0), `test_verticalSwipeOnPlainWidgetOpensSearch`; tessera-shot
`[{"js":"...addWidget('weather','small')"},{"tap":[110,160]},{"wait":900},{"expect":{"appVisible":true}}]`.

**HS-3 (modules/homescreen, S) Edit mode by holding (B-4, B-5).**
Long press 0.5 s on empty wallpaper of a home page enters edit mode (`impact(light)`); after a
menu commit, 1.0 s more without moving enters edit mode with the item picked up.
Acceptance: `test_longPressEmptySpaceEntersEditMode`, `test_holdAfterMenuEntersEditMode`,
`test_longPressOnTodayOrLibraryDoesNotEnterEditMode`; expect steps from B-4/B-5 exit 0.

**AL-1 (modules/applibrary, M) Long-press menu and "Add to Home Screen" (B-6, 10.6).**
Menu on card icons, category view icons and list rows; "Add to Home Screen" only for apps not
on any page (`Registry.object("homescreen").layoutModel` lookup; call `addApp`). Haptic
`notification(success)`. Write only `launchOrigin`/`launchingAppId`. Acceptance:
`test_longPressShowsMenu`, `test_addToHomeScreenUnhidesApp` (with a fake homescreen object in
the Registry), `test_menuHiddenActionWhenAlreadyOnHome`; screenshot
`screens/applibrary-menu.png` (+ `-dark`).

**HS-5 (modules/homescreen, S) Fixed folder panel (B-7).**
`FolderView` panel 312 x 312 independent of app count, title 20 pt above, grid centred.
Acceptance: `test_folderPanelSizeIndependentOfCount` (2 apps and 9 apps -> same rect);
screenshot `screens/home-folder.png` regenerated.

**HS-6 (modules/homescreen, S) Single page control (B-8, 2.5).**
Merge `PageDots` and `SearchPill` into one control with two faces and the timing rules
(dots while paging + 1.5 s, search otherwise, dots-only in edit mode, none for 1 page).
Keep objectNames `pageDots` and `searchPill` on the faces. Acceptance:
`test_pillShowsSearchWhenIdle`, `test_pillTurnsToDotsWhilePaging`, `test_pillReturnsAfterDelay`,
`test_singlePageNeverShowsDots`, `test_editModeShowsDotsCapsule`; screenshots
`screens/home.png` (search face) and `screens/home-paging.png` (mid-drag, dots face).

**HS-7 (modules/homescreen, M) Long-press peek and lifted widgets (B-3, 5.1, 5.3).**
Progressive blur/dim/scale 0.15-0.5 s, commit at 0.5 s; the lifted item (icons and widgets)
drawn sharp above the blur; menu anchoring by column/half, row order from the item outward,
row slide-highlight with `selection` haptics. Acceptance: `test_peekBlurGrowsBeforeCommit`
(blur radius > 0 at 0.35 s, menu closed), `test_widgetStaysSharpWhenLifted`,
`test_menuAboveForLowerHalfAndReversed`, `test_menuAnchorsRightForRightColumns`,
`test_slideAcrossRowsSelectsOnLift`; screenshots `screens/home-menu.png`,
`screens/home-menu-low.png` (icon in row 5), `screens/home-widget-menu.png`.

### P1

**CORE-1 (modules/core, M; architect) Reference grid tokens.**
`Theme.iconSize.app/dock = 60`; `Theme.grid.columnPitch = 90`, `rowPitch = 98`, `top = 72`,
`firstColumnX = 31.5`, `widgetOverhang = 4`, `widgetRect(col,row,w,h)`, `widgetSize(size)`;
dock platter tokens (2.4); folder panel tokens (`Theme.folder.panel = 312`, pitches 92 x 98,
radius 38). Note: changes visible layout of homescreen/widgets/applibrary; land together with
HS-4/W-2. Acceptance: tst_core asserts values on the 393-wide profile and that
`widgetSize("large")` is 338 x 354.

**HS-4 (modules/homescreen, M) Adopt reference geometry.**
Use CORE-1 tokens for icons, labels (80 pt max width, shadow), widget rects, dock positions
(even spread for n < 4), dots/pill y, edit bar y 50 (B-9). Acceptance:
`test_gridAndDockGeometry` updated to the 2.2 table, `test_largeWidgetIsTallerThanWide`,
`test_dockSpreadsFewerIcons`, `test_editBarClearsRemoveBadges`; all `screens/home*.png` regenerated.

**W-2 (modules/widgets, S) Frame sizes from the grid.**
`WidgetFrame` takes its size from `Theme.grid.widgetSize(size)` (158, 338 x 158, 338 x 354);
review every widget's large layout for the taller frame; 16/11 pt margins; min text 11 pt.
Acceptance: `test_sizesMatchHomeGrid` updated; screenshots `<widget>-light/dark.png` regenerated.

**HS-8 (modules/homescreen, M) Home content on launch, close and unlock (4.2, 4.3).**
Home-content layer scale/opacity driven by `appVisible`, `launchingAppId`, `iconRect()` and
`lockProgress`; launched icon hidden while its window is out. Reduce motion: crossfade.
Acceptance: `test_launchZoomsHomeAboutIcon` (layer scale > 1.05 and origin near the icon after
launch), `test_closeReturnsHomeLayer`, `test_unlockFlyIn` (scale 1.25 at lockProgress 0 -> 1 at 1),
`test_reduceMotionUsesFade`; tessera-shot mid-animation shot `screens/home-launch-mid.png`
(`[{"tap":[152,107]},{"wait":120},{"shot":...}]`).

**HS-9 (modules/homescreen, M) Drag-and-drop polish (8.1-8.5).**
Pick-up scale 1.15 + label fade + `impact(light)`; merge platter growth behind the target
(1.2x) with `selection`; merge drop shrinks into the mini grid + `notification(success)`;
full-dock rejection; empty pages removed on exit; cancel on lock/app-in-front; claim
`activeGesture` during a drag (with CORE-3). Acceptance: `test_pickUpScalesAndHidesLabel`,
`test_mergePlatterShowsAfterDwell`, `test_fullDockRejectsDrop`, `test_emptyPageRemovedOnDone`,
`test_lockDuringDragRestoresItem`; screenshot `screens/home-drag-merge.png` (mid-dwell).

**CORE-3 (modules/core, S; architect) Gesture claim for home drags.**
Let homescreen set/clear `ShellState.activeGesture = "homedrag"` (README Writes line) so
EdgeSwipeAreas stay disabled while an icon is held. Acceptance: tst_core: with activeGesture
"homedrag", the `home` and `controlcenter` areas do not start.

**CORE-2 (modules/core, M; architect) App desktop actions.**
Parse `[Desktop Action x]` groups (Name, Icon, Exec) into an `actions` role and add
`AppModel.launchAction(appId, actionId)`; mock apps get 1-3 actions each (e.g. mail: "New
message"; phone: "Recent calls"; camera: "Take selfie"). Acceptance: tst_core desktop-entry
parsing test with a fixture file.

**HS-10 (modules/homescreen, S) Quick actions in the menu (needs CORE-2).**
Up to 4 app actions nearest the item, separator band, then system rows; action rows call
`AppModel.launchAction` with the icon rect as launch origin. Acceptance:
`test_menuListsAppActionsFirst`, `test_actionLaunchesWithOrigin`; screenshot
`screens/home-menu-actions.png`.

**HS-11 (modules/homescreen, M) Multi-page folders (7.2, 7.3).**
9 apps per page, horizontal paging in the panel with dots, drag-to-edge flips folder pages,
mini grid shows page 0. Acceptance: `test_folderPagesAfterNineApps`,
`test_folderPanelSwipePages`, `test_dragToPanelEdgeFlipsFolderPage`; screenshot
`screens/home-folder-page2.png`.

**HS-12 (modules/homescreen, L) Today page (9.7).**
Search field, wallpaper-blur/dim proportional to the Today fraction (local veil until CORE-4),
scrollable editable widget list persisted in `layout.today`, "Edit" button, gallery add.
Acceptance: `test_todaySearchFieldOpensSearch`, `test_todayScrollsWhenTall`,
`test_todayEditAddsAndRemovesWidgets`, `test_todayLayoutPersists`; screenshots
`screens/home-today.png`, `screens/home-today-edit.png` (+ `-dark`).

**HS-13 (modules/homescreen, S) Accessibility (12.1).**
`Accessible.*` on icons, folders, widgets, dots, pill, minus badges, edit buttons, menu rows;
reduce-motion behaviours. Acceptance: `test_iconsExposeAccessibleNames` (walk the page layer,
every icon has role Button and a non-empty name; badge count in description),
`test_reduceMotionDisablesJiggleRotation`.

**AL-2 (modules/applibrary, M) Card rules and metrics (10.2, 10.4).**
158 pt cards with 60 pt slots; Suggestions 4 large icons; usage-ordered categories and apps
(launch history kept by the library, persisted unless ephemeral); category view as a 4-column
scrollable panel; pull-down >= 60 pt enters list mode. Acceptance:
`test_suggestionsShowFourLarge`, `test_categoriesOrderedByUsage`,
`test_smallCategoryHasNoCluster`, `test_pullDownEntersListMode`; screenshots
`screens/applibrary.png`, `screens/applibrary-folder.png` (+ `-dark`).

**AL-3 (modules/applibrary, S) Accessibility.**
Names/roles per 12.1 for search field, cards, icons, clusters, list rows, index.
Acceptance: `test_libraryAccessibleNames`.

**AL-4 (modules/applibrary, M) Drag from the App Library to a page (10.6).**
Long press + drag: library emits a request that HomeScreen handles (`Registry` call, e.g.
`homescreen.beginExternalDrag(appId, scenePoint)`; add that API in HS-14). Acceptance:
`test_dragOutRequestsHomeDrag` (fake homescreen records the call).

**HS-14 (modules/homescreen, M) External drags (App Library, gallery).**
`beginExternalDrag(kind, payload, scenePoint)` pages to the last home page, enters edit mode
and continues as a normal pick-up. Acceptance: `test_externalDragPlacesHiddenApp`,
`test_externalWidgetDragFromGallery`.

**W-3 (modules/widgets, M) Stack paging and indicator on the Home Screen (9.5).**
`WidgetStack` 1:1 vertical paging with rubber band, projection, `selection` per settled page,
side indicator (5 pt dots outside the trailing edge, 1 s linger), rotation only when not
visible / rate limited. Acceptance: `test_stackRubberBandsAtEnds`, `test_stackFlickOnePage`,
`test_stackDoesNotRotateWhileVisible`; screenshot `screens/stack-mid-dark.png` regenerated.

**WP-1 (modules/wallpaper, M) State-driven blur (11.1).**
`blur` derived like `dim` (folderOpen, appLibraryOpen, search progress), GPU blur of the cached
layer, software fallback = extra dim. Today blur waits for CORE-4. Acceptance:
`test_blurFollowsFolderAndLibrary`, `test_searchBlurIsOneToOne`, `test_softwareRendererDimsInstead`;
screenshots `screens/wallpaper-blur.png`.

**CORE-4 (modules/core, S; architect) Home pager position in ShellState.**
`ShellState.homePosition` (real, -1..n, written by homescreen) so the wallpaper can blur for
the Today page and dim towards the App Library without a module edge. Acceptance: tst_core
property round trip; homescreen README Writes line updated in the same change.

### P2

**HS-15 (modules/homescreen, L) Page editor (6.6).** Thumbnails, hide/show pages, delete hidden
pages, reorder. Acceptance: `test_pageEditorHidesPage` (dots count drops, paging skips it),
`test_pageEditorReorder`; screenshot `screens/home-pages.png`.

**HS-16 (modules/homescreen, M) Stacks on the grid (9.5).** Drop widget on same-size widget ->
stack; Edit Stack sheet (uses W-4); "Remove Stack". Acceptance: `test_dropWidgetOnWidgetMakesStack`,
`test_stackOfOneBecomesWidget`.

**W-4 (modules/widgets, M) Edit Stack sheet.** List of previews, reorder, delete, two switches
("Rotate automatically", "Suggest widgets"). Acceptance: `test_editStackReorderAndDelete`;
screenshots `screens/stack-edit-light.png`, `-dark`.

**W-5 (modules/widgets, S) Rename the stack.** Catalog/gallery text "Stack" instead of the
reference platform's feature name. Acceptance: existing tests updated; `legal.names` passes.

**W-6 (modules/widgets, M) Configurable widgets (9.6).** Per-instance `config` (weather place,
clock city/face, calendar sources) and a configuration card component. Acceptance:
`test_weatherConfigChangesPlace`.

**HS-17 (modules/homescreen, M) Flip-to-configure host (9.6, needs W-6).** Edit-mode tap and
"Edit Widget" open the card with the flip spring; config saved in the layout. Acceptance:
`test_editWidgetFlipsAndSaves`; screenshot `screens/home-widget-config.png`.

**W-7 (modules/widgets, M) Gallery per 6.5.** Search field, featured previews, per-widget detail
page with horizontally paged sizes, drag-out of previews (calls HS-14). Acceptance:
`test_galleryDetailPagesSizes`, `test_gallerySearchFilters`; screenshots `gallery-light/dark.png`.

**HS-18 (modules/homescreen, S) Folders in the dock, folder badge sums, new-app dot.**
Acceptance: `test_folderCanBeDocked`, `test_folderBadgeSumsApps`, `test_newAppDotClearsOnLaunch`.

**HS-19 (modules/homescreen, M) Multi-item drag (8.5).** Acceptance: `test_tapWhileHoldingAddsToDrag`.

**AL-5 (modules/applibrary, S) List mode visuals (10.5).** Translucent section headers on the
blurred/dimmed wallpaper, ranked flat results while typing, 40 % letters without sections.
Acceptance: `test_queryFlattensSections`, screenshots `applibrary-search.png` (+ `-dark`).

**CORE-5 (modules/core, S; architect) Reduce transparency preference** in ShellState/Theme so
Materials use their fallback colours. Acceptance: tst_core Material fallback test.

**CORE-6 (modules/core, M; architect) Dark/tinted app icon variants** in the `appicon` provider
(`?appearance=dark|tinted&tint=`). Acceptance: provider test compares mean luminance of the dark
variant to the default.

**HS-20 (modules/homescreen, S) Use dark icon variants** when `ShellState.darkMode` (needs CORE-6).
Acceptance: `test_darkModeRequestsDarkIcons`; screenshot `screens/home-dark.png`.

**WP-2 (modules/wallpaper, S) Dim wallpaper in dark mode** option (settings key
`wallpaper.darkDim`, default off). Acceptance: `test_darkDimOption`.

**HS-21 (modules/homescreen, S) Unlock fly-in stagger** (4.3 optional part). Acceptance:
`test_unlockStaggerByRing` (outer ring item still moving when centre item settled).

**HS-22 (modules/homescreen, M) RTL layout** (12.3). Acceptance: `test_rtlMirrorsGridAndPages`.
