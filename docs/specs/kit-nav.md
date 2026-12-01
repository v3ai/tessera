# Kit spec: navigation, bars, lists, scrolling and search

Status: clean-room functional specification for `apps/kit` (Tessera.Kit), written for implementers who
do not read the reference material. Everything below is described in our own words; numbers are
facts or engineering estimates. "Reference platform" means the phone OS whose behaviour Tessera is
inspired by. Values marked **(est.)** are not stated by the sources and are our best engineering
value (often measured from reference figures at a known scale); treat them as tunable defaults, not
as gospel, but do not change them without a screenshot comparison.

Conventions

* Units are points (pt). The app window on the reference phone (Fairphone 4) is **393 x 807 pt**,
  origin at the top-left of the app window, which starts *below* the shell status bar and runs
  *under* the home indicator (bottom 21 pt, `KitTheme.safeBottom`).
* `W`, `H` = window (or stack) width/height. `s` = vertical scroll offset of a page's flickable,
  0 at rest, positive when content has moved up, negative while pulled down (overscroll).
* "Spring (r, d)" = `KitSpring` with `response` r seconds and `dampingFraction` d. Velocities are
  handed over from the finger on every release (`animateTo(target, velocity)`).
* Every new visual element named here gets the listed `objectName`; tests and `app-shot --script`
  steps rely on them.

Contents

1. Overview and design intent
2. Foundations: metrics, floating surfaces, scroll edge effect, springs, scroll physics
3. Navigation stack: push, pop, interactive back swipe
4. Navigation bar and large title
5. Bottom toolbar
6. Tab bar and tab container
7. Lists: inset grouped and plain, rows, swipe actions, section index, pull to refresh
8. Empty states
9. Search
10. Haptics, accessibility, dark mode, reduce motion
11. Edge cases
12. Current Tessera vs spec (what exists, what is wrong, what is broken)
13. Implementation tasks

---

## 1. Overview and design intent

The newest reference design separates every screen into two layers:

* **Content layer**: lists, text, media. It is always edge to edge and scrolls *underneath* the
  bars. The large page title is part of the content: it scrolls with it.
* **Control layer**: navigation bar buttons, the bottom toolbar, the tab bar, the search field.
  These float above the content as separate rounded "floating surfaces" (circles and capsules).
  Bars themselves have no background at rest. Where scrolled content passes under floating
  controls, a **scroll edge effect** (a soft fade, or a hard opaque strip for dense UIs) keeps the
  controls legible.

Three behavioural rules matter more than any pixel:

1. **Everything is interruptible.** A push can be reversed mid-flight by a back tap or a back
   swipe; repeated back taps pop repeatedly; a list can be scrolled while a transition settles.
2. **Gestures follow the finger 1:1** and hand their release velocity to a spring. Decisions on
   release use the *projected* position (position + momentum), not just the position.
3. **One gesture owner at a time.** Horizontal row swipes, the back swipe, vertical scrolling,
   the section index and pull to refresh arbitrate cleanly (section 3.4, 7.3).

Tessera target hardware is a mid-range phone GPU: real-time blur is optional (GL renderer,
`KitSettings.effects`), every surface has a cheap non-blur fallback that must look intentional.

---

## 2. Foundations

### 2.1 Metrics (KitTheme tokens)

Kit-only tokens live outside the `@shared-tokens` block of `KitTheme.qml` (no core change needed).
New tokens are marked NEW; changed ones show the old value.

| Token | Value | Notes |
|---|---|---|
| `navBarHeight` | 44 | top bar height, unchanged |
| `barButtonSize` NEW | 44 | diameter of a circular bar button; height of text/grouped capsules |
| `barMargin` NEW | 16 | leading/trailing inset of top-bar groups |
| `barGroupSpacing` NEW | 8 (est.) | gap between two separate floating groups in one bar |
| `largeTitleHeight` | 52 | large-title row (34 pt bold text, single line) |
| `largeSubtitleHeight` NEW | 22 (est.) | optional line under the large title (15 pt) |
| `bottomBarHeight` NEW | 48 (est.; figures show 46-48) | bottom toolbar items and search capsule |
| `floatingInset` NEW | 27 (est.; measured 27-28 at 393 pt) | side and bottom inset of floating bottom chrome |
| `tabBarHeight` | 62 (was 49) (est.; measured 61) | floating tab capsule height |
| `tabPlatterInset` NEW | 4 (est.) | selection platter inset inside the tab capsule |
| `accessoryHeight` NEW | 48 (est.) | tab-bar accessory (mini player) height |
| `rowHeight` | 52 (was 44) (est.; measured 52-55) | min height of an inset-grouped row |
| `compactRowHeight` NEW | 44 | dense lists, plain lists without leading media |
| `cardRadius` NEW | 26 (est.) | inset-grouped card corner radius; a one-row card becomes a capsule |
| `insetMargin` | 16 | card side margin, unchanged |
| `rowInset` NEW | 16 | text leading inset inside a card / plain row |
| `iconTile` | 30 (was 29) (est.) | coloured icon tile; radius 8 (est.), leading inset 14 (est.) |
| `iconTextGap` NEW | 14 (est.) | tile right edge to text |
| `separatorTrailingInset` NEW | 16 (est.) | separators stop 16 pt before the card's right edge |
| `sectionSpacing` NEW | 35 (est.) | vertical gap between cards (no header) |
| `indexWidth` NEW | 16 | visual width of the section index column |
| `indexHitWidth` NEW | 30 (est.) | touch strip of the section index |
| `indexRowHeight` NEW | 14 (est.; measured 13.8) | per-letter pitch |
| `refreshHoldHeight` NEW | 60 (est.) | content inset held while refreshing |
| `backSwipeEdge` NEW | 20 (est.) | width of the edge strip that always starts a back swipe |
| `touchSlop` NEW | 10 (est.) | movement before any drag gesture claims the touch |

Typography (all Inter, existing ramp): large title 34 Bold (display family), inline title 17
DemiBold, bar subtitle 12 Regular secondary (est.), bar text buttons 17 Regular, row title 17
Regular, row subtitle 15 Regular secondary (est.; was 13), row value 17 Regular secondary,
inset-grouped section header 17 DemiBold secondary, sentence case, **no upper-casing** (est. from
figures; was 13 pt upper case), section footer 13 Regular secondary, plain-list section header 15
DemiBold secondary (est.), tab label 10 DemiBold (est.), section index 11 DemiBold accent (est.).

### 2.2 Floating surface (`KitSurface`, NEW component)

The shape every floating control sits on: circle (one icon), capsule (text, grouped icons, search
field, tab bar), or a concentric rounded rectangle.

| Property | Light | Dark |
|---|---|---|
| fill (no blur) | `rgba(250,250,252,0.86)` (est.) | `rgba(44,44,48,0.86)` (est.) |
| fill (blur available) | `rgba(255,255,255,0.55)` + 24 pt blur of what is behind (est.) | `rgba(40,40,44,0.55)` + 24 pt blur (est.) |
| rim | 0.5 pt inner stroke `rgba(255,255,255,0.7)` top fading to `0.2` bottom (est.) | `rgba(255,255,255,0.18)` (est.) |
| shadow | y 2, blur 12, `rgba(0,0,0,0.10)` (est.) | y 2, blur 12, `rgba(0,0,0,0.35)` (est.) |
| content colour | `KitTheme.label` (monochrome by default) | `KitTheme.label` |
| prominent variant | fill `KitTheme.accent`, content white | same |

* Pressed: the surface scales to 0.94 and the fill brightens by +6% (est.), spring (0.25, 0.8);
  release springs back with the same preset. Disabled content opacity 0.35.
* Blur is only used when `KitSettings.effects` is true (GL renderer) **and** the surface floats
  over content (not inside a sheet over another surface). Never stack a surface on a surface: when
  a sheet covers the bottom toolbar, hide the toolbar (reference behaviour).
* Corner radius: circles and capsules use height/2. Concentric shapes inside a capsule use
  `outerRadius - padding`.

### 2.3 Scroll edge effect (`ScrollEdgeEffect`, NEW, used by Page, Toolbar, TabView)

Where content scrolls under floating chrome, draw an edge effect between content and chrome.

* **Soft** (default): a vertical gradient of the page background colour from alpha 0.92 at the
  window edge to 0 at `chromeExtent + 20 pt` (est.). Top chrome extent = `navBarHeight` (44); bottom
  extent = height of the floating bottom chrome + `floatingInset`. With blur available, also blur
  the content underneath with a radius ramping 0 to 8 pt over the same band (est.).
* **Hard**: an opaque strip of `KitTheme.chromeFill` exactly the chrome extent tall with a hairline
  `KitTheme.separator` at its inner edge (the current Tessera bar look). Used for dense bars, pinned
  plain-list headers, pages that set `edgeEffect: "hard"`.
* Visibility is scrubbed by how much content is under the chrome: top effect opacity =
  `clamp(s / 12, 0, 1)` (est.); bottom effect opacity = `clamp(remaining / 12, 0, 1)` where
  `remaining` is how far the content extends below the visible area. No effect when nothing is
  under the chrome (e.g. at rest on a large-title page).
* One edge effect per edge per page; never stack soft and hard.

### 2.4 Springs used in this area

| Motion | Spring (response, damping) | Notes |
|---|---|---|
| push / pop / back-swipe settle | (0.45, 1.0) (est.) | no overshoot; release velocity normalised by `W` |
| bar items cross-fade | driven by the push progress (no own spring) | |
| inline title appear/disappear | (0.25, 1.0) (est.) | time based, triggered by a threshold |
| tab selection platter | (0.35, 0.80) (est.) | slight overshoot, follows finger when dragged |
| tab bar minimize / expand | `snappy` (0.35, 0.90) | |
| toolbar / tab bar hide on push | progress-driven, then (0.45, 1.0) | |
| swipe actions open / close | `snappy` (0.35, 0.90) | velocity hand-off |
| full-swipe expand of the edge action | (0.25, 0.85) (est.) | |
| row delete collapse | `smooth` (0.50, 1.0) | height to 0, neighbours follow |
| refresh hold / release | `smooth` (0.50, 1.0) | |
| search activate / cancel | (0.35, 1.0) (est.) | |
| scroll-to-top | (0.50, 1.0) (est.) | animates `contentY` |
| bounce back after overscroll | (0.40, 1.0) (est.) | |

### 2.5 Scroll physics (all Kit flickables)

* **Always bounce vertically**, even when content is shorter than the viewport.
* **Rubber band** past an edge: `offset = (1 - 1 / (x * 0.55 / D + 1)) * D`, with `x` the finger
  overshoot and `D` the viewport height (`KitMotion.rubberBand`).
* **Deceleration after a flick** is exponential: velocity is multiplied by 0.998 per millisecond
  ("normal"; 0.99 "fast" for pickers/paging). Travel = `v * 0.998 / (1 - 0.998) / 1000` = about
  `0.5 s * v`. Qt's `Flickable` decelerates at a constant rate, which over-travels short flicks
  and under-travels long ones; see task K-P2-1 (`KitScroll` decay driver). Until then use
  `flickDeceleration: 1500` (est.) and `maximumFlickVelocity: 6000` (est.).
* **Scroll indicator**: a 3 pt wide capsule, 3 pt from the right edge, `rgba(0,0,0,0.35)` light /
  `rgba(255,255,255,0.35)` dark (est.), length proportional to the visible fraction (min 36 pt,
  est.), inset vertically by the bar extents. Appears when scrolling starts, fades out (0.3 s)
  0.5 s after motion stops (est.). Shrinks (does not move) while rubber-banding.
* **Touch delay for highlights**: a row shows its pressed highlight only after the finger rests
  100 ms (est.) without moving, or immediately on release for quick taps; moving more than
  `touchSlop` cancels the highlight and the tap.
* **Scroll to top**: `Page.scrollToTop(animated = true)` animates `contentY` with (0.50, 1.0).
  Triggers: re-tapping the current tab at stack root (6.5), and the shell's status-bar tap (needs a
  shell request, task S-P2-1).

---

## 3. Navigation stack

### 3.1 Structure

`NavigationStack` owns the pages and **one shared bar layer** (NEW). Each `Page` declares its bar
content (title, subtitle, leading/trailing items, toolbar); the stack renders the bar items of the
top page and, during a transition, of the page below, cross-faded by the transition progress `p`.
The large title is not part of the bar; it is the first item of the page's content (section 4.2).

Z order (bottom to top): page below (with its dim), page above (with its leading shadow), soft
top edge effect, shared bar layer, bottom toolbar/tab bar layer, overlays.

### 3.2 Push

`push(componentOrUrl, props)` creates the page and animates `p` from 0 to 1 with spring
(0.45, 1.0), initial velocity 0. Geometry as a function of `p` (1 = settled):

| Element | Value |
|---|---|
| incoming page x | `W * (1 - p)` |
| outgoing page x | `-0.30 * W * p` (parallax) |
| dim over outgoing page | black, opacity `0.10 * p` light, `0.25 * p` dark (est.) |
| incoming page leading shadow | 10 pt horizontal gradient, max alpha 0.12 light / 0.35 dark (est.), opacity `1 - p` faded only at p = 1 |
| outgoing bar items (leading, trailing, inline title) | opacity `clamp(1 - 2p, 0, 1)` |
| incoming bar items | opacity `clamp(2p - 1, 0, 1)` |
| incoming inline title | additionally x offset `+0.25 * W * (1 - p)` (est.) |
| outgoing inline title | x offset `-0.15 * W * p` (est.) toward the back button |
| back button | if both pages show one it stays put (no fade); on the first push from root it fades in with `p` and scales 0.8 -> 1 |
| toolbars | the per-page bottom toolbar items cross-fade like bar items; the toolbar surface itself stays if both pages have one |

* The outgoing page is `visible: false` once `p` = 1 (not destroyed).
* The page below keeps its scroll position and selection state.
* The pushed page's flickable is positioned at its rest offset before the first frame (no visible
  jump; the current code does this with `Qt.callLater`, which can flash).

### 3.3 Pop and interruption

* `pop()` animates `p` from its *current* value to 0 with the current velocity; at 0 the top page
  is destroyed and `p` resets to 1 for the new top page.
* **Back taps are never dropped.** A back tap while a pop is still running pops one more level:
  the page under the animating one becomes the destination; the stack swaps the outgoing pair
  without a visual jump (the in-flight page is destroyed, the next one is placed at x 0 under it,
  and the new pop continues from the same `p` and velocity). Three quick taps from depth 4 land at
  root.
* `push()` during a pop: the pop is completed instantly (page destroyed) and the push starts
  (current behaviour, keep).
* `pop()` during a push: reverses from current `p` with the current velocity (current behaviour,
  keep; it already works).
* A back swipe can start while a push or pop is settling: it grabs `p` where it is (spring
  `snapTo`) and continues 1:1.
* `popToRoot()`: intermediate pages are destroyed immediately, then the top page pops to root with
  the normal animation (current behaviour, keep). Also expose `popTo(page)`.
* Scrolling the incoming page is allowed while `p` settles (the page is interactive as soon as it
  is pushed).

### 3.4 Interactive back swipe

Two entry points, both rightward (left-to-right layouts; mirror for right-to-left):

1. **Edge swipe**: touch starts at `x <= backSwipeEdge` (20 pt, est.). Claims the touch after
   `touchSlop` horizontal movement if `|dx| > |dy|`. Takes precedence over everything in the page
   (including leading swipe actions and horizontal scrollers).
2. **Content swipe** (NEW): touch starts anywhere else in the page content. Claims the touch only
   if all of these hold:
   * horizontal movement `dx >= touchSlop` to the right, and the angle is within 30 degrees of
     horizontal (`dx >= 1.73 * |dy|`) (est.);
   * the item under the press does not claim horizontal drags: Kit `SwipeActions` rows (any row
     with actions), `Slider`, `Toggle` knob drag, `SegmentedControl`, a horizontal `Flickable`
     that can still scroll left (`contentX > originX`), `TextInput`/`TextEdit` with active focus or
     selection, `Sheet` content, the section index, a pager. Kit components set an attached flag
     `KitGesture.claimsHorizontal: true`; app items can set it too;
   * the page's vertical flickable is not already moving (a running vertical scroll wins).

Tracking: `p = 1 - clamp(dx / W, 0, 1)`; the page follows the finger exactly. The page below,
dim, shadow and bar cross-fade are driven by `p` as in 3.2. Selected-row highlight on the page
below (7.1.4) fades with `1 - p`.

Release decision (vx = horizontal finger velocity in pt/s, positive to the right):

* if `vx < -50`: cancel (finger moving back left);
* else commit if `dx + 0.25 * vx > 0.5 * W` (est.) or `vx > 500` (est.);
* otherwise cancel.

Commit animates `p` to 0 with initial velocity `-vx / W`; cancel animates to 1 with the same.
No haptic on commit or cancel (the reference plays none; current Tessera plays an impact: remove).
The keyboard is dismissed when a pop commits. A second finger during the swipe is ignored.
`backGesture: false` on the stack or `Page.backGesture: false` (NEW) disables both entry points
for that page (e.g. a drawing canvas).

### 3.5 Back button

* A circular floating surface, 44 pt, at `x = 16`, vertically centred in the 44 pt bar, showing a
  left chevron glyph (stroke 2.4, 20 pt, label colour). **No back title text** by default (newest
  reference style). `Page.backButtonStyle: "minimal"` (default) or `"titled"` (chevron + previous
  title inside a capsule, max 120 pt, elided; for legacy/accessibility layouts).
* Accessibility name: "Back" + ", " + previous page title.
* Long press (0.5 s, est.) opens a `ContextMenu` anchored to the button listing the pages below,
  nearest first (title, or "Untitled"); choosing one calls `popTo(page)`. Haptic impact (medium)
  when the menu opens (same as other context menus).
* `Page.showBackButton: false` hides it; `Page.leading` items appear right of the back button
  (separate surface, `barGroupSpacing` apart) rather than replacing it.

### 3.6 API summary (NavigationStack / Page)

Keep all existing API and objectNames (`navBar`, `navBack`, `largeTitle`, `inlineTitle`,
`navBarBackground`, `backSwipe`). Additions:

* NavigationStack: `popTo(page)`, `pages` (read-only array), `contentBackGesture: true`,
  signal `transitionProgress(real p)` (for app chrome that must follow, e.g. a custom bottom bar).
* Page: `subtitle`, `largeSubtitle`, `titleColor` (tinted large title), `titleContent` (custom
  centre item, e.g. a segmented control), `backButtonStyle`, `backGesture`, `edgeEffect`
  (`"soft"|"hard"|"none"`), `toolbar` (list of items, section 5), `hidesTabBar`,
  `search` (a `SearchConfig`, section 9), `tabBarMinimize` (`"never"|"onScrollDown"`).

---

## 4. Navigation bar and large title

### 4.1 Bar layout (44 pt, top of the window)

| Item | Geometry |
|---|---|
| back button | circle 44, x 16 |
| leading items | after the back button (gap 8) or at x 16; grouped by the rules below |
| trailing items | right-aligned at `W - 16` |
| inline title | centred in the bar on the window centre; max width `W - 2 * max(leadingExtent, trailingExtent) - 2 * 8`; if it does not fit centred, shift toward the side with more room; elide tail |
| inline subtitle | optional second line, 12 pt secondary (est.), title moves up so the two lines are centred together (17 pt line 20 + 12 pt line 15) |
| custom title content | replaces title/subtitle, same max width |

**Grouping rules for bar items** (both top bar and bottom toolbar):

* consecutive icon-only buttons share one capsule (each 44 wide, capsule height 44);
* every text button gets its own capsule (height 44, horizontal padding 14 pt, est.);
* a prominent button (e.g. Done, rendered as a checkmark or short text) is its own tinted surface
  and sits at the trailing end;
* an explicit `BarSpacer {}` item separates groups;
* never put a text button and an icon button in one capsule.

Bar icon glyphs are 22 pt (est.), label colour; `NavButton.tint` colours only the glyph,
`NavButton.prominent` tints the surface.

### 4.2 Large title

The large title is the first element of the page content (inserted by Page above the flickable's
content via `topMargin`), so it scrolls 1:1 with the content.

* Row: `largeTitleHeight` 52 pt starting at y = 44 (directly under the bar) at rest; text 34 pt
  Bold, x = 16, single line, elided tail, vertically centred with 3 pt more space below than
  above (est.). `titleColor` tints it (default label).
* Optional `largeSubtitle` line under it: 15 pt Regular secondary, adds 22 pt (est.).
* Optional stacked search field (9.3) follows it.
* Content (first section) starts 8 pt (est.) below the last header element.
* Page sets `flickable.topMargin = 44 + 52 (+22) (+search block)`; scroll offset `s` is measured
  from that rest position.

### 4.3 Collapse while scrolling up (s > 0)

* The large title moves up with the content: its y = `44 + headerTop - s`. It is **not faded or
  scaled** while scrolling up (current Tessera fades it: wrong). It disappears under the bar,
  covered by the top edge effect (soft: the background-colour gradient; hard: the opaque strip).
  For the soft style additionally clip the large title at y = 0 so it never draws over the shell
  area.
* The inline title appears when the large title's text baseline crosses the bar's bottom edge:
  show when `s >= 40` (est.), hide when `s < 34` (est.) (hysteresis avoids flicker). Show/hide is
  a time-based transition with spring (0.25, 1.0): opacity 0 -> 1 and y offset +4 -> 0 pt.
* The top edge effect fades in by `clamp(s / 12, 0, 1)`.
* Pages with `largeTitle: false` show the inline title from the start; the edge effect still only
  appears once content is under the bar.

### 4.4 Pull down (s < 0)

* The large title moves down with the content 1:1 (it is part of it; current Tessera leaves it
  pinned at y 44, leaving a gap: broken).
* It also grows: `scale = 1 + 0.12 * clamp(-s / 400, 0, 1)` (est.), origin at the left end of the
  text's vertical centre.
* A pull-to-refresh spinner, if any, appears *above* the large title (7.5).

### 4.5 Bar appearance per state

| State | Bar background | Edge effect | Inline title |
|---|---|---|---|
| large-title page at rest (s <= 0) | none | none | hidden |
| large-title page scrolled (0 < s < 34) | none | fading in | hidden |
| large-title page collapsed (s >= 40) | none | full | shown |
| inline page at rest | none | none | shown |
| inline page scrolled | none | full | shown |
| `edgeEffect: "hard"` | opaque strip appears with the same scrubbing | (it is the effect) | as above |

Bar buttons are always on their own floating surfaces, so they stay legible with no bar
background.

---

## 5. Bottom toolbar (`Page.toolbar`, NEW)

A page may declare bottom toolbar items; they float at the bottom of the window.

* Surfaces sit with their bottom edge at `H - floatingInset` (27 pt, est.); height
  `bottomBarHeight` (48, est.); leading group at x 27, trailing group ending at `W - 27`; a
  flexible item (the search field, or `BarSpacer { flexible: true }`) takes the remaining width;
  spacing between groups 12 pt (measured).
* Grouping rules as in 4.1. Circles are 48 pt in the bottom toolbar (est.).
* The page's flickable gets `bottomMargin = H - toolbarTop + 8` so the last row can scroll above
  the toolbar; a soft bottom edge effect sits behind the toolbar.
* On push/pop, toolbar items cross-fade with `p` (3.2). If only one of the two pages has a
  toolbar, its surfaces slide with that page (x follows the page) instead of fading.
* If the page is inside a `TabView`, the toolbar replaces the tab bar for that page only when the
  page sets `hidesTabBar: true`; otherwise the toolbar sits directly above the tab bar (gap 8).
* When the keyboard is up (window shrinks by more than 120 pt, est.), the toolbar rides on top of
  the keyboard (bottom inset 8 instead of 27, est.); only the search field keeps showing if search
  is active (9.2).

---

## 6. Tab bar and tab container

### 6.1 TabView (NEW container)

`TabView { tabs: [ Tab { title; icon; iconPath; badge; NavigationStack {...} } ... ] }`

* Owns the tab bar, one `NavigationStack` per tab (created lazily on first selection, kept alive
  afterwards; `preload: true` creates all at start), and the shared overlay host.
* Switching tabs is **instant** (no slide, no fade): the previous stack becomes invisible, keeps
  its scroll positions, pushed pages and search state.
* `currentIndex`, `currentStack`, signal `selected(int)`, `reselected(int)`.
* Tab bar visibility: hidden for pages with `hidesTabBar: true`; when such a page is pushed the
  tab bar slides down out of view (y offset `(tabBarHeight + floatingInset) * (1 - p_hidden)`),
  driven by the push progress `p`, so it also follows a back swipe.
* Maximum 5 tabs plus an optional search tab. More than 5: log a warning and drop the extras (no
  "More" tab in Tessera).

### 6.2 Tab bar layout (floating capsule)

| Item | Value |
|---|---|
| capsule | x 27 .. `W - 27` (minus the search circle, if present), bottom at `H - 27`, height 62 (est.) |
| search tab (optional) | separate circle 62 pt at the trailing end, gap 8 (est.) |
| items | equal widths inside the capsule after `tabPlatterInset` (4) padding |
| icon | 24 pt glyph (est.; filled style preferred), centre 21 pt from the capsule top (est.) |
| label | 10 pt DemiBold, baseline 13 pt above the capsule bottom (est.), one line, elided |
| colours | selected icon + label: `KitTheme.accent`; unselected: `KitTheme.label` (not grey: newest reference is monochrome) |
| selection platter | capsule behind the selected item, inset 4 pt from the capsule edges, width = item width; light `rgba(0,0,0,0.06)` over the surface (est.), dark `rgba(255,255,255,0.14)` (est.) |
| badge | red (`KitTheme.red`) capsule, min 18 pt (est.), text 12 pt DemiBold white, centre at icon top-right + (10, -6) (est.); `99+` cap; dot badge 10 pt |

### 6.3 Selection interaction

* Tap an item: platter springs to it (0.35, 0.80) (est.); content switches immediately on touch
  *up* (not down).
* Press and drag along the bar (NEW): the platter follows the finger 1:1 horizontally (clamped
  to the capsule), slightly enlarged (scale 1.08, est.); crossing into another item's half plays
  `KitHaptics.selection()`; release selects the item under the platter centre and springs the
  platter onto it with the release velocity. Dragging vertically out of the bar by more than 40 pt
  (est.) cancels and returns to the original tab.
* No haptic on a plain tap (est.; current Tessera plays a selection tick on tap: keep it only for
  drag crossings).

### 6.4 Minimize on scroll (`tabBarMinimize: "onScrollDown"`)

* When the current page's flickable has scrolled down (content moving up) by 24 pt (est.) since
  the last direction change, with `s > 0`, the tab bar minimizes: the capsule shrinks
  (`snappy`) to a 62 pt circle at the leading inset showing only the selected tab's icon; the search
  circle (if any) stays at the trailing inset; the accessory (6.6) moves down inline between them.
* It expands again when the page scrolls up by 12 pt (est.), when `s <= 0`, or when the minimized
  circle is tapped.
* Labels fade out over the first 40% of the shrink (est.).

### 6.5 Reselect

Tapping the already selected tab: if its stack depth > 1, `popToRoot()` (animated); otherwise the
root page `scrollToTop()`; if already at the top and the page has a stacked search field, focus
it (est.). Emits `reselected(i)`.

### 6.6 Accessory (`TabView.accessory`, NEW)

A floating capsule (height 48, est.) above the tab bar (gap 8, same side insets), for persistent
features such as a mini player. Tapping it is the app's business. When the bar minimizes it
moves inline (reduced width; the app gets `accessoryInline: true` to drop secondary controls).

---

## 7. Lists

### 7.1 Inset grouped list (`InsetGroupedList`, `GroupedListView { inset: true }`)

#### 7.1.1 Geometry

| Element | Value |
|---|---|
| card | x 16 .. `W - 16`, radius `cardRadius` 26 (est.), fill `groupedRowBackground` |
| first section top | 8 pt below the page header (large title / search) (est.) |
| section spacing | 35 pt between a card and the next card when the next section has no header (est.) |
| section header | text 17 DemiBold secondary, sentence case, x = card x + 16, 8 pt above the card; extra 14 pt above the header text when it follows another card (est.) |
| section footer | 13 Regular secondary, x = card x + 16, width card - 32, 8 pt below the card, wraps |
| row min height | 52 (est.); grows with text (padding 11 top/bottom) |
| row text leading | 16 inside the card, or 14 + 30 + 14 = 58 with an icon tile (est.) |
| icon tile | 30 x 30, radius 8, x 14 inside the card, white glyph 18 pt |
| trailing | value text, then accessory (chevron 13 pt, tertiary, stroke 2.4) with 8 pt gap, 16 pt from the card edge |
| separator | hairline, from the row's text leading to `cardRight - 16`; none after the last row |
| pressed fill | `KitTheme.pressedFill` over the row, clipped by the card corners |

A section with exactly one row of height <= 52 is drawn as a capsule (radius = height/2), which
the 26 pt radius gives automatically.

#### 7.1.2 Row variants (existing `ListRow` API, keep)

title only; title + value; title + subtitle (two lines); title + switch (tap anywhere on the row
toggles; switch drag works); checkmark (selection lists: trailing check in accent); destructive
(title in red, centred text option `centered: true`, NEW); icon tile; custom trailing content.
New: `leadingContent` slot (avatars 40 pt in plain lists), `accessory: "chevron"|"info"|"none"`,
`compact` (44 pt).

#### 7.1.3 Pressed and selection feedback

* Highlight appears after the 100 ms touch delay (2.5) or on quick release; it is removed with a
  0.25 s fade on release for rows that act in place (toggle, checkmark).
* Rows that push a page keep their highlight while the new page slides in. When the user comes
  back, the highlight fades out as the pop progresses (driven by `1 - p`, so a cancelled back swipe
  restores it), then clears.

#### 7.1.4 Plain list style (`GroupedListView { inset: false }`)

* Rows edge to edge, separators from text leading to `W - 16`.
* Section header: 15 DemiBold secondary, x 16, height 36 (est.), **pinned** at the top of the
  visible area while its section scrolls (stays below the bar), with a hard background
  (`KitTheme.background` at 0.94 alpha, est.) while pinned. Inset-grouped headers do not pin.

#### 7.1.5 GroupedListView correctness (model-backed lists)

* Section header delegates must read the section name from the injected context property, not a
  `required` property (headers are reused; reported stale letters after jumps).
* The row's `index` must stay bound after model inserts/removes.
* Defaults: `currentIndex: -1`, `keyNavigationEnabled: false` (a text field in the header must
  keep focus while the model filters).
* `header` slot that participates in Page's top-margin logic (stacked search, 9.3), and
  `positionViewAtSection(name)` (section index).

### 7.2 Swipe actions (`SwipeActions`)

#### 7.2.1 API

`trailingActions` (drag left; `actions` stays as an alias) and `leadingActions` (drag right), each
`[{ name, text, icon, color, style: "normal"|"destructive" }]`; `fullSwipe: true` (trailing) /
`leadingFullSwipe: true`; signal `triggered(name)`; methods `open(side)`, `close()`,
`trigger(name)`. **`actions[0]` is the edge-most action** (rightmost for trailing, leftmost for
leading) and the one a full swipe performs. A `destructive` action defaults to `KitTheme.red`
and, when triggered by full swipe, removes the row visually (7.2.4).

#### 7.2.2 Layout

* Buttons fill the row height, sit behind the row content, ordered from the edge inward.
* Natural width per button: `max(74, textWidth + 2 * 16)` (est.); icon + text variant: 22 pt
  glyph above 13 pt text; icon-only: 74 wide.
* Text 15 pt Medium white (`KitTheme.onAccent` once added), single line.
* Inside an inset card the buttons are clipped by the card's rounded corners. While the row is
  closed (reveal < 0.5 pt) the button layer is not drawn at all (no colour fringe on the
  corners; currently visible on rounded cards).

#### 7.2.3 Gesture

* Claims the touch after `touchSlop` horizontal movement within 30 degrees of horizontal (est.),
  only if the list is not already scrolling; then the list cannot scroll until release. A
  vertical-first move leaves the touch to the list.
* Starting a swipe on another row first closes the open row (spring), then tracks the new one.
* Tracking: row content x follows the finger 1:1. Let `R` = revealed width, `A` = sum of natural
  widths.
  * `R <= A`: every button is drawn at `natural * R / A` (they unfold together, edge-most at the
    edge).
  * `R > A` and full swipe disabled: rubber band beyond `A` (`rubberBand(R - A, A)`), buttons
    share the extra width proportionally.
  * `R > A` and full swipe enabled: tracks 1:1; once `R >= T` with `T = max(A + 40, 0.55 * rowWidth)`
    (est.) the edge-most button animates (0.25, 0.85) to cover the whole revealed width and the
    others slide under it; crossing back below `T` reverses it. Each crossing plays
    `KitHaptics.impact(Light)`.
* Release (`v` = finger velocity, negative = leftward for trailing):
  * expanded past `T`: perform the edge action (7.2.4);
  * else open at `A` if `R + 0.2 * |v| >= 0.5 * A` and not moving back toward closed faster than
    300 pt/s (est.);
  * else close. Open and close use `snappy` with the release velocity.
* Leading side mirrors all of the above. The edge back swipe (3.4, first 20 pt) wins over
  leading actions.

#### 7.2.4 Performing an action

* Tap on an action button or full-swipe release: `triggered(name)`.
* Destructive full swipe: the row content continues off screen (x to `-rowWidth`) with the release
  velocity, then the row's height collapses to 0 with `smooth` while rows below move up; the app
  removes the model item in `triggered` (the component must tolerate being destroyed at any point,
  see section 11, case 11). `KitHaptics.impact(Medium)`.
* Non-destructive (flag, archive-to-another-place, pin): the row springs closed after the action
  fires; the app updates state.
* An app may veto with `confirm: true` on the action: the row stays open and the app shows an
  `ActionSheet`; `close()` afterwards.

#### 7.2.5 Closing an open row

Any of: tap on the row content (the tap does **not** activate the row), tap anywhere else in the
list or bar, the list starts scrolling, another row starts swiping, the page is popped, the
keyboard opens. Only one open row per list (the list keeps a reference).

### 7.3 Section index (`SectionIndex`, NEW; `GroupedListView.sectionIndex`)

* Shown when `sectionIndex` (array of titles, e.g. A..Z and "#") is non-empty and the list has at
  least 2 sections and 20 rows (est.). Avoid together with trailing chevrons (design guideline;
  apps decide).
* Layout: a column of titles centred at `x = W - 8` (measured), each `indexRowHeight` 14 pt,
  11 pt DemiBold accent colour; vertically centred in the visible list area between the top bar
  extent and the bottom chrome. If the column does not fit (keyboard, small window), keep the first
  and last title and replace every other dropped run with a small dot "•" (est.).
* Touch strip: `indexHitWidth` 30 pt (est.) from the right edge, full column height plus 8 pt
  above/below.
* Interaction: touch down jumps immediately; dragging up/down scrubs. The list jumps (no
  animation) so the target section header sits right under the top chrome. A title without rows
  jumps to the next title that has rows (the last section if none follows). Each change of target
  plays `KitHaptics.selection()`. While tracking, the column gets a subtle capsule backdrop
  (`KitTheme.tertiaryFill`, est.) and a 56 pt letter bubble may appear 24 pt left of the column
  (`showsBubble`, default false).
* The index claims vertical drags starting in its strip (the list does not scroll) and horizontal
  ones (no back swipe from there).

### 7.4 Pull to refresh (`PullToRefresh`)

* Pull distance `d = max(0, -s)` (content overscroll).
* Spinner: 28 pt (est.), `secondaryLabel` (overridable `color`), centred horizontally, its centre
  at `y = 44 + d / 2` (est.) in window coordinates, i.e. in the gap opened above the large title
  (large-title pages) or above the first content (inline pages). It is drawn under the large title
  and the bar.
* Progress reveal while pulling: the spinner's 8 ticks (est.) appear one by one as
  `d / threshold` goes 0 to 1 (no arrow glyph; current Tessera shows an arrow: wrong), threshold
  80 pt (est.; was 70).
* **Trigger during the drag**: when `d` reaches the threshold while the finger is still down, the
  refresh starts immediately (`refresh()` signal, `KitHaptics.impact(Light)`, ticks start
  rotating). It does not wait for release (current Tessera triggers on release: wrong). Pulling
  back above the threshold afterwards does not cancel.
* Release while refreshing: content settles at `s = -refreshHoldHeight` (60 pt) instead of 0 with
  `smooth`, keeping the spinner visible above the title. Scrolling down from there is allowed; the
  hold applies only at the top.
* `refreshing = false`: the spinner scales to 0.6 and fades (0.2 s, est.), then the content
  springs back to `s = 0` only if it is still within the hold region (never yank content the user
  has scrolled).
* Setting `refreshing = true` programmatically at the top animates the hold open (`smooth`).
* One trigger per pull; a new pull while refreshing does nothing.
* Large title page: the large title moves down with the content (4.4) and the spinner sits above
  it.

---

## 8. Empty states (`EmptyState`)

Used for "no content yet", "no results" and "can't load" situations, inside or instead of a list.

* Placement: centred horizontally; vertically centred in the visible content area (below the
  page header, above the bottom chrome), raised by 5% of that height (est.). It scrolls/bounces
  with the page if the page has a flickable (place it in the flickable's content).
* Icon: 48 pt glyph in `tertiaryLabel` (style `"plain"`, default), or style `"platter"`: a 48 pt
  circle filled with the tint at 18% alpha with a 24 pt tinted glyph (est.).
* Title: 17 pt DemiBold, **secondary label colour** (est. from figure; was title3 label colour),
  centred, wraps, max width 300.
* Message: 17 pt Regular secondary (est.; was callout 16), 2 pt below the title.
* Actions: `actionText` -> tinted `KitButton` (compact), 16 pt below the message; optional
  `secondaryActionText` -> plain button below it.
* Presets (functions or a `kind` property):
  * `kind: "search"` with `query`: magnifier icon, title `No Results for "<query>"`, message
    "Check the spelling or try a new search.";
  * `kind: "loading"`: a 28 pt spinner replaces the icon, title "Loading..." (secondary);
  * `kind: "error"`: warning icon, message from the app, action "Try Again".
* Appear/disappear: cross-fade 0.2 s (est.) when the list becomes (non-)empty; no fade on first
  display.
* Accessibility: title and message read as one element; the action is a separate button.

---

## 9. Search

### 9.1 Search field anatomy (`SearchField`, existing component, extended)

| Part | Value |
|---|---|
| height | 36 inline/stacked (current), 48 in the bottom toolbar (est.) |
| shape | capsule (radius height/2) (was 10 pt corners) |
| fill | inline: `KitTheme.tertiaryFill`; toolbar: floating surface (2.2) |
| magnifier | 17 pt glyph, secondary, x 12 (est.) |
| text / placeholder | 17 Regular, label / secondary, x 36 (est.) |
| clear button | 17 pt filled circle with an x, secondary, appears when text is non-empty, 8 pt from the trailing edge; tap clears and keeps focus |
| cancel | inline/stacked: "Cancel" text button (17 accent) that slides in from the right while active; toolbar: a 48 pt circular surface with an x glyph to the right of the field |

Behaviour: `textEdited` on every keystroke (apps filter live; `debounce` ms optional, default 0);
Return -> `accepted()`, keyboard hides, search stays active; `Escape` key = cancel; Enter key type
"search", predictive text off; `scopes: [...]` shows a `SegmentedControl` (height 32) 8 pt below
the field while active, `scopeIndex`.

### 9.2 Placement A: bottom toolbar (default for list root pages)

`Page.search: SearchConfig { placement: "toolbar"; placeholder; ... }`

* Inactive: the field is a toolbar item (5). With up to two other toolbar items it is an expanded
  flexible capsule; with three or more it collapses to a 48 pt magnifier circle (est.).
* Activate (tap): other toolbar items fade out (0.15 s); the field expands to full width minus
  the close circle; focus + keyboard. The window shrinks for the keyboard (compositor), so the
  field rides 8 pt above the keyboard (5). Spring (0.35, 1.0).
* The page shows `search.suggestions` (Component: recent searches, inline list) while the text is
  empty, and `search.results` (Component) or a filtered list while typing; with no matches, an
  `EmptyState { kind: "search" }`.
* Close circle (or Escape, or back swipe): clears text, hides keyboard, restores the toolbar and
  the original content (reverse animation).

### 9.3 Placement B: stacked under the large title (inline lists)

`SearchConfig { placement: "stacked"; hidesWhenScrolling: true }`. Used where the search scope is
the list on screen (contacts, notes, messages).

* Layout: the field is part of the page header in the content: 36 pt high, x 16 .. `W - 16`,
  8 pt (est.) below the large title row, 10 pt (est.) above the first section. Page adds its
  height to the header (`topMargin`).
* Scrolls with the content. With `hidesWhenScrolling`, when scrolling ends with the field
  partially under the bar, snap: more than half hidden -> scroll until fully hidden; otherwise back
  to fully shown (spring (0.35, 1.0); est.). Pulling down from the top always reveals it.
* Activate (tap): the large title row collapses (height 52 -> 0) and bar items fade, so the field
  moves up into the bar area (field y = 4 pt, est.) while the "Cancel" text slides in from the
  right and the field shrinks to make room; spring (0.35, 1.0). The content below is replaced by
  suggestions/results (as 9.2); the underlying list is not dimmed (est.).
* Cancel reverses: clears text, hides keyboard, large title and bar items return, scroll position
  restored to where it was before activation.
* The back swipe still works while search is active (it cancels search and pops).

### 9.4 Placement C: search tab

`TabView { searchTab: SearchTab { style: "page"|"button" } }`

* `"page"`: a normal tab whose root page has a stacked search field and a landing page
  (suggestions, categories).
* `"button"`: tapping the search circle immediately activates a toolbar-style search over the
  current tab's content (keyboard up, field above it); cancelling returns to the previous tab.

### 9.5 Recent searches

Optional helper `RecentSearches { storeKey; max: 10 }` providing a list section titled "Recent"
with a trailing "Clear" text button in the header; rows swipe-to-delete (destructive trailing
action); tap re-runs the query.

---

## 10. Haptics, accessibility, dark mode, reduce motion

### 10.1 Haptics

| Event | Haptic |
|---|---|
| push / pop / back swipe commit or cancel | none |
| back button long-press menu opens | impact Medium (context-menu rule) |
| tab tap | none (est.) |
| tab platter drag crosses an item | selection |
| swipe action full-swipe threshold crossed (either way) | impact Light |
| destructive full-swipe performed / action button tapped | impact Medium |
| section index target changes | selection |
| pull to refresh triggers | impact Light |
| search activate / cancel | none |

### 10.2 Accessibility

* Every bar button has an accessible name (icon buttons need `accessibleName`; NavButton warns
  in debug if both text and name are empty).
* Focus order: back button, leading items, title (as heading), trailing items, content, toolbar,
  tab bar.
* The large title and inline title expose the same heading; only the visible one is in the tree.
* Swipe actions are exposed as custom accessibility actions of the row ("Delete", "Flag").
* Section index exposes an adjustable element ("Section index, A"); increment/decrement jumps.
* Tab items: role tab, "selected" state, badge read as "3 items".
* Text scale (`KitTheme.textScale`): row heights grow with text; bar titles scale up to 1.3x then
  elide; tab labels cap at 1.2x (est.); the large title may wrap to two lines above 1.3x (est.).
* Minimum touch targets 44 x 44 (index strip 30 wide is the documented exception, full height).

### 10.3 Dark mode

All colours come from `KitTheme` tokens that already switch; new tokens listed in 2.2, 6.2. The
soft edge effect uses the page background (`groupedBackground` black in dark). Pressed fills use
`pressedFill`. Shadows stronger in dark (2.2). Spinner and index colours from tokens.

### 10.4 Reduce motion

* Push/pop: replace the slide by a 0.15 s cross-fade of the pages (bar items cross-fade too);
  the interactive back swipe still slides (finger driven) and settles instantly on release.
* Tab platter, inline title, toolbar/search transitions: jump (KitSpring does this by itself).
* Swipe actions and pull to refresh stay finger driven; their settle springs jump.
* Reduce transparency (needs a shell setting, task S-P2-2): floating surfaces use opaque fills
  (`tertiaryBackground`) and no blur.

---

## 11. Edge cases

1. **Push of a page whose component fails**: stack unchanged, warning logged (keep).
2. **Pop at depth 1**: no-op; back swipe disabled at root.
3. **Window resize** (keyboard, rotation in future): pages re-layout without restarting a
   transition; an in-flight transition keeps `p`.
4. **Back swipe started on a row with leading swipe actions**: within the 20 pt edge strip the
   back swipe wins; elsewhere the row wins.
5. **Back swipe over a horizontal carousel**: carousel scrolls until it reaches its left bound;
   a new gesture after that may start the content back swipe.
6. **Back swipe while a Sheet is presented**: disabled (overlays capture input).
7. **Scroll during push settle**: allowed on the incoming page.
8. **Very long titles**: inline title elides; large title elides (or wraps at large text scale);
   back-button menu titles elide at 240 pt.
9. **Empty list with large title**: large title still collapses only if the content can scroll;
   because lists always bounce, pulling down still stretches the title.
10. **Model row removed while its swipe actions are open**: component closes silently, no warnings.
11. **Swipe-action row destroyed mid-animation** (filter while swiping): no TypeErrors, springs
    stop (task K-P0-3).
12. **Pull to refresh on a page that becomes hidden** (tab switch): refreshing state is kept;
    the hold is restored when coming back.
13. **Section index with a filtered list**: index titles follow the visible sections; jumping to
    a missing letter uses the next-available rule.
14. **Search activated, then tab switched**: search state is kept per tab; keyboard hides.
15. **Tab reselect during a push animation**: completes as `popToRoot()` from the current state.
16. **Double tap on a row that pushes**: only one page is pushed (ListRow already ignores the
    double-click event; NavButton handles `onDoubleClicked` as a click, so a double tap on a
    "+" that pushes must be debounced: ignore an identical `push()` source within 300 ms, est.).
17. **Text scale change at runtime**: bars and rows re-layout; `topMargin` recalculated
    (`headerHeight` binding), scroll offset preserved.
18. **Right-to-left**: mirror all x geometry, swipe directions and the back swipe direction.

---

## 12. Current Tessera vs spec

Sources read: `apps/kit/qml/*.qml`, `apps/kit/README.md`, `apps/kitgallery/qml/*`, the
`docs/core-requests/kit-*.md` files. Run with the prebuilt `build/bin/tessera-app-kitgallery`
(`apps/tools/app-shot.sh`, software renderer, scale 2) and a probe Qt Quick Test run with
`tessera-qmltest`; screenshots in `/tmp/spec-kit-nav/` (not committed).

### 12.1 What exists and is right (keep)

* `NavigationStack`: slide with 30% parallax, dim, edge shadow, spring push/pop, edge back swipe
  that follows the finger 1:1 and hands velocity to a spring, `popToRoot`, push-during-pop and
  pop-during-push both handled (probe: `nav.push(); nav.pop()` during the push settles at depth 1,
  page at x 0).
* `Page`: flickable auto-detection, `topMargin` management, `scrollOffset`, `collapse`,
  `scrollToTop()`, objectNames used by tests.
* `ListSection`/`ListRow`/`InsetGroupedList`: first/last detection, rounded first/last rows,
  separators inset to the text, switch rows, checkmark, destructive, icon tiles.
* `GroupedListView`: virtualized inset cards with sections.
* `SwipeActions`, `PullToRefresh`, `SearchField`, `TabBar`, `EmptyState` exist with tests.
* KitSpring velocity hand-off and reduce-motion handling.

### 12.2 Broken when run (observed)

| # | Where | Observed | Expected |
|---|---|---|---|
| B1 | `Page.qml` large title | Scrolling up 12 pt fades the large title to about 55% opacity (`opacity: 1 - collapse * 1.6`, collapse over 44 pt); it looks washed out mid-scroll (`scroll-mid-a.png`). | Title moves with the content at full opacity and disappears under the bar (4.3). |
| B2 | `Page.qml` pull down | Dragging the Navigation page down 200 pt: the content moves down but the large title stays pinned at y 44 (`y: navBarHeight - max(0, scrollOffset)`), leaving a ~110 pt gap between title and first section (`nav-pull.png`). | Title moves down with the content and scales slightly (4.4). |
| B3 | `PullToRefresh.qml` | Pull shows a down arrow that flips; refresh fires only on release; after release the content snaps back to rest and the spinner is drawn at y~100 in the 12 pt gap between the large title and the first section header, overlapping both (`lists-ptr2.png`). | Progressive spinner, trigger during drag, content held 60 pt down while refreshing, spinner above the large title (7.4). |
| B4 | `SwipeActions.qml` | An open row stays open when the list is scrolled (`sw4.png`: list scrolled 100 pt, Delete/Flag still showing). Tapping elsewhere does not close it; several rows can be open at once. | Close on scroll, tap elsewhere, other swipe (7.2.5). |
| B5 | `SwipeActions.qml` | Full swipe stretches `actions[0]` which is drawn *innermost* (leftmost), while the edge-most button (Flag) stays at the edge (`sw3.png`); the order is the reverse of the reference and the expanding button is not the one at the edge. No haptic when the full-swipe threshold is crossed. | `actions[0]` at the edge, expands over the others at the threshold, light impact (7.2). |
| B6 | `ListSection.qml:107` | Probe: a section created hidden, footer set later, then shown logs `Binding loop detected for property "height"` on the footer `KitText` (QWARN, fails any test). Also reported by Photos and Files. | No loop: height from `text !== ""`, not `visible`. |
| B7 | `SwipeActions.qml:74` | Six apps (contacts, notes, phone, files, messages, browser) report `TypeError: Cannot read property 'height' of null` when a row is destroyed and ship local copies. A minimal probe (remove a model row) did not reproduce it, but the unguarded `parent.height` bindings remain. | Guarded bindings; destruction-safe springs (task K-P0-3). |
| B8 | `SwipeActions.qml` | Action buttons are always drawn under the row: on rounded cards a coloured fringe shows at the corners at rest (reported by Settings, Clock, Phone). | Button layer hidden while closed (7.2.2). |
| B9 | `NavigationStack.pop()` | A second back tap (or `pop()`) while a pop is animating is ignored (`if (_popping) return`): quick double back taps pop one level only. Back swipe is disabled while `_popping`. | Every tap pops one level; swipe can grab an in-flight transition (3.3). |
| B10 | `NavigationStack` back swipe | Plays `KitHaptics.impact(Light)` on commit. | No haptic (10.1). |
| B11 | `GroupedListView.qml` | Section header uses `required property string section`; reused headers show stale letters after a far jump (reported by Contacts, with a local fix). Row `index` passed once at creation goes stale after model changes (Phone). A header search field loses focus to the first delegate on filter (Messages, Notes). | 7.1.5. |
| B12 | `TabBar.qml` | Only draws a bar; every tabbed app hand-rolls the container (Clock keeps four stacks with `visible`, Photos slides the bar with its own spring, Music and Phone copy the whole bar to use custom glyphs). Tapping the current tab does nothing (no pop to root / scroll to top). | `TabView` (6.1), `iconPath` in tab model, reselect (6.5). |

### 12.3 Wrong or outdated versus the newest reference (works, but looks/feels off)

* Bar: a translucent solid `chromeFill` strip with a hairline (the "hard" style) on every page;
  bar buttons are bare tinted text/icons in accent colour. Spec: transparent bar, floating
  surfaces, monochrome glyphs, soft edge effect by default (2.2, 2.3, 4.5).
* Back button shows chevron + previous title; long titles ("Components") crowd the centred inline
  title on narrow pages (`nav-c3.png`: 18 pt gap). Spec: chevron-only circle (3.5), title width
  rule (4.1).
* Inline title fades in over collapse 0.6..1 while the large title fades out (double fade). Spec:
  threshold-triggered time-based show/hide (4.3).
* Whole page including its bar slides on push; bar items do not cross-fade, the back button
  slides in with the page. Spec: shared bar layer (3.1, 3.2).
* Back swipe only from a 22 pt edge strip. Spec: also from the content (3.4).
* Tab bar: full-width opaque strip 49 + 21 pt, grey unselected items, accent selected, outline
  icons, no selection platter, no drag. Spec: floating capsule (6.2, 6.3).
* Rows 44 pt, section headers 13 pt upper case, cards radius 14, separators to the card edge.
  Spec: 52 pt rows, 17 pt sentence-case headers, radius 26, separators inset 16 on the right
  (7.1.1). (This changes every app's look; review screenshots app by app.)
* Search field: 10 pt rounded rectangle, no placement support in Page; apps put it in list
  headers by hand (contacts, notes, messages, files) and re-apply scroll offsets after layout.
  Spec: capsule, `Page.search` with toolbar/stacked/tab placements (9).
* EmptyState title uses label colour 20 pt; spec uses secondary 17 pt DemiBold (8).
* No scroll indicators anywhere. Spec 2.5.
* Flick deceleration is Qt's constant-rate model (2.5).

### 12.4 Missing

Bottom toolbar (`Page.toolbar`), floating surface component, scroll edge effect, `TabView`
container with per-tab stacks, tab bar minimize and accessory, leading swipe actions, section
index (Contacts has a local `Scrubber.qml`), recent searches, back-button history menu, `popTo`,
subtitles, `titleContent`, `titleColor`, scroll-to-top from the status bar, scroll indicators,
pinned plain-list headers, row highlight hand-back on pop, keyboard-aware bottom chrome.

---

## 13. Implementation tasks

Ownership: all Kit work is in `apps/kit/` (Kit owner); gallery demos and screenshots in
`apps/kitgallery/`; app migrations in each app's own directory **after** the Kit task lands.
Shell/core needs are tasks for `shell` / `modules/core` with a core-request note. Sizes: S < half a
day, M 1-2 days, L 3+ days. Each task lists acceptance checks; all tests run with
`scripts/test.sh -L kit` (Kit) or `-L <app>`; screenshots via `apps/tools/app-shot.sh kitgallery`
into `apps/kitgallery/screens/` (add the lines to `make-screens.sh`).

### P0 (broken or core to the feel)

**K-P0-1 Large title scrolls with content, no fading; pull-down follows** (apps/kit, M)
Spec 4.2-4.5. Page: large title y tracks `-s` in both directions, no opacity/scale on scroll up,
scale on pull down; inline title threshold show/hide with hysteresis and spring; top edge effect
scrubbed (soft fallback gradient; hard keeps current strip).
Acceptance:
* `tst_kitnavigation.qml`: replace the half-way opacity assertions: at `s = 22` the `largeTitle`
  opacity is 1 and its y is `44 - 22` (in page coordinates, +-1); at `s = 36` `inlineTitle`
  opacity is 0; at `s = 60` (after 400 ms) it is 1; back to `s = 30` -> 0 again.
* Pull test: `contentY` set to rest - 80: `largeTitle` y is `44 + 80` (+-1) and the text scale > 1.
* Screens: `navigation-collapsing.png` (drag 30 pt, not released), `navigation-pulled.png` (drag
  down 150 pt, not released).
* app-shot expect (give the gallery's Navigation page `objectName: "navigationPage"` and add a
  readonly `inlineTitleShown` property to Page, since several pages contain an `inlineTitle`):
  `[go navigation, {"set":{"objectName":"list","property":"contentY","value":200}}, {"wait":400},
  {"expect":{"objectName":"navigationPage","property":"inlineTitleShown","value":true}}]`.

**K-P0-2 Pull to refresh: trigger during drag, hold, progressive spinner** (apps/kit, M)
Spec 7.4. Rewrite `PullToRefresh` (keep `flickable`, `refreshing`, `refresh()`, `threshold`
property, objectName `pullToRefresh`), add `color`; tick spinner with `progress` reveal; hold via
the flickable's `topMargin` delta animated by a KitSpring; spinner positioned above the large title.
Acceptance:
* Test: drag down slowly 200 pt without releasing -> `refresh` emitted once while
  `flickable.dragging` is still true; `KitHaptics.lastEvent` is the light impact.
* Release -> after 800 ms `page.scrollOffset` is `-60` (+-2) while `refreshing`; set
  `refreshing = false` -> after 800 ms `scrollOffset` is 0.
* Two pulls while refreshing emit only one `refresh`.
* Screens: `lists-refresh-pull.png` (mid pull, before threshold), `lists-refreshing.png`
  (released, holding).

**K-P0-3 SwipeActions: order, full swipe, close rules, fringe, teardown** (apps/kit, M)
Spec 7.2 (trailing only in this task). `actions[0]` at the edge; proportional unfold; threshold
expansion with haptics; destructive slide-off + collapse; list-level coordinator so one row is open
(`SwipeActions` finds its enclosing Flickable and closes on `movementStarted`, on press elsewhere,
on another row's drag); button layer hidden at rest; guard every `parent.*` binding; stop springs
in `Component.onDestruction`.
Acceptance:
* Test: open row A, then drag the list vertically 100 pt -> A `opened` false after 500 ms.
* Test: open A, swipe B -> A closed, B open.
* Test: open A, tap A's content -> closed and the row's `clicked` NOT emitted.
* Test: slow drag to 60% of the row -> `swipeAction_<actions[0].name>` width equals the revealed
  width (+-2) and `KitHaptics.lastEvent` is light impact; release -> `triggered(actions[0].name)`.
* Test: create rows in a `ListView` over a `ListModel`, open one, `model.remove()` it and
  `model.clear()`; no warnings (test fails on any QWARN).
* Test: at rest the action layer `visible` is false.
* Screens: `lists-swipe.png` (open), `lists-fullswipe.png` (drag held past threshold).

**K-P0-4 Interruptible stack: repeated pops, grab in-flight transitions, no haptic** (apps/kit, M)
Spec 3.3, 3.4 (edge part), 10.1. Remove the `_popping` early return; queue/merge pops as
described; allow the edge swipe while `busy`; drop the commit haptic.
Acceptance:
* Test: depth 4, call `pop()` three times within 100 ms -> depth 1 after settle, `currentPage` is
  root, x 0, no warnings.
* Test: during a pop at p ~ 0.5, start an edge drag -> `progress` follows the finger (+-0.05).
* Test: back-swipe commit leaves `KitHaptics.eventCount` unchanged.
* Existing navigation tests stay green.

**K-P0-5 ListSection / GroupedListView correctness** (apps/kit, S)
Spec 7.1.5 and B6, B11. Footer height without `visible`; section header from context property;
bound row index; `currentIndex: -1`, `keyNavigationEnabled: false`.
Acceptance:
* Test (from the probe): hidden section, set footer, show -> no binding-loop warning.
* Test: `GroupedListView` with 26 sections, `positionViewAtIndex(900)`, back to 0 -> every
  visible `sectionHeader` text matches its first row's section.
* Test: remove model row 0 -> the row formerly at index 1 reports `index === 0`.
* Test: header `SearchField` with focus; filter the model by typing 3 characters -> the field keeps
  `activeFocus` and the text is complete.

**K-P0-6 TabView container + TabBar upgrades** (apps/kit, L)
Spec 6.1-6.3, 6.5 (minimize/accessory are P1). Per-tab stacks kept alive, instant switch,
`hidesTabBar` driven by push progress, reselect pop/scroll, `iconPath` and per-tab `tint` in the
model, floating capsule look with platter, drag-to-select.
Acceptance:
* Test: push in tab 0, switch to tab 1 and back -> tab 0 depth still 2, scroll offset kept.
* Test: reselect tab 0 at depth 2 -> depth 1; reselect at depth 1 after scrolling -> `scrollOffset`
  0 after 800 ms.
* Test: drag from tab0 to tab2 across the bar -> two selection haptics, `currentIndex` 2 on release.
* Test: page with `hidesTabBar` pushed -> tab bar y offset equals its full height at p = 1; a
  half back swipe shows it half way.
* Screens: `tabs.png`, `tabs-dark.png`, `tabs-drag.png` (finger held between items).

### P1 (the reference feel)

**K-P1-1 Shared bar layer and floating bar buttons** (apps/kit, L)
Spec 2.2, 3.1, 3.2 (bar parts), 3.5, 4.1. `KitSurface`, grouping rules, chevron-only back button,
cross-fade of bar items with `p`, `subtitle`, `titleContent`, `titleColor`, title width rule.
Keep objectNames `navBar`, `navBack`, `inlineTitle`.
Acceptance: test mid-push (`p` ~ 0.5) both pages' trailing items have opacity ~0 (+-0.1) and at
`p` 0.75 the incoming ones are ~0.5; `navBack` width 44; title with a 40-character string elides
and does not overlap the trailing group (geometry assertion). Screens: `navigation.png`,
`navigation-dark.png`, `navigation-push-mid.png` (tap + 150 ms).

**K-P1-2 Content back swipe** (apps/kit, M)
Spec 3.4 (content part), `KitGesture.claimsHorizontal` attached property, set by SwipeActions,
Slider, Toggle, SegmentedControl, SectionIndex, Sheet. Acceptance: drag from x 200 to 350 on a
plain page pops; the same drag starting on a `SwipeActions` row opens the row and does not pop;
a 45-degree diagonal drag scrolls the list and does not pop; a drag on a `Slider` moves the slider.
Update `test_swipeBackFromMiddleOfScreenDoesNothing` (it asserts the old behaviour).

**K-P1-3 Inset-grouped visual refresh** (apps/kit, M)
Spec 7.1.1-7.1.3: tokens (row 52, compact 44, card radius 26, header style, separator trailing
inset, icon tile 30/14/8, subtitle 15), pressed highlight delay and hand-back on pop.
Acceptance: screens `lists.png`, `lists-dark.png`, `home.png` reviewed; test that a single-row
section's card radius equals half its height; test the highlight of a row that pushed fades with
the back-swipe progress (opacity ~0.5 at p 0.5). Notify app owners (visual change).

**K-P1-4 Bottom toolbar** (apps/kit, M)
Spec 5. `Page.toolbar`, `BarSpacer`, bottom margins, soft bottom edge effect, keyboard ride.
Acceptance: screens `toolbar.png`; test the flickable `bottomMargin` equals `H - toolbarTop + 8`;
test push between a page with a toolbar and one without (toolbar x follows the page).

**K-P1-5 Search placements** (apps/kit, L)
Spec 9.1-9.3: capsule field, `SearchConfig`, toolbar and stacked placements, hide-on-scroll snap,
activation/cancel transitions, suggestions/results components, search empty state.
Acceptance: test stacked: tap field -> `largeTitle` height 0 and `searchCancel` visible after
600 ms; type "ab" -> `textEdited` twice; Cancel -> text empty, title back, scroll position
restored. Test toolbar: with 3 other items the field is a 48 pt circle. app-shot expect on the
gallery: `{"expect":{"objectName":"searchCancel","property":"visible","value":true}}` after a tap.
Screens: `search-stacked.png`, `search-active.png`, `search-toolbar.png`.

**K-P1-6 Section index** (apps/kit, M)
Spec 7.3, promote Contacts' `Scrubber` behaviour. `GroupedListView.sectionIndex`,
`positionViewAtSection()`. Acceptance: test press at the "M" entry -> first visible section is M
(or next existing), one selection haptic; drag over 5 letters -> 5 haptics; screen
`biglist-index.png` (gallery Big list with A..Z).

**K-P1-7 Empty state refresh** (apps/kit, S)
Spec 8: colours/sizes, platter style, `kind` presets, secondary action, fade. Acceptance: test
`kind: "search", query: "xy"` -> `emptyTitle.text` contains `"xy"`; screens `content.png`,
`content-dark.png`.

**K-P1-8 Scroll indicators and touch delay** (apps/kit, M)
Spec 2.5: `KitScrollIndicator` attached to GroupedList/GroupedListView/Page flickables; row
highlight delay. Acceptance: test indicator opacity > 0 while `moving`, 0 one second after; test a
press-and-move of 20 pt on a row shows no highlight and emits no click.

**K-P1-9 Swipe actions: leading side, icons, confirm** (apps/kit, S)
Spec 7.2.1-7.2.4 remaining parts. Acceptance: test drag right opens leading actions; edge strip
(x < 20) drag still pops the page.

**K-P1-10 Gallery coverage** (apps/kitgallery, M)
Add demo pages: Toolbar, Search (both placements), Tab view (with badge, search tab, accessory),
Big list with index, Swipe (leading + trailing, destructive), Empty states; update
`make-screens.sh` with every screen name listed above; tests in `apps/kitgallery/tests/` drive each
page once (tap, drag) and assert state.

**A-P1-1..9 Switch apps from local copies to Kit** (one task per app, S each, after the Kit task
lands): `apps/contacts` (SwipeRow, Scrubber, header search -> stacked search), `apps/notes`
(SwipeRow, search), `apps/phone` (PhoneSwipe, PhoneTabBar -> TabView), `apps/files` (RowSwipe),
`apps/messages` (swipe workaround, stacked search), `apps/browser` (LibrarySwipe), `apps/clock`
(four stacks -> TabView), `apps/photos` (tab slide workaround -> `hidesTabBar`), `apps/music`
(MusicTabBar -> TabView with accessory). Acceptance per app: its tests green, its screenshots
regenerated and reviewed, local copy deleted, its `docs/core-requests/kit-<app>.md` entry marked
done.

### P2 (polish)

**K-P2-1 Exponential scroll deceleration (`KitScroll`)** (apps/kit, L)
Spec 2.5: C++ driver that takes over after `flickStarted` (or a DragHandler-based scroller),
decay 0.998/ms, rubber band and bounce-back spring (0.40, 1.0). Acceptance: C++ unit test of the
decay curve (travel ~ 0.5 s x v within 2%); QML test: a 1000 pt/s flick travels 500 +- 25 pt.

**K-P2-2 Tab bar minimize on scroll + accessory** (apps/kit, M)
Spec 6.4, 6.6. Acceptance: test scroll down 40 pt -> `tabBar.minimized` true; up 20 pt -> false;
screens `tabs-minimized.png`, `tabs-accessory.png`.

**K-P2-3 Back button history menu, `popTo`** (apps/kit, S)
Spec 3.5. Acceptance: long-press `navBack` at depth 4 -> menu with 3 rows, choosing the last ->
depth 1.

**K-P2-4 Recent searches helper and scope bar** (apps/kit, S). Spec 9.1, 9.5.

**K-P2-5 Pinned plain-list headers** (apps/kit, S). Spec 7.1.4 (`ListView.section.labelPositioning:
ViewSection.InlineLabels | ViewSection.CurrentLabelAtStart` plus the hard background).

**K-P2-6 Blur for floating surfaces on GL** (apps/kit, M)
Spec 2.2 with `KitSettings.effects`; `shot` check with `--gl`. Acceptance: screens
`navigation-gl.png`, `tabs-gl.png`; frame time on device logged in the README.

**S-P2-1 Status-bar tap scrolls to top** (shell, S; core-request `docs/core-requests/kit.md`)
The shell status bar forwards a tap to the focused app (e.g. a Wayland/D-Bus "scrollToTop"
event); `AppWindow` exposes `scrollToTopRequested()`; the Kit routes it to the current page.

**S-P2-2 Reduce transparency setting** (modules/core + shell, S; core-request)
New `reduceTransparency` key in `shell.conf`, read by `KitSettings` (Kit side S task after it).

**S-P2-3 Keyboard inset for apps** (shell, M; core-request, already asked by Messages/Notes)
Expose the keyboard height so bottom chrome can ride on it without relying on window shrink.
