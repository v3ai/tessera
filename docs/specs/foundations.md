# Design foundations: clean-room functional spec

Status: spec, ready for implementation. Area owners: `modules/core` (Theme, Motion,
Material, Icon, image provider, LiveSettings) and `apps/kit` (KitTheme, KitSettings,
Kit components). Consumers: every module and app.

This document is written from study of the reference platform's public design
guidance and measured behaviour. It contains no reference prose, artwork, glyph
names or code. Numbers are facts and are reproduced where the sources give them;
numbers the sources do not give are engineering values marked **(est.)**. All sizes
are logical points (pt); on the Fairphone 4 one point is 2.75 physical pixels.

Conventions used below:

- "Light / Dark" = appearance. "IC" = Increase Contrast accessibility setting on.
- RGB triples are 8-bit sRGB; `rgba(r,g,b,a)` uses 8-bit channels and 0..1 alpha.
- Qt weights: Regular = `Font.Normal` (400), Medium = `Font.Medium` (500),
  Semibold = `Font.DemiBold` (600), Bold = `Font.Bold` (700), Heavy = `Font.ExtraBold`
  (800), Black = `Font.Black` (900).
- Token names are given as the QML API (`Theme.x` in the shell, `KitTheme.x` in apps;
  the shared block in KitTheme is kept identical by ctest `kit.token_sync`).

---

## 1. Overview and design intent

The foundations are the shared vocabulary every surface is built from: how big text
is and how it grows, which colour a label or background takes in each appearance and
contrast mode, what translucent materials look like, how corners are shaped and
nested, how far content sits from the screen edges, and what app icons look like.
When these are right, any component built on them "feels" correct before it has
any behaviour; when they are wrong, nothing built on top can be fixed locally.

Intent, in priority order:

1. **Legibility first.** Text never drops below 11 pt, labels meet contrast minimums
   in every appearance, and every visual accessibility setting (larger text, bold
   text, increase contrast, reduce transparency) changes the whole system at once,
   live, in the shell and in every app.
2. **Semantic, not literal.** Code asks for "secondary label" or "grouped background",
   never for a hex value. The token decides per appearance, contrast and elevation.
3. **Hierarchy through type and grouping**, not decoration: weight, size and colour
   carry emphasis; materials separate floating controls from content.
4. **Concentric, continuous geometry.** Corners are continuous-curvature (no visible
   kink where the straight edge meets the arc), and nested shapes share a centre:
   inner radius = outer radius minus the gap.
5. **One rhythm.** A 4 pt grid, 16 pt screen margins on this phone, 44 pt touch targets.

Two material families exist (section 5): **content materials** (frosted blur used for
panels such as Control Center and notification cards) and **Glass**, a lighter
lensing material reserved for floating controls (bars, floating buttons, the dock).
Glass is new to Tessera; the content materials exist and need correcting.

---

## 2. Units, device geometry, safe areas, layout

### 2.1 Units

- 1 pt = `Session.device.scale` physical px (FP4: 2.75). App clients render at
  integer scale 3 and are downscaled (ARCHITECTURE.md); designs are always in points.
- A **hairline** is one physical pixel: `1 / Screen.devicePixelRatio` pt (FP4:
  0.364 pt). Separators and material rims use the hairline, not 0.5 pt (0.5 pt is
  1.375 px on the FP4 and renders blurry). Token: `Theme.hairline` (new; KitTheme has
  a fixed 0.5 today).
- Positions of hairlines and 1-px rims are snapped to the physical pixel grid
  (`Math.round(v * dpr) / dpr`).

### 2.2 Device geometry (FP4 profile)

| Property | Value | Source |
|---|---|---|
| Screen | 393 x 851 pt (1080 x 2340 px) | device profile |
| Display corner radius | 36 pt (est., verify on hardware) | device profile |
| Cutout | waterdrop, x 172, w 49, h 26 pt | device profile |
| Status bar height | 44 pt | device profile |
| Home indicator bar | 134 x 5 pt capsule, bottom edge 8 pt above screen bottom (est.) | spec |
| Home gesture strip | bottom 24 pt | `Theme.edge.bottom` |
| App area | y 44 .. 851, 393 x 807 pt | ARCHITECTURE.md |

### 2.3 Safe areas

A safe area is the part of a surface that no hardware feature or system overlay
covers. Content may extend *under* unsafe regions (backgrounds, scrolling content,
wallpaper) but interactive controls and the resting position of text must not.

| Edge | Shell surfaces and Kit apps (full screen) | Other clients (app area) |
|---|---|---|
| Top | 44 pt (status bar; contains the cutout) | 0 (the window starts below the status bar) |
| Bottom | **34 pt** | **34 pt** |
| Left / right | 0 (portrait) | 0 (portrait) |

- Kit apps (`X-Tessera-App=true`) are edge to edge: configured to the whole screen,
  backgrounds and scrolling content run under the status bar and the home indicator,
  bars keep their items below the top inset. The shell delivers the insets in the
  client's units (points / surfaceScale, rounded up; FP4 `41,0,32,0`):
  `TESSERA_SAFE_AREA="top,right,bottom,left"` at launch, `org.tessera.Shell1.SafeAreaChanged(s)`
  live (session bus, `/org/tessera/Shell1`), `org.tessera.Shell1.SafeArea(s appId) -> s` on
  request. Kit: `KitSettings.safeArea`, the inherited attached `KitSafeArea.{top,right,bottom,left}`
  (an item may override an edge for its subtree; a sheet's card sets `top: 0`),
  `KitTheme.safeTop` / `safeBottom`. Without a shell (desktop runs) top 0, bottom 34.
- Other clients have no safe-area protocol and keep the app area; the shell fills the
  44 pt strip above them with the colour sampled from their top edge.
- The bottom value changes from 21 pt (today) to 34 pt: the home indicator plus its
  breathing room. At 21 pt the last row of a list or the tab bar labels sit visually
  on the indicator. 34 pt = 8 pt below the bar + 5 pt bar + 21 pt above it (est.,
  matches the reference's bottom inset for gesture-navigated phones).
- Landscape (orientation 90/270): left and right safe insets become 44 pt on the
  side of the cutout and 44 pt on the opposite side (symmetrical, est.); top 0 (the
  status bar hides in landscape apps); bottom 21 pt (est.).
- Scrollable content scrolls under the bottom safe area; its *content inset* is the
  safe area so the last item can rest above it.
- When the on-screen keyboard is up, the bottom safe area becomes the keyboard top
  (apps are resized already and Kit apps get a bottom inset of 0; shell surfaces use
  `ShellState.keyboardHeight`).
- Tokens: `Theme.safeArea.{top,bottom,left,right}` (exists; values change),
  `KitTheme.safeBottom` (exists, becomes 34).

### 2.4 Layout margins and readable width

| Token | Value | Use |
|---|---|---|
| `Theme.margin` | 16 pt on screens < 414 pt wide, 20 pt on >= 414 pt (FP4: 16) | leading/trailing edge of text and controls on full-width screens |
| `Theme.insetMargin` (= `KitTheme.insetMargin`) | same as `margin` | side inset of inset-grouped cards |
| `Theme.cellPadding` | 16 pt (FP4) / 20 pt (>= 414) | text inset inside a list row or card |
| `Theme.readableWidth` | 672 pt max text column (est.) | long-form text (notes, browser reader); irrelevant at 393 wide, kept for landscape and tablets |

Rules:

- Text in a full-width row aligns to `margin`; inside an inset card it aligns to
  `insetMargin + cellPadding` (FP4: 32 pt from the screen edge).
- A row's leading icon tile (29 pt) sits at `cellPadding`; the text then starts at
  `cellPadding + 29 + 12` (est.) and the separator starts where the text starts.
- Margins are mirrored in right-to-left layouts (section 11).

### 2.5 Spacing scale

A 4 pt base grid, with 2 pt only for optical fixes. The scale exists and is correct:

| Token | pt | Typical use |
|---|---|---|
| `spacing.xxs` | 2 | optical nudges, badge offset |
| `spacing.xs` | 4 | icon-to-label in a compact pair, label line gap |
| `spacing.s` | 8 | between related controls, glyph padding |
| `spacing.m` | 12 | padding around bezelled controls, gap tile-to-text |
| `spacing.l` | 16 | screen margin, card padding, widget gutter |
| `spacing.xl` | 20 | large-screen margin, folder padding |
| `spacing.xxl` | 24 | padding around bezel-less controls, between groups |
| `spacing.xxxl` | 32 | between major sections, top of home grid |

Vertical rhythm for stacked text: the gap between two text blocks of the same style
is 0 (their leading already includes air); between a title and its body 4-8 pt; between
groups 24-35 pt (est.).

### 2.6 Touch targets and control spacing

| Rule | Value |
|---|---|
| Default touch target | 44 x 44 pt |
| Absolute minimum visible control | 28 x 28 pt (its touch target still grows to 44) |
| Padding around a control with a visible bezel/background | 12 pt (est. from guidance "about 12") |
| Padding around a control without a bezel (glyph-only) | 24 pt around its visible edges |

- Small visual controls (22 pt glyph buttons, 28 pt circles) get an invisible
  `MouseArea`/`TapHandler` margin to reach 44 x 44; the margin may overlap neighbours'
  empty space but never another control's target (closest centre wins).
- At accessibility text sizes (section 3.4) touch targets grow with the text: row
  minimum height = max(44, leading(body) + 22).

### 2.7 Size classes and orientation

Tessera targets one compact phone. Layout code branches on available width, not on
device names: width < 500 pt = compact; >= 500 pt = regular (est.). In landscape the
phone is compact width *and* compact height (height < 500): bars shrink (navigation
bar 32 pt instead of 44, est.; large titles do not show), and the home grid is not
rotated (the shell stays portrait; only apps rotate).

---

## 3. Typography

### 3.1 Typeface

- Text: **Inter** (variable or static, weights 400-900). Display cut: **Inter Display**
  for styles at 20 pt and above when installed (`Theme.displayFontFamily`, exists).
- Monospaced digits: enable Inter's tabular figures (`font.features: {"tnum": 1}`,
  Qt >= 6.6) for clocks, timers, the calculator display, battery percentage and any
  number that changes in place. Token: `Theme.tabularFeatures` (new).
- No other typeface in shell or Kit. Apps showing user documents (notes, browser)
  may use the document's font for content only.
- Avoid weights below Regular in UI; Light/Thin only for the lock-screen clock
  style if it is >= 60 pt (est.).

### 3.2 Text styles at the default size

Eleven styles. Every style has a *regular* weight and an *emphasized* weight (used for
"bold" variants of a style: selected segment, nav bar large title, unread rows).

| Style | Token | Size | Leading | Weight | Emphasized | Tracking (Inter) |
|---|---|---|---|---|---|---|
| Large Title | `largeTitle` | 34 | 41 | Regular | Bold | -0.74 |
| Title 1 | `title1` | 28 | 34 | Regular | Bold | -0.59 |
| Title 2 | `title2` | 22 | 28 | Regular | Bold | -0.40 |
| Title 3 | `title3` | 20 | 25 | Regular | Semibold | -0.33 |
| Headline | `headline` | 17 | 22 | Semibold | Semibold | -0.22 |
| Body | `body` | 17 | 22 | Regular | Semibold | -0.22 |
| Callout | `callout` | 16 | 21 | Regular | Semibold | -0.18 |
| Subheadline | `subheadline` | 15 | 20 | Regular | Semibold | -0.13 |
| Footnote | `footnote` | 13 | 18 | Regular | Semibold | -0.04 |
| Caption 1 | `caption1` | 12 | 16 | Regular | Semibold | +0.01 |
| Caption 2 | `caption2` | 11 | 13 | Regular | Semibold | +0.05 |

Notes:

- The reference's default weight for the title styles is Regular; screen titles use
  the emphasized (Bold) form. Tessera today defines largeTitle/title1/title2 as Bold
  and title3 as Semibold, i.e. it exposes only the emphasized form. Keep these token
  names pointing at the form actually used most (emphasized for largeTitle, title1,
  title2, title3 since every current caller uses them as headings) and add the regular
  forms as `largeTitleRegular` etc. — see API in 3.9. (Decision: avoids touching
  every caller.)
- Headline and Body share size and leading; they differ only in weight.
- Leading is the full line pitch (baseline to baseline) in points.

### 3.3 Tracking for Inter

The reference font's tracking table does not apply to Inter. Tessera uses Inter's own
size-dependent tracking curve:

```
tracking_em(size) = -0.0223 + 0.185 * exp(-0.1745 * size)
letterSpacing_pt  = tracking_em(size) * size
```

| Size | 10 | 11 | 12 | 13 | 15 | 16 | 17 | 20 | 22 | 28 | 34 | 40 | 48 | 60 | 96 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| em x 1000 | +10.0 | +4.8 | +0.5 | -3.2 | -8.8 | -11.0 | -12.8 | -16.7 | -18.3 | -20.9 | -21.8 | -22.1 | -22.3 | -22.3 | -22.3 |
| pt | +0.10 | +0.05 | +0.01 | -0.04 | -0.13 | -0.18 | -0.22 | -0.33 | -0.40 | -0.59 | -0.74 | -0.89 | -1.07 | -1.34 | -2.14 |

- Tracking is computed from the **final** (scaled) size, so it changes with the
  text-size step.
- When the Display cut is used (>= 20 pt and installed), use half the curve's value
  (est.; the Display cut is already tighter). Verify visually against the 34 pt title.
- Uppercase labels (section headers in grouped lists, badges with letters) add
  +0.02 em (est.).
- Today Theme uses positive tracking on titles (+0.2, +0.1) and -0.3 on body: titles
  look loose and body too tight. Replace with the curve.

### 3.4 Text-size steps (system-wide larger text)

Twelve steps: seven standard and five accessibility steps. The default is **Large**.
The table gives size / leading per style. Weights are those of 3.2 at every step.

| Style | xSmall | Small | Medium | **Large** | xLarge | xxLarge | xxxLarge | AX1 | AX2 | AX3 | AX4 | AX5 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Large Title | 31/38 | 32/39 | 33/40 | **34/41** | 36/43 | 38/46 | 40/48 | 44/52 | 48/57 | 52/61 | 56/66 | 60/70 |
| Title 1 | 25/31 | 26/32 | 27/33 | **28/34** | 30/37 | 32/39 | 34/41 | 38/46 | 43/51 | 48/57 | 53/62 | 58/68 |
| Title 2 | 19/24 | 20/25 | 21/26 | **22/28** | 24/30 | 26/32 | 28/34 | 34/41 | 39/47 | 44/52 | 50/59 | 56/66 |
| Title 3 | 17/22 | 18/23 | 19/24 | **20/25** | 22/28 | 24/30 | 26/32 | 31/38 | 37/44 | 43/51 | 49/58 | 55/65 |
| Headline | 14/19 | 15/20 | 16/21 | **17/22** | 19/24 | 21/26 | 23/29 | 28/34 | 33/40 | 40/48 | 47/56 | 53/62 |
| Body | 14/19 | 15/20 | 16/21 | **17/22** | 19/24 | 21/26 | 23/29 | 28/34 | 33/40 | 40/48 | 47/56 | 53/62 |
| Callout | 13/18 | 14/19 | 15/20 | **16/21** | 18/23 | 20/25 | 22/28 | 26/32 | 32/39 | 38/46 | 44/52 | 51/60 |
| Subheadline | 12/16 | 13/18 | 14/19 | **15/20** | 17/22 | 19/24 | 21/28 | 25/31 | 30/37 | 36/43 | 42/50 | 49/58 |
| Footnote | 12/16 | 12/16 | 12/16 | **13/18** | 15/20 | 17/22 | 19/24 | 23/29 | 27/33 | 33/40 | 38/46 | 44/52 |
| Caption 1 | 11/13 | 11/13 | 11/13 | **12/16** | 14/19 | 16/21 | 18/23 | 22/28 | 26/32 | 32/39 | 37/44 | 43/51 |
| Caption 2 | 11/13 | 11/13 | 11/13 | **11/13** | 13/18 | 15/20 | 17/22 | 20/25 | 24/30 | 29/35 | 34/41 | 40/48 |

Key properties the implementation must preserve (these are why a single multiplier is
wrong):

- **Non-uniform growth.** Small styles grow faster than large ones (Caption 2 goes
  11 -> 40, x3.6; Large Title 34 -> 60, x1.8). Hierarchy compresses at big sizes.
- **Floor of 11 pt.** No style is ever below 11 pt; Footnote and the captions stop
  shrinking below Large.
- **Accessibility steps** (AX1-AX5) are only offered when the "Larger accessibility
  sizes" switch is on (section 9).
- The table is the source of truth; do not interpolate. Implement it as a 12 x 11
  lookup in `LiveSettings` (core) and `KitSettings` (kit) or in the QML token files.

**Settings key.** `display.textSize` becomes 0..11 (0 = xSmall, 3 = Large default,
6 = xxxLarge, 7..11 = AX1..AX5). Existing files with 0..6 keep their meaning. The
`accessibility.largerText` bool (exists) becomes "allow 7..11"; turning it off clamps
a stored 7..11 to 6.

**Scaling non-text metrics.** Things that sit next to text grow with it: interface
icons, row heights, avatar sizes in lists, badge height. Use the ratio
`scaleFor(style) = size(style, step) / size(style, Large)`; e.g. a 22 pt glyph next to
Body at AX3 becomes 22 * 40/17 = 51.8 pt. Token: `Theme.scaled(value, style)` (new,
default style "body").

**Exemptions and caps.** Some text does not follow the setting; it is chrome whose
size is fixed by layout. These use fixed fonts (`Theme.fixed.*`) or a capped scale:

| Text | Behaviour |
|---|---|
| Status bar clock and labels | fixed |
| Home Screen icon labels, dock, App Library labels | fixed |
| Lock-screen clock and date | fixed |
| On-screen keyboard keys | fixed |
| Tab bar item labels (10 pt Medium) | fixed; at AX1+ a long press shows the enlarged-item viewer (3.8) |
| Navigation bar inline title and bar buttons | capped at xxxLarge (est.) |
| Segmented control labels, toolbar text buttons | capped at xxxLarge (est.) |
| Control Center tile labels, banners, notification cards | follow up to xxxLarge (est.), capped there |
| Alerts, action sheets, menus, list rows, all app content | follow fully, including AX steps |

### 3.5 Leading and line layout

- Every text style applies its leading as a fixed line pitch: Qt
  `lineHeightMode: Text.FixedHeight; lineHeight: leading`. Inter's natural pitch is
  1.21 em (17 pt -> 20.6 pt), shorter than the spec's 22 pt; without this, paragraphs
  look cramped and single-line rows lose 1-2 pt of air.
- Two variants per style (symbolic traits): **tight** = leading - 2 pt, **loose** =
  leading + 2 pt (est.). Tight for dense multi-line labels in widgets and compact
  cards; loose for long-form reading (notes body, browser reader).
- Single-line labels: implicit height = leading. Vertical centring in a control uses
  the line box, then is nudged so the cap height is optically centred (Inter cap height
  0.727 em; at 17 pt the optical correction is about +0.5 pt downwards, est.).
- Paragraph spacing (between paragraphs of long text): 0.5 x leading (est.).
- Truncation: single-line labels elide at the end (`ElideRight`); in scrolling content
  at accessibility steps, labels wrap instead (`wrapMode: Text.Wrap`, unlimited lines)
  unless the row explicitly opts into a line limit.

### 3.6 Shell-specific and fixed styles

These are fixed (do not follow text size) unless stated:

| Token | Size / leading | Weight | Tracking | Use |
|---|---|---|---|---|
| `fixed.statusBar` | 16 / 21 | Semibold | -0.18 | status bar clock, carrier |
| `fixed.statusBarSmall` | 12 / 16 | Semibold | +0.01 | battery percentage inside glyph (est.) |
| `fixed.iconLabel` | 12 / 14 | Regular (est.; today Medium) | +0.01 | Home Screen/dock icon labels |
| `fixed.badge` | 13 / 16 (est.) | Regular | tabular | unread count bubble (today `badge.fontSize` 13) |
| `fixed.tabBarLabel` | 10 / 12 | Medium | +0.10 | tab bar item labels |
| `fixed.lockClock` | 96 (est.) | Semibold (est.) | curve, Display cut | lock-screen clock, tabular digits |
| `fixed.lockDate` | 20 / 25 | Semibold | -0.33 | lock-screen date |
| `fixed.keyboardKey` | 22 / 28 (letters, est.), 16 (function keys, est.) | Regular | 0 | keyboard (module may keep its own) |

### 3.7 Bold Text

Bold Text raises every weight by one step; it never only clamps up to Semibold:

| Regular weight | With Bold Text |
|---|---|
| Light (300) | Regular (400) (est.) |
| Regular (400) | Semibold (600) |
| Medium (500) | Bold (700) (est.) |
| Semibold (600) | Bold (700) |
| Bold (700) | Heavy (800) |
| Heavy (800) | Black (900) |

- Applies to all styles including fixed shell styles (status bar, icon labels, tab bar),
  to text set with an explicit `font.weight` in components (they must go through
  `Theme.weight(w)` / `KitTheme.weight(w)`), and to interface icons: stroke width of
  Tessera's own line icons grows from 2.0 to 2.5 on the 24-unit grid (est.), and
  freedesktop symbolic icons are drawn with a 0.5 px outline in the glyph colour (est.)
  when no bold variant exists.
- Today: `boldText && weight < DemiBold ? DemiBold : weight` — Headline and titles do
  not change, and every component that sets `font.weight` itself ignores the setting.

### 3.8 Large text behaviour

- **Layout switch.** At AX1 and above, horizontal pairs that would truncate
  (title + value in a row, icon + label tiles, two buttons side by side) stack
  vertically: value below title, buttons stacked, trailing accessories move below.
  Components expose `stacked: Theme.isAccessibilitySize` (new token, true at
  steps >= 7).
- **Truncation budget.** At the largest steps show as much text as at xxxLarge: no
  new truncation in scrolling content; in fixed bars, use the enlarged-item viewer.
- **Enlarged-item viewer** (for fixed-size bar items at AX1+): long-press a tab bar
  item or a bar glyph button shows a centred rounded panel (160 x 160 pt est., radius
  24, thick material) containing the item's glyph at 64 pt (est.) and its label in
  Title 3; sliding the finger moves the selection between items; lifting activates the
  item under the finger. Appear: fade + scale 0.9 -> 1 with `Motion.snappy`;
  `Haptics.selection()` when the item under the finger changes.
- **Hierarchy stays stable**: primary content remains top/leading at every size.

### 3.9 API (core and Kit)

Keep existing `font` tokens working, add text-style objects:

```
Theme.body               // font, as today, now from the step table, with tracking
Theme.leading.body       // real, line pitch in pt for the current step
Theme.textStyle("body", { emphasized: false, tight: false, loose: false, scaled: true })
                         // -> { font, leading }
Theme.weight(Font.Normal)   // applies Bold Text
Theme.textStep           // int 0..11; Theme.isAccessibilitySize = textStep >= 7
Theme.scaled(22, "body") // metric scaling (3.4)
```

`ShellText` / `KitText` gain `property string textStyle: "body"` and
`property bool emphasized: false`; they set `font`, `lineHeight`,
`lineHeightMode: Text.FixedHeight` from it. Setting `font` explicitly still works for
legacy callers. Components must not set `font.pixelSize` / `font.weight` literals
(today 49 occurrences across Kit and apps, section 13).

---

## 4. Colour

### 4.1 The colour environment

A resolved colour depends on three inputs:

| Input | Values | Source |
|---|---|---|
| Appearance | light, dark | `ShellState.darkMode` (shell), `KitSettings.dark` (apps) |
| Contrast | normal, increased | `accessibility.increaseContrast` (new key) |
| Level | base, elevated | the surface: base for full-screen content, elevated for sheets, popovers, alerts, menus and app cards in the switcher |

Every semantic token defines its value for (appearance x contrast); background tokens
also define elevated values (only dark differs). Elevation is a property of the
surface subtree (section 4.6).

### 4.2 Labels

| Token | Light | Dark | IC light | IC dark | Use |
|---|---|---|---|---|---|
| `label` | rgb(0,0,0) | rgb(255,255,255) | same | same | primary text |
| `secondaryLabel` | rgba(60,60,67,0.60) | rgba(235,235,245,0.60) | rgba(60,60,67,0.76) (est.) | rgba(235,235,245,0.76) (est.) | subtitles, values, section headers |
| `tertiaryLabel` | rgba(60,60,67,0.30) | rgba(235,235,245,0.30) | rgba(60,60,67,0.50) (est.) | rgba(235,235,245,0.50) (est.) | disabled text, timestamps of low importance |
| `quaternaryLabel` | rgba(60,60,67,0.18) | rgba(235,235,245,0.16) | rgba(60,60,67,0.30) (est.) | rgba(235,235,245,0.28) (est.) | watermarks, largest-step placeholders |
| `placeholderText` | = tertiaryLabel | = tertiaryLabel | = IC tertiary | = IC tertiary | text-field placeholder |
| `link` | = accent | = accent | = IC accent | = IC accent | inline links |

Today's label values match within rounding; IC and `placeholderText`, `link` are missing.

### 4.3 Fills (for thin shapes on content: track of a slider, toggle off-state, search field, text-field background, chip)

| Token | Light | Dark | IC (both) | Use |
|---|---|---|---|---|
| `fill` | rgba(120,120,128,0.20) | rgba(120,120,128,0.36) | alpha x1.5 (est.) | slider track, toggle off |
| `secondaryFill` | rgba(120,120,128,0.16) | rgba(120,120,128,0.32) | alpha x1.5 (est.) | medium shapes, segmented control track |
| `tertiaryFill` | rgba(118,118,128,0.12) | rgba(118,118,128,0.24) | alpha x1.5 (est.) | search field, input background |
| `quaternaryFill` | rgba(116,116,128,0.08) | rgba(118,118,128,0.18) | alpha x1.5 (est.) | large areas, table-row pressed (est.) |

Today: `quaternaryFill` missing.

### 4.4 Backgrounds

Two stacks, each with three levels. Use **system** for plain lists and content
screens, **grouped** for inset-grouped settings-style screens. Primary = the screen,
secondary = a group within it, tertiary = a group within a secondary group.

| Token | Light | Dark base | Dark elevated | IC light | IC dark base | IC dark elevated |
|---|---|---|---|---|---|---|
| `background` | rgb(255,255,255) | rgb(0,0,0) | rgb(28,28,30) | rgb(255,255,255) | rgb(0,0,0) | rgb(36,36,38) |
| `secondaryBackground` | rgb(242,242,247) | rgb(28,28,30) | rgb(44,44,46) | rgb(235,235,240) | rgb(36,36,38) | rgb(54,54,56) |
| `tertiaryBackground` | rgb(255,255,255) | rgb(44,44,46) | rgb(58,58,60) | rgb(255,255,255) | rgb(54,54,56) | rgb(68,68,70) |
| `groupedBackground` | rgb(242,242,247) | rgb(0,0,0) | rgb(28,28,30) | rgb(235,235,240) | rgb(0,0,0) | rgb(36,36,38) |
| `secondaryGroupedBackground` | rgb(255,255,255) | rgb(28,28,30) | rgb(44,44,46) | rgb(255,255,255) | rgb(36,36,38) | rgb(54,54,56) |
| `tertiaryGroupedBackground` | rgb(242,242,247) | rgb(44,44,46) | rgb(58,58,60) | rgb(235,235,240) | rgb(54,54,56) | rgb(68,68,70) |

The IC columns follow the reference's increased-contrast gray ramp (gray 6 light IC
235,235,240; dark IC grays 36/54/68). Today only `background`,
`secondaryBackground`, `tertiaryBackground`, `groupedBackground` exist in Theme;
Kit adds `groupedRowBackground` (= secondaryGroupedBackground base). Elevated and IC
variants are missing.

### 4.5 Separators

| Token | Light | Dark | IC light | IC dark | Use |
|---|---|---|---|---|---|
| `separator` | rgba(60,60,67,0.29) | rgba(84,84,88,0.60) | rgba(60,60,67,0.55) (est.) | rgba(84,84,88,0.90) (est.) | translucent hairline between rows |
| `opaqueSeparator` | rgb(198,198,200) | rgb(56,56,58) | rgb(160,160,164) (est.) | rgb(84,84,88) (est.) | separators over moving content where translucency would show through |

Separators are always one hairline (2.1) thick. Today dark separator alpha is 0.65
(close); `opaqueSeparator` missing.

### 4.6 Elevation in practice

- Elevated backgrounds are used by: Kit `Sheet`, `Alert`, `ActionSheet`,
  `ContextMenu`, popovers; shell power sheet; app cards in the switcher (a
  full-black app looks like a hole otherwise).
- Implementation: a C++ attached, inherited property `Elevation.elevated` (Qt's
  `QQuickAttachedPropertyPropagator` from QtQuickControls2, public since Qt 6.5) in core and kit; colour
  helpers take it: `KitTheme.bg("secondaryGrouped", Elevation.elevated)`. Overlays
  set `Elevation.elevated: true` on their root. Rows (`ListRow`, `ListSection`) read
  it so a list inside a sheet draws elevated cards without callers doing anything.
- Light appearance: elevated = base.

### 4.7 Accent and system palette

Twelve hues, each with four variants. Adopt these values (Tessera's current hues are
close but not equal; aligning them makes screenshots match the reference feel).

| Token | Light | Dark | IC light | IC dark |
|---|---|---|---|---|
| `red` | 255,56,60 | 255,66,69 | 233,21,45 | 255,97,101 |
| `orange` | 255,141,40 | 255,146,48 | 197,83,0 | 255,160,86 |
| `yellow` | 255,204,0 | 255,214,0 | 161,106,0 | 254,223,67 |
| `green` | 52,199,89 | 48,209,88 | 0,137,50 | 74,217,104 |
| `mint` | 0,200,179 | 0,218,195 | 0,133,117 | 84,223,203 |
| `teal` | 0,195,208 | 0,210,224 | 0,129,152 | 59,221,236 |
| `cyan` | 0,192,232 | 60,211,254 | 0,126,174 | 109,217,255 |
| `blue` | 0,136,255 | 0,145,255 | 30,110,244 | 92,184,255 |
| `indigo` | 97,85,245 | 109,124,255 | 86,74,222 | 167,170,255 |
| `purple` | 203,48,224 | 219,52,242 | 176,47,194 | 234,141,255 |
| `pink` | 255,45,85 | 255,55,95 | 231,18,77 | 255,138,196 |
| `brown` | 172,127,94 | 183,138,102 | 149,109,81 | 219,166,121 |

Grays (neutral ramp; `gray` is the mid gray used for glyphs and inactive tints):

| Token | Light | Dark | IC light | IC dark |
|---|---|---|---|---|
| `gray` | 142,142,147 | 142,142,147 | 108,108,112 | 174,174,178 |
| `gray2` | 174,174,178 | 99,99,102 | 142,142,147 | 124,124,128 |
| `gray3` | 199,199,204 | 72,72,74 | 174,174,178 | 84,84,86 |
| `gray4` | 209,209,214 | 58,58,60 | 188,188,192 | 68,68,70 |
| `gray5` | 229,229,234 | 44,44,46 | 216,216,220 | 54,54,56 |
| `gray6` | 242,242,247 | 28,28,30 | 235,235,240 | 36,36,38 |

Semantic roles built on the palette:

| Token | Value | Use |
|---|---|---|
| `accent` (tint) | `blue` by default; user-selectable (P2) from blue, purple, pink, red, orange, yellow, green, gray | interactive text, selected states, links, default filled buttons |
| `destructive` | `red` | destructive buttons and swipe actions |
| `success` | `green` | toggle on, success states |
| `warning` | `orange` | |
| `onAccent` | white; black on `yellow`, `mint`, `cyan` and `teal` light fills (est., contrast) | glyph/text on a filled accent shape |
| `switchOn` | `green` | toggle on track |

Usage rules:

- Never use the same hue for "interactive" and "decoration" on one screen. Accent-coloured
  text means tappable.
- Colour alone never carries meaning (section 9: Differentiate without colour).
- Prefer colour on bold text and large areas; thin accent-coloured strokes on content
  need the IC variant to stay legible.

### 4.8 Fixed (non-adaptive) colours

Some surfaces sit on the wallpaper or on the dark overlay veil regardless of
appearance; they use fixed tokens (exist): `onWallpaper` (white),
`onWallpaperSecondary` (white 0.72), `veil.*`, `tileOn/tileOff`, `dimmer`. Content on
the wallpaper also gets a legibility shadow: black 0.25-0.35, blur 6-12 pt, no offset
(est.) — the lock-screen clock and icon labels on bright wallpapers need it.

### 4.9 Contrast requirements

| Text | Minimum contrast (normal) | Target with IC |
|---|---|---|
| <= 17 pt, any weight | 4.5 : 1 | 7 : 1 |
| >= 18 pt, or bold at any size | 3 : 1 | 4.5 : 1 |

- Checked against the background it actually sits on, in light and dark, base and
  elevated, normal and IC. A ctest (`core.contrast`) computes WCAG contrast for each
  label token on each background token and fails below the minimum, ignoring tokens
  documented as decorative (`quaternaryLabel`, `tertiaryLabel`, which are exempt as
  in the reference: they are for de-emphasised or disabled content).
- Accent-coloured text on `background`: blue light 0,136,255 on white is 3.5:1, which
  passes only for >= 18 pt or Semibold; body-size accent buttons therefore use
  Semibold or the IC variant when IC is on (est. rule).

### 4.10 Switching appearance

- Changing light/dark (Control Center tile, Settings, schedule) cross-fades the whole
  screen: snapshot the old frame, switch tokens, fade the snapshot out over 300 ms
  ease-out (est.). Reduce Motion keeps the fade (fades are allowed) but shortens it to
  150 ms.
- Apps receive the change through `KitSettings` within 100 ms and need no fade of
  their own (the shell fade covers them because client buffers arrive within the
  fade; if a client is slower, its old frame stays under the snapshot).
- Automatic appearance (`appearanceMode` = auto, exists) switches at sunset/sunrise
  or the custom schedule; never while the screen is on and the user is touching it:
  defer to the next screen-off or 10 s of no touches (est.).
- Images and media do not change with appearance; white-background content images in
  dark mode get a 6% black overlay (est.) so they do not glow.

---

## 5. Materials

### 5.1 Two families

| Family | Where | Look |
|---|---|---|
| **Content materials** (`Material { kind }`) | panels and cards in the content layer: Control Center modules, notification cards and banners, widgets, folders, App Library groups, context-menu backdrops, power sheet | heavy blur, saturation boost, luminance tint; legible over anything |
| **Glass** (`Glass { variant }`, new) | floating controls above content: tab bars, floating nav buttons, the dock, the lock-screen bottom buttons, the search pill on the Home Screen, slider/toggle thumbs while dragged | light blur, lensing edge, specular rim, adaptive shadow and light/dark flip; content stays visible through it |

Rules:

- Never stack Glass on Glass. Elements on top of Glass use fills, vibrancy and labels,
  not another Glass.
- Never put Glass in scrolling content (a list row is never Glass).
- One `Material` or `Glass` per panel; children draw with fills.

### 5.2 Content materials

Pipeline per frame: sample the backdrop behind the shape -> Gaussian blur ->
saturation boost -> luminance tint layer -> optional IC border -> content (with
vibrancy, 5.3).

| Kind | Blur radius (pt) | Saturation (MultiEffect units) | Tint light | Tint dark | Use |
|---|---|---|---|---|---|
| `ultraThin` | 42 | +0.25 | rgba(255,255,255,0.30) | rgba(20,20,23,0.30) | full-screen overlays that must keep context (search veil) |
| `thin` | 51 | +0.30 | rgba(255,255,255,0.45) | rgba(26,26,28,0.45) | banners over apps, App Library groups |
| `regular` | 64 | +0.35 | rgba(250,250,252,0.62) | rgba(28,28,31,0.62) | default: notification cards, folders, menus |
| `thick` | 64 | +0.35 | rgba(250,250,252,0.80) | rgba(28,28,31,0.80) | text-heavy panels: power sheet, context menu list |
| `chrome` | 64 | +0.40 | rgba(245,245,247,0.70) | rgba(36,36,38,0.70) | bar backgrounds where Glass is too light (keyboard) |
| `overlay` (fixed dark) | 64 | +0.40 | rgba(10,10,15,0.38) | same | Control Center / switcher veil |

These are the current Theme values, kept (they read correctly in the GL screenshot
of Control Center). Changes:

1. **Reduce Transparency** must produce an **opaque** solid (today the fallback has
   alpha 0.60-0.93 and unblurred content shows through, which is worse than either
   mode). Solid colours (est.):

   | Kind | Light solid | Dark solid |
   |---|---|---|
   | ultraThin, thin | rgb(242,242,247) | rgb(28,28,30) |
   | regular, thick | rgb(248,248,250) | rgb(36,36,38) |
   | chrome | rgb(247,247,247) | rgb(30,30,32) |
   | overlay | rgb(16,16,20) | same |

2. **Software renderer** (tests): keep a separate `fallback` (today's values) so
   test screenshots still hint at translucency; only `LiveSettings.reduceTransparency`
   uses the opaque solids.
3. **Increase Contrast**: tint alpha +0.15 (capped at 0.95) and a one-hairline inner
   border, black 0.20 in light / white 0.25 in dark (est.).
4. **Elevated** materials in dark (menus over a sheet): use the `thick` tint lifted
   by 8/255 (est.).

### 5.3 Vibrancy (content on materials)

Labels, fills and separators drawn on a material use vibrant variants so they keep
contrast whatever the backdrop colour. Tessera approximates the reference's
blend-mode vibrancy with alpha-blended colours plus, on the GL path, an optional
"plus-lighter" (dark materials) / "plus-darker" (light materials) blend (est.).

| Token | On dark materials | On light materials | Allowed on ultraThin/thin |
|---|---|---|---|
| `vibrant.label` | white 0.96 | black 0.85 | yes |
| `vibrant.secondaryLabel` | white 0.60 | black 0.50 | yes |
| `vibrant.tertiaryLabel` | white 0.36 | black 0.30 | yes |
| `vibrant.quaternaryLabel` | white 0.22 | black 0.18 | **no** (too little contrast) |
| `vibrant.fill` | white 0.20 | black 0.12 | yes |
| `vibrant.secondaryFill` | white 0.14 | black 0.08 | yes |
| `vibrant.tertiaryFill` | white 0.10 | black 0.05 | yes |
| `vibrant.separator` | white 0.18 | black 0.12 | yes |

(All est.) With IC: labels become fully opaque white/black except secondary (0.80)
and tertiary (0.60). Token object: `Theme.vibrant` resolved by the material's
appearance; `Material` exposes `readonly property bool darkStyle` so children pick the
right set. Existing `veil.*` tokens map onto the dark set.

### 5.4 Glass

Glass is the material for the floating control layer. Two variants:

- **regular** (default): adaptive; works over anything; most controls.
- **clear**: permanently more transparent, no adaptive behaviour; only over media
  (photos, video, camera viewfinder) and only when a dimming layer is acceptable
  under it and the content on it is bold and bright. Adds a black dim of **35%**
  behind the glass footprint when the content beneath is bright (mean luminance
  > 0.5, est.); none when the content is dark.

Never mix the variants on one screen.

**Layers (bottom to top):**

| Layer | Regular | Clear |
|---|---|---|
| Shadow | offset y 2 pt, radius 12 pt; opacity adapts: 0.08 over flat light colour, up to 0.22 over text or detailed content (est.) | 0.12 fixed (est.) |
| Backdrop sample | blur radius 6 pt (est.), saturation +0.2 | blur 2 pt (est.) |
| Lens edge | in a rim band of min(10 pt, 0.25 x shorter side) (est.), the backdrop is displaced towards the shape's centre by up to 6 pt with a smooth falloff, giving a refracted, thick-glass edge | same, weaker (3 pt) |
| Tint | light style: white 0.40 -> 0.62 as backdrop detail increases; dark style: rgb(30,30,32) 0.45 -> 0.66 (est.) | white 0.08 (est.) |
| Specular rim | one-hairline inner stroke; gradient from white 0.55 at the top-left to white 0.10 at the bottom, rotated with the "light direction" (fixed 135 deg; P2: follows tilt) (est.) | same, 0.35 max |
| Content | monochrome labels/glyphs: black 0.85 on light style, white 0.96 on dark style; tinted items use the tint (below) | white with legibility shadow |

**Adaptive light/dark (regular, small elements only).** Elements up to 120 pt tall
(bars, buttons, pills) sample the mean luminance of their backdrop every frame at low
resolution (8 x 8, est.). They switch to the dark style when luminance < 0.40 for
120 ms and back to light when > 0.55 for 120 ms (hysteresis, est.); the switch
cross-fades tint and content colour over 200 ms. Larger elements (menus, sheets,
sidebars) do not flip; they follow the appearance.

**Tinted Glass.** Primary actions (Done, the main call-to-action) tint the glass
itself, not the label: the tint colour is applied as the glass tint at 0.85 alpha
with the backdrop's luminance modulating it by +-10% lightness (est.), label white.
Only one tinted Glass control per screen region.

**Interaction.**

| Phase | Response |
|---|---|
| Touch down | scale up to 1.06 for elements <= 60 pt, 1.02 for bars (est.); an interior glow (radial white 0.20, radius 1.5 x finger size 44 pt) starts at the touch point and spreads over 150 ms; neighbouring Glass within 8 pt gets 30% of the glow (est.) |
| Drag on a control (slider thumb, toggle knob) | the thumb lifts into Glass (becomes a lens over the track, showing the value beneath, magnified 1.15x, est.) while held; returns to solid on release |
| Release | spring back to 1.0 with `Motion.bouncy` (response 0.5, damping 0.7); glow fades 250 ms |
| Morph (button -> menu, bar -> expanded) | bounds and corner radius animate as one shape with a spring of response 0.42, damping 0.82 (est.); as the shape grows past 120 pt it thickens: blur 6 -> 20 pt, tint alpha +0.2, shadow radius 12 -> 30 pt |
| Appear / disappear | never fade the whole element; ramp the lens strength and tint 0 -> 1 over 250 ms with a slight scale 0.92 -> 1 (`Motion.snappy`) |

**Accessibility.**

| Setting | Glass becomes |
|---|---|
| Reduce Transparency | frosted: blur 20 pt, tint alpha 0.85, no lensing; Clear behaves like Regular |
| Increase Contrast | solid black (dark style) or white (light style) at 0.95 with a 1 pt contrasting border (white 0.5 / black 0.4) |
| Reduce Motion | no scale-up, no elastic morph overshoot (damping 1.0), lens and glow still present but static |

**Performance (FP4, Adreno 619).** Glass needs one backdrop capture per element. The
implementation shares one downscaled (1/2 resolution) capture per frame for all Glass
items in a slot, renders lens + tint + rim in a single fragment shader, and pauses
sampling for elements whose backdrop has not changed (static wallpaper behind the
dock). Software renderer: the regular content-material fallback plus the rim.

### 5.5 Scroll edge effect

Where floating bars or Glass controls overlap scrolling content, the content does not
meet them at a hard line:

- **Soft** (default on the phone): over a band = bar height + 16 pt (est.) at the
  top (or bottom) edge, content progressively blurs (0 -> 8 pt) and fades toward the
  background colour (opacity of the background overlay 0 -> 0.85). When the content
  under the band is dark and the bar has flipped to its dark style, the band dims
  (black 0 -> 0.25) instead of whitening.
- **Hard**: a uniform band of `background` at 0.94 opacity plus a hairline `separator`
  at its bottom; used when a pinned accessory sits under the bar (column headers,
  a segmented control under the title). Today's Kit navigation bar is effectively
  "hard" (`chromeFill` 0.94); it becomes soft unless an accessory is pinned.
- The effect only appears once content has scrolled under the bar (scroll offset > 0);
  at rest at the top there is no band. It fades in over the first 8 pt of scroll (est.).
- One edge effect per scroll view edge; never stack soft and hard.

### 5.6 Dimming layers

| Token | Light | Dark | Use |
|---|---|---|---|
| `dim.modal` | black 0.20 | black 0.48 (est.) | behind sheets at large detent, alerts, action sheets |
| `dim.menu` | black 0.10 (est.) | black 0.30 (est.) | behind context menus (on top of the blurred backdrop) |
| `dim.clearGlass` | black 0.35 | black 0.35 | under clear Glass over bright media |
| `dimmer` (exists) | black 0.35 | black 0.35 | shell: dialogs over apps |

A sheet at its medium detent does not dim the content above it (parallel task); at the
large detent it dims (interruption). Dim alpha follows the detent progress linearly.

---

## 6. Shape

### 6.1 Continuous corners

A continuous corner is a rounded corner whose curvature ramps up smoothly from the
straight edge instead of jumping from 0 to 1/r at the tangent point. Visually it
looks softer and larger than a circular arc of the same nominal radius.

Definition used by Tessera (est., a common construction): each corner of nominal
radius `r` starts its curve at distance `1.528 r` from the corner along each edge and
is built from a cubic Bezier, a circular arc covering the middle 20% of the turn, and
a mirrored cubic Bezier. When the shape is too small for `1.528 r` on an edge
(e.g. capsules), the smoothing reduces proportionally until the corner is a plain
semicircle; capsules are always plain semicircular ends.

- App-icon tiles keep the existing superellipse (|x|^5 + |y|^5 = 1), which is a good
  match at icon sizes.
- New core item **`ContinuousRect`** (QML, `Shape` with a generated path or a single
  SDF fragment shader; the shader version is preferred for performance and
  anti-aliasing): `radius`, `color`, `border.width/color`, `smoothing` (0..1, default
  0.6), per-corner radii. `Material` and `Glass` use the same SDF for their mask.
- Rule: any container with radius >= 12 pt uses `ContinuousRect` (or a Material
  with it); controls with radius < 12 pt and capsules may keep `Rectangle`.

### 6.2 Shape types

Three ways to choose a radius:

1. **Fixed**: a constant radius (cards, tiles).
2. **Capsule**: radius = height / 2 (buttons, toggles, sliders, search fields,
   segmented controls, pills, the home indicator).
3. **Concentric**: radius = parent radius - inset, clamped to a minimum fallback.
   Use for anything nested in a rounded container or placed near a rounded display
   corner.

API: `Theme.radius.concentric(outerRadius, inset, fallback)` =
`Math.max(fallback, outerRadius - inset)`.

Examples on the FP4 (display radius 36):

| Element | Inset from outer | Radius |
|---|---|---|
| App window card in switcher | 0 | 36 (= display) |
| Dock | 8 pt from screen edge (est.) | 28 |
| Floating sheet at medium detent | 8 pt (est.) | 28 |
| Card inside a 28 pt sheet with 16 pt padding | 16 | 12 |
| Artwork inside a 20 pt widget with 12 pt padding | 12 | 8 |
| Bottom-floating button near the screen edge | 16 pt | capsule (phone rule: capsule plus extra margin near the display edge) |

Corners that look pinched (inner radius larger than outer - inset) or flared (inner
much smaller) are defects; reviewers check nested shapes against the formula.

### 6.3 Radius tokens

| Token | Value | Shape | Notes |
|---|---|---|---|
| `radius.small` | 8 | fixed | thumbnails, small chips |
| `radius.medium` | 12 | fixed | cards inside sheets, stepper, row icon tile 29 pt uses 7 (est., 0.225 x 29 + continuous) |
| `radius.large` | 20 | fixed | CC modules, tiles |
| `radius.xlarge` | 28 | fixed | |
| `radius.groupedCard` (new) | 26 (est.) | fixed, continuous | inset-grouped list sections (newer, rounder style; today ~12) |
| `radius.widget` | 22 | fixed, continuous | Home Screen widgets |
| `radius.banner` | 24 (est.; today 22) | fixed, continuous | notification banners and cards |
| `radius.alert` (new) | 30 (est.; Kit today 14) | fixed, continuous | alerts |
| `radius.menu` (new) | 22 (est.; Kit today 14) | fixed, continuous | context menus, action sheet groups |
| `radius.sheet` | 28 floating / 36 large detent top corners (concentric with display; today 12) | concentric | sheets |
| `radius.dock` | 28 (concentric; today 30) | concentric | |
| `radius.folder` | 32 | fixed, continuous | open folder |
| `radius.card` | display radius | concentric | switcher cards |
| `radius.icon(size)` | 0.225 x size (superellipse) | icon | see 7.1 |
| `radius.capsule(h)` (new) | h / 2 | capsule | |

(The newer reference style moved many controls to capsules and enlarged container
radii. The est. values above are measured from public screenshots, rounded to the
4-pt grid where possible.)

### 6.4 Borders, hairlines, shadows

- Borders and separators: one hairline (2.1). Avatars and icons on same-coloured
  backgrounds get a hairline border of black 0.08 / white 0.12 (est.).
- Elevation shadows (light appearance; in dark, shadows are mostly invisible, so dark
  uses an IC-style hairline instead):

  | Token | Offset y | Blur radius | Colour | Use |
  |---|---|---|---|---|
  | `shadow.card` | 1 | 4 | black 0.06 | cards on grouped background (optional) |
  | `shadow.raised` | 4 | 16 | black 0.12 | floating buttons, dragged icons |
  | `shadow.menu` | 8 | 32 | black 0.18 | menus, popovers, alerts |
  | `shadow.lifted` | 16 | 40 | black 0.25 | the item being dragged (icon in edit mode, list row) |

  (all est.) Dark: same offsets, colour black 0.45, plus a hairline white 0.08 rim on
  menus and alerts.

---

## 7. App icons

### 7.1 Shape and canvas

- Canvas: square. Tessera renders tiles from any source icon at the needed size
  (`image://tessera/appicon/<appId>`), so the "canvas" is the tile size in physical
  pixels.
- Mask: superellipse n = 5 (exists in `TesseraImageProvider::tilePath`), equivalent to
  a continuous rounded square with radius about 0.225 x size. The newest reference
  grid is slightly rounder; Tessera keeps n = 5 (est. close enough) and revisits after
  device review.
- The mask is applied by the system; source artwork is always square and unmasked.
- Shadow under icons on the Home Screen: none at rest (est.); legibility comes from
  the label shadow. Dragged icons: `shadow.lifted`.

### 7.2 Glyph grid for Tessera's own tiles

Tessera's first-party icons are a monochrome glyph on a two-stop gradient tile. To
make all 22 look like one family (they mostly do already):

| Element | Value (fraction of tile size) |
|---|---|
| Glyph bounding box, square glyphs | 0.56 (est.) |
| Glyph bounding box, wide glyphs | width 0.64, height <= 0.50 (est.) |
| Glyph bounding box, tall glyphs | height 0.64, width <= 0.50 (est.) |
| Circular glyphs (clock face, record) | diameter 0.62 (est.) |
| Optical centre | geometric centre; asymmetric glyphs shift up to 0.02 toward their light side |
| Stroke weight (line glyphs) | 0.065 of tile (est.; about 4 pt at 62 pt) |
| Gradient | top colour = base lightened 8%, bottom = base darkened 6% (est.), vertical |
| Edge | a one-pixel inner rim, white 0.18 at the top fading to 0 at mid-height (est.), giving the tile a lit edge |

Third-party icons (any freedesktop app icon):

- Square full-bleed icons are masked directly.
- Non-square or icons with their own transparent margin are composited on a
  background: white in light, rgb(44,44,46) in dark (est.), scaled so their content
  box covers 0.80 of the tile (est.), centred. Drop shadows embedded in the icon are
  kept (cannot be removed reliably).
- Symbolic-only apps (no colour icon) get a gray-gradient tile with the glyph in white.

### 7.3 Sizes by context

| Context | Size (pt) | Token |
|---|---|---|
| Home Screen grid and dock | 62 (today; reference phones of this width use 60-64) | `iconSize.app`, `iconSize.dock` |
| App Library large tiles | 62 / small 4-up 28 (est.) | `iconSize.appLibrary` (48 today) |
| Search results / suggestions | 48 (est.) | |
| Notification banners and cards | 38 | `veil.appTile` |
| Settings rows (colour tile with glyph) | 29 | `KitTheme.iconTile` |
| Spotlight-style small list | 29 | |
| Folder preview mini icons | 14 | `iconSize.folderMini` |
| Switcher card header | 32 (est.) | |

Icons are rasterised at `size x devicePixelRatio` (exists) so they are crisp at 2.75.

### 7.4 Appearances

People can choose the Home Screen icon appearance (Settings > Home Screen, new key
`homescreen.iconStyle`):

| Style | Tile | Glyph |
|---|---|---|
| default | gradient colour tile | white glyph |
| dark | near-black gradient rgb(28,28,30) -> rgb(18,18,20) (est.) | glyph in the app's base colour, lightened 10% |
| tinted | dark gradient as above | glyph in a user-chosen hue (one for all icons), lightness from the glyph's own luminance |
| clear (P2) | Glass (5.4), light or dark | glyph white or black at 0.9 |

- "Automatic" follows the appearance: default in light, dark in dark.
- Third-party colour icons in dark/tinted: converted by desaturation and luminance
  remap onto the dark tile (tinted: colourised with the chosen hue) (est.).
- Widgets follow the same style (their own spec); the dock and folders follow it.

### 7.5 Icon states

- **Pressed**: darken, not fade: overlay black 0.30 masked to the tile (est.; today
  opacity 0.55, which shows the wallpaper through the icon). Applied on touch down
  with no delay, removed with a 150 ms fade on release/cancel.
- **Badge**: red (`red`) capsule, height 22 pt (est.: today 22), min width 22,
  horizontal padding 6, text `fixed.badge` white; centre placed at the tile's top-right
  corner offset (-4, +4) pt inward (est.); hairline border of the background colour
  at 1.5 pt (exists).
- **Launching**: covered by the launch-zoom spec (homescreen / appswitcher).
- **Downloading / unavailable** (P2): tile at 0.35 saturation with a circular progress
  ring, 0.55 x size, white 0.9, 3 pt stroke.

---

## 8. Interface icons (glyphs in UI)

- Sources: freedesktop symbolic icons via `Icon { name }`, Kit's own line icons
  (`KitIcons.js`), or SVGs drawn in the module (`modules/<m>/assets/`). Never reference
  icons from the reference platform.
- **Sizes relative to text**: small = 0.9 x cap-height-matched (about 15 pt next to
  Body), medium = 22 pt next to Body, large = 28 pt (est.). They scale with the text
  step via `Theme.scaled()`.
- **Weight matches the adjacent text**: Kit line icons stroke 2.0 on the 24 grid for
  Regular text, 2.3 for Semibold, 2.6 for Bold (est.); Bold Text bumps one step.
- **Optical centring**: asymmetric glyphs carry their own padding in the SVG so
  geometric centring looks right.
- **Colour**: glyphs take label colours (primary, secondary) or the accent when
  tappable; on materials use vibrant tokens.
- **Module asset SVGs must render.** `Icon { name }` accepts absolute filesystem
  paths and Qt resource paths (`:/qt/qml/Tessera/<M>/assets/x.svg` and
  `qrc:/...`). Today resource paths render nothing (section 13, broken).
- Bar glyph buttons: 22 pt glyph (est.) in a 44 x 44 target.
- Fallback: an unknown icon name renders a neutral placeholder (rounded square
  outline, 1.5 pt, `tertiaryLabel`) and logs once, never an empty space.

---

## 9. Accessibility settings that change visuals

All of these apply live (no restart), in the shell and in all apps, within 100 ms of
the settings file changing.

| Setting | Key | Status | Visual effect |
|---|---|---|---|
| Text size | `display.textSize` 0..11 | exists (0..6, uniform scale) | 3.4 table; non-text metrics via `scaled()`; layout stacking at AX steps |
| Larger accessibility sizes | `accessibility.largerText` | exists (sets 6) | unlocks steps 7..11 in the text-size slider; off clamps to 6 |
| Bold Text | `accessibility.boldText` | exists (partial) | 3.7 weight step-up for all text and glyphs |
| Increase Contrast | `accessibility.increaseContrast` | **new** | IC colour variants (4.x); material/Glass changes (5.2, 5.4); separators stronger; disabled controls keep 3:1 |
| Reduce Transparency | `accessibility.reduceTransparency` | exists (shell only, translucent fallback) | content materials -> opaque solids (5.2); Glass frosted (5.4); Kit `Backdrop`, `ContextMenu`, nav/tab bars opaque; dims unchanged |
| Button Shapes | `accessibility.buttonShapes` | **new** | text-only buttons (bar buttons, inline links, plain `KitButton`) get a capsule background of `tertiaryFill` (est.) or an underline for inline links; ensures tappable text is identifiable without colour |
| On/Off Labels | `accessibility.onOffLabels` | **new** | toggle shows a vertical bar glyph (1 x 10 pt, white) in the on-state track and a ring glyph (8 pt circle, 1.5 pt stroke, `secondaryLabel`) in the off-state track (est. geometry) |
| Differentiate Without Colour | `accessibility.differentiateWithoutColor` | **new** | status shown by colour also gets a shape/glyph: e.g. Wi-Fi off in Control Center draws a slash, unread dot becomes a filled circle with a ring, red/green delta labels get up/down arrows |
| Reduce Motion | `reduceMotion` (shell.conf) | exists | Motion spec; here: appearance cross-fade 150 ms, Glass no elastic, parallax off |
| Dark appearance / auto | `darkMode`, `appearanceMode` | exists | section 4 |
| Invert colours (P2) | `accessibility.invertColors` | **new, P2** | compositor-level colour inversion shader of the whole output, except surfaces flagged as media (photos, video, app icons, wallpaper); implemented in `shell/` |

Settings app layout for these (owned by apps/settings): Accessibility > Display &
Text Size lists Bold Text, Larger Text (with the 12-step slider when on), Button
Shapes, On/Off Labels, Reduce Transparency, Increase Contrast, Differentiate Without
Colour; each toggle uses `Haptics.selection()` (Kit Toggle does).

Text-size slider: discrete 7 (or 12) detents, `Haptics.selection()` on each detent,
live preview text in Body that re-renders as the thumb moves (the whole Settings
app updates live as well).

---

## 10. Dark mode details and edge cases

- Dark is not an inversion: backgrounds go black/near-black, labels go white, accent
  hues get slightly brighter (4.7), shadows mostly disappear and are replaced by
  hairline rims and elevated (lighter) backgrounds.
- Base vs elevated: a sheet over a black list must be visibly lighter (28,28,30) so the
  layering reads (4.6). In light, layering is shown by the dim and shadow.
- Full-black app content in the switcher sits on an elevated card background.
- Images: no automatic change; white-background thumbnails get the 6% dim (4.10).
- Wallpaper: the wallpaper module may dim the wallpaper in dark (its own spec), and
  materials over it must still pass vibrancy contrast.
- Dark + IC + Reduce Transparency together is the hardest case: every label token on
  every background must still pass 4.9; this combination is a required screenshot.
- The status bar content colour follows what is behind it (white over dark wallpaper
  or dark apps, black over light apps); that is the status bar spec, but it reads the
  appearance from these tokens.

---

## 11. Right-to-left

- Layout mirrors: leading/trailing margins, row accessory positions, back chevron
  points right, navigation pushes from the left, swipe actions reveal from the other
  side, sliders and progress bars fill from the right.
- Do not mirror: the digits inside a number, phone numbers, clocks and clock faces,
  logos, checkmarks and other universal marks, photos and artwork, and any control
  that means a physical direction ("to the right" always points right). Media
  transport glyphs (play, pause, skip) are treated as real-world marks and do not
  mirror (est. decision for Tessera); the scrubber/progress bar they sit on does.
- Mirror: progress bars, sliders and rating controls (fill and the order of their
  end-value glyphs and numerals), back/forward and next/previous navigation glyphs,
  glyphs that depict text or reading direction (text alignment, list bullets, reply
  arrows), and ordered sequences of images (chronological thumbnails).
- Paragraph alignment follows the paragraph's language, not the UI direction.
- Qt implementation: `LayoutMirroring.enabled` + `childrenInherit` at the window root
  when the locale is RTL; Kit components must use anchors/`Row` (which mirror) and
  avoid hard-coded `x` math; glyphs get a `mirrorInRtl` flag.

---

## 12. Writing (UI text conventions that affect layout)

- Title-style capitalisation for buttons, bar buttons, tab titles and screen titles;
  sentence case for messages, footers, alert bodies, placeholders. Section headers in
  grouped lists: uppercase rendering of a sentence-case string is a style choice of the
  list component (Kit today uppercases; keep, with +0.02 em tracking).
- Alert buttons: one or two words, verbs ("Delete", "Keep"); "Cancel" for cancelling;
  "OK" only in purely informational alerts.
- Never put hard-coded line breaks in strings; let leading and wrapping work at every
  text size.
- Ellipsis character (U+2026) for truncation and "more" affordances, never three dots.

---

## 13. Current Tessera vs spec

### 13.1 What exists and is right

- Token singletons `Theme` (core) and `KitTheme` (kit) with a sync test
  (`kit.token_sync`); dark/light follow the shell live in shell and apps.
- Label, background and fill values for the base appearance match the reference
  within rounding (4.2-4.4).
- 4-pt spacing scale, 16 pt margin, 44 pt nav bar, 49 pt tab bar, 29 pt row icon tile.
- Content materials with backdrop capture, blur, saturation, tint and a software
  fallback; one-material-per-panel rule; recursion-safe sources. GL screenshot of
  Control Center (`/tmp/spec-foundations/cc-dark.png` during this review) looks right.
- App icon tiles use a continuous superellipse mask and are rasterised at device
  pixel ratio.
- Text size (7 steps), Bold Text and Reduce Transparency keys exist and propagate live.

### 13.2 What is wrong

| Where | Observed | Expected |
|---|---|---|
| `Theme._font` / `KitTheme._font` | one multiplier `textScale` (0.82..1.4) applied to every style | per-style table (3.4); small styles grow faster; 11 pt floor |
| same | smallest step: Caption 2 = round(11 x 0.82) = **9 pt**, Caption 1 = 10 pt | never below 11 pt |
| same | Bold Text: `weight < DemiBold ? DemiBold : weight` | one weight step up for every weight (3.7); Headline/titles get bolder |
| same | tracking +0.2 (largeTitle, title1), +0.1 (title2), -0.3 (body) | Inter curve (3.3): -0.74 at 34, -0.22 at 17 |
| all text | no line height set anywhere (2 uses of `lineHeight` in the tree) | fixed leading per style (3.5) |
| `Theme` palette | Tessera's own hues (e.g. blue #2F7BF6 light) | reference palette (4.7) incl. mint, cyan, brown |
| `Material` reduce transparency | fallback tint alpha 0.60-0.93: unblurred content shows through | opaque solids (5.2) |
| Kit `Backdrop`, `ContextMenu`, nav bar | ignore Reduce Transparency (`KitSettings` has no such property) | opaque in RT mode |
| Kit components | hard-coded radii: Alert 14, ContextMenu 14, ActionSheet 14, SegmentedControl 9/7, SearchField 10/8, Stepper 8, ListRow tile 7, Toggle 13.5, Slider 2/14 | tokens (6.3) incl. capsules |
| Kit + apps | 49 literal `font.pixelSize` (kit 9, clock 13, browser 8, music 7, photos 5, ...) | text styles; scaled |
| Kit + apps + modules | hundreds of literal colours (`#rrggbb`, `Qt.rgba`) outside the token files (kit 53 incl. KitTheme, weather 43, camera 26, photos 24, browser 21, homescreen 18, clock 18, widgets 16, lockscreen 14, settings 14) | semantic tokens; content-specific colours (weather gradients, camera UI) allowed only as named local tokens with dark/IC variants |
| `AppIcon.pressed` | opacity 0.55 (wallpaper visible through the icon) | black 0.30 overlay (7.5) |
| `Theme.safeArea.bottom`, `KitTheme.safeBottom` | 21 pt | 34 pt (2.3) |
| `Theme.radius.sheet` | 12 | concentric 28 / 36 (6.3) |
| Rounded containers | circular-arc `Rectangle.radius` everywhere except icons | continuous corners for radius >= 12 (6.1) |
| `KitTheme.hairline` | 0.5 pt (1.375 px on FP4) | one physical pixel (2.1) |
| `Theme.iconLabel` | Medium 12 | Regular 12 (est.) with wallpaper legibility shadow |

### 13.3 What is missing

- Accessibility text steps AX1-AX5; `isAccessibilitySize`; stacking rules; the
  enlarged-item viewer for tab bars.
- Increase Contrast (key, LiveSettings/KitSettings property, IC colour variants,
  material/separator changes). Not present anywhere in the tree.
- Button Shapes, On/Off Labels, Differentiate Without Colour keys and effects.
- Elevated backgrounds and the `Elevation` attached property.
- Tokens: `quaternaryFill`, `opaqueSeparator`, `placeholderText`, `link`,
  `secondaryGroupedBackground`, `tertiaryGroupedBackground`, `mint`, `cyan`, `brown`,
  `gray2..gray6`, `destructive`, `onAccent`, vibrant set, `dim.*`, `shadow.*`,
  `radius.concentric/capsule/groupedCard/alert/menu`, `hairline`, `leading.*`,
  emphasized style variants, tabular figures, `fixed.*` styles.
- `ContinuousRect` and the `Glass` material; scroll edge effect (soft) in Kit bars.
- Appearance cross-fade on light/dark switch (today the frame just changes).
- Home Screen icon appearances (dark, tinted).
- Contrast ctest.

### 13.4 What is broken (observed by running the prebuilt trunk binaries)

1. **Module SVG icons render blank.** `tessera-shot --dark --state
   '{"locked":false,"setupComplete":true,"ccOpen":true}'` (GL backend): the Do Not
   Disturb tile, the Appearance tile (white "on" tile with no glyph), the brightness
   slider (no sun glyph), and the flashlight and timer buttons show no glyph. Cause:
   `IconResolver::find()` treats `":/qt/qml/Tessera/ControlCenter/assets/moon.svg"` as
   an absolute path (`QFileInfo::isAbsolute()` is true for Qt resource paths) and then
   `SafeFile::isRegular()` / `readRegular()` call POSIX `open()` on it, which fails, so
   `renderSymbolic()` returns a transparent image. Every module that follows AGENTS.md
   ("SVGs you draw yourself in modules/<module>/assets/") and passes the resource path
   to `Icon { name }` is affected.
2. **Kit chrome ignores Text Size and Bold Text.** kitgallery with
   `settings.json {"display":{"textSize":6},"accessibility":{"boldText":true}}`
   (Presentation page, alert open): the large title, rows and alert text grow and go
   bold, but the back button "Components" stays 17 pt Regular, and the alert buttons
   "Cancel"/"Empty" stay 17 pt Regular next to a scaled, bold message. Cause: literal
   `font.pixelSize`/`font.weight` in `NavButton.qml:39-40`, `Alert.qml:131-132`, and
   likewise `ActionSheet.qml`, `SegmentedControl.qml`, `TabBar.qml`, `Badge.qml`,
   `SwipeActions.qml`. (Whether tab labels should scale is a spec choice — fixed per
   3.4 — but bar buttons and alert buttons must.)
3. **Text shrinks below the legibility floor.** At text size 0, `Theme.caption2` is
   9 pt and `caption1` 10 pt (computed from `kTextScale[0] = 0.82`); used by widgets,
   badges and footers.
4. **Largest text is far below the accessibility range.** The "Larger Text" switch
   sets step 6 = x1.4: Body 24 pt maximum versus 53 pt at the largest accessibility
   step; people who need large text cannot get it.
5. **Reduce Transparency makes some panels less legible**: content shows through the
   translucent fallback without blur (alpha 0.60 for `ultraThin`, 0.72 for `thin`).

---

## 14. Implementation tasks

Each task is scoped to one module or app directory. Core and shell are owned by the
architect: the tasks for `modules/core` and `shell` are requests to that owner
(file under `docs/core-requests/` from a module branch if a module agent needs them
first). Kit tasks must copy any changed core token line into the KitTheme shared block
(`kit.token_sync`).

### P0 (broken, or core to the feel)

**F-1. Icon: render Qt resource paths** — `modules/core`, S, spec 8, 13.4#1.
`IconResolver::find()` returns resource paths (`:/` and `qrc:/`) when
`QFile::exists()` is true; `renderSymbolic()` reads them with `QFile` (size-capped
like `SafeFile`) instead of POSIX `open()`. Unknown names draw the placeholder (8).
Acceptance: `tst_core` `test_icons` adds a case rendering
`:/qt/qml/Tessera/Core/...` test SVG and asserts non-transparent pixels via
`grabToImage`; `tessera-shot --dark --state '{"locked":false,"setupComplete":true,"ccOpen":true}'
--out modules/core/screens/cc-icons.png` shows glyphs on DND, appearance, flashlight,
timer and the brightness sun.

**F-2. Text-size table, floor and AX steps** — `modules/core`, M, spec 3.2-3.4.
Replace `kTextScale` with the 12 x 11 table (`LiveSettings.textStep` 0..11,
`textScale` kept as body ratio for legacy callers); `Theme` fonts read sizes from it;
add `Theme.leading.*`, `Theme.textStep`, `Theme.isAccessibilitySize`,
`Theme.scaled()`; `accessibility.largerText` unlocks 7..11. Update
`docs/SETTINGS-KEYS.md`. Acceptance: `tst_livesettings` asserts caption2 == 11 at
step 0, body == 17/22 at 3, body == 53/62 at 11, largeTitle == 60 at 11, steps 7..11
clamp to 6 when largerText is false.

**F-3. Kit text-size table, Bold Text and text styles** — `apps/kit`, M, spec 3.2-3.5, 3.7, 3.9.
Mirror F-2 in `KitSettings`/`KitTheme` (shared-block lines copied verbatim); add
`KitText.textStyle`/`emphasized`, fixed leading, `KitTheme.weight()`. Acceptance:
`tst_kitsettings` covers the same table points; `tst_kitcontrols` asserts
`KitText { textStyle: "body" }` has `lineHeight` 22 and implicit height 22 at step 3.

**F-4. Kit components: remove literal font sizes/weights** — `apps/kit`, M, spec 3.4 caps, 3.7, 13.4#2.
`NavButton`, `Alert`, `ActionSheet`, `SegmentedControl`, `TabBar`, `Badge`,
`SwipeActions` use styles (with the caps/fixed rules of 3.4) and `KitTheme.weight()`.
Acceptance: new test `tst_kittext.qml` sets textSize 6 + bold and asserts
`NavButton` label pixelSize == 23 (body at xxxLarge, capped) and weight == DemiBold,
alert button pixelSize follows body; screenshot
`apps/kitgallery/screens/alert-largetext.png` (Presentation > Alert at step 6 + bold).

**F-5. Bold Text weight step-up (shell)** — `modules/core`, S, spec 3.7.
`Theme.weight(w)` implements the table; `_font` uses it; fixed styles too.
Acceptance: `tst_core` asserts headline weight == Bold and largeTitle ==
ExtraBold with boldText on; caption1 == DemiBold.

**F-6. Inter tracking curve** — `modules/core`, S, spec 3.3.
`_font` computes letterSpacing from the final size (half for the Display cut).
Copy to KitTheme in the same change (`apps/kit` follow-up, XS, part of F-3).
Acceptance: `tst_core` asserts body letterSpacing within 0.01 of -0.22 and
largeTitle within 0.02 of -0.37 (Display cut) or -0.74 (Inter).

**F-7. Opaque Reduce Transparency** — `modules/core`, S, spec 5.2.
Add `solid` per material kind; `Material` uses it when
`LiveSettings.reduceTransparency`, keeps `fallback` for the software renderer.
Acceptance: `tst_core` `test_materialFallsBackInSoftware` extended: with
reduceTransparency set, the tint rectangle colour has alpha 1.0; screenshot
`modules/core/screens/material-rt.png` (Control Center with RT on).

**F-8. Kit honours Reduce Transparency** — `apps/kit`, S, spec 5.2, 9.
`KitSettings.reduceTransparency` (from settings.json
`accessibility.reduceTransparency`); `Backdrop` and `ContextMenu` use opaque
`secondaryBackground`-elevated colours, nav/tab bar backgrounds opaque.
Acceptance: `tst_kitsettings` reads the key; `tst_kitoverlays` asserts the
ContextMenu backdrop colour alpha == 1 with RT on.

**F-9. Semantic colour set, IC and elevation (shell tokens)** — `modules/core`, L, spec 4.1-4.7.
Add the full token set of section 4 with light/dark/IC(/elevated) values; add
`accessibility.increaseContrast` to `LiveSettings`; add the `Elevation` attached
property (C++, propagating); update the palette hues. Acceptance: `tst_core`
asserts a sample of tokens in all four modes; new ctest `core.contrast`
(QtTest) computes WCAG ratios of label/secondaryLabel on every background in every
mode and fails below 4.9's minimums; screenshot set
`docs/screens` is NOT regenerated (architect-owned) — use
`modules/core/screens/palette-{light,dark,ic-light,ic-dark}.png` from a palette test
component.

**F-10. Kit colour set, IC and elevation** — `apps/kit`, M, spec 4, 4.6.
Copy the new token lines into KitTheme's shared block; `KitSettings.increaseContrast`;
`Elevation` (Kit's own copy, Kit does not link core) used by `Sheet`, `Alert`,
`ActionSheet`, `ContextMenu` roots and read by `ListSection`/`ListRow`/
`GroupedListView`. Acceptance: `tst_kitoverlays` asserts a `ListRow` inside a
presented `Sheet` in dark has background rgb(44,44,46); screenshot
`apps/kitgallery/screens/sheet-dark.png` shows the lighter elevated sheet.

**F-11. Settings: accessibility display options** — `apps/settings`, M, spec 9.
Add Increase Contrast, Button Shapes, On/Off Labels, Differentiate Without Colour
toggles; Larger Text unlocks a 12-step slider with selection haptics and a live
preview. Acceptance: app test toggles each switch and asserts settings.json keys;
`app-shot.sh settings` script navigates to Accessibility and expects the switch
objectNames; screenshots `apps/settings/screens/accessibility-display.png` and
`text-size-ax.png`.

### P1

**F-12. ContinuousRect** — `modules/core`, M, spec 6.1.
SDF shader item with radius, per-corner radii, border, smoothing; software fallback
draws a `Shape` path. `Material` uses the same mask. Acceptance: `tst_core` grabs a
100 x 100, r = 24 ContinuousRect and asserts the pixel at (24, 2) is transparent
(a circular arc would be opaque there) and at (50, 1) opaque; screenshot
`modules/core/screens/continuous-corners.png` (overlay of circular vs continuous).

**F-13. Radius tokens, concentric helper, hairline, safe area** — `modules/core`, S, spec 2.1, 2.3, 6.2, 6.3.
Add `radius.concentric/capsule/groupedCard/alert/menu`, change `sheet`, `dock`,
`banner` values, `Theme.hairline`, bottom safe area 34. Note: consumers
(homescreen dock, notifications banners) review their screenshots after this lands.
Acceptance: `tst_core` asserts `radius.concentric(36, 8, 12) == 28`,
`hairline * Screen.devicePixelRatio == 1`, `safeArea.bottom == 34`.

**F-14. Kit shapes to tokens** — `apps/kit`, M, spec 6.3, 6.1.
Replace literal radii in Alert, ContextMenu, ActionSheet, SegmentedControl (capsule),
SearchField (capsule), Stepper, ListRow tile, Toggle, Slider; inset-grouped cards use
`radius.groupedCard` with continuous corners (Kit's own ContinuousRect copy or shader);
`safeBottom` 34; `hairline` physical. Acceptance: grep-based ctest
(`kit.no_literal_radius`) fails on `radius: <number>` in `apps/kit/qml` except
`height / 2` forms; kitgallery screenshots regenerated (`controls.png`, `lists.png`,
`alert.png`).

**F-15. Vibrancy tokens and material IC** — `modules/core`, S, spec 5.2 (IC), 5.3.
`Theme.vibrant` sets, `Material.darkStyle`, IC tint/border. Acceptance: `tst_core`
asserts `Material { kind: "regular" }` in dark has `darkStyle` true and with IC the
tint alpha == 0.77; CC module adopts in a follow-up (controlcenter task).

**F-16. Glass material (regular + clear)** — `modules/core`, L, spec 5.4.
New `Glass` item: shared half-resolution capture, lens/tint/rim shader, adaptive
light/dark with hysteresis, press glow and scale, RT/IC/reduce-motion variants,
software fallback. Acceptance: `tst_core` (software) asserts fallback colours and
that `pressed` drives `scale` to 1.06 with a spring and back; `shot.glass_gl` ctest
renders Glass over a striped backdrop with real GL and asserts pixels at the rim
differ from the interior (lensing present); screenshots
`modules/core/screens/glass-light.png`, `glass-dark.png`, `glass-clear.png`.

**F-17. Kit bars: soft scroll edge effect** — `apps/kit`, M, spec 5.5.
Nav bar and tab bar backgrounds become transparent at rest and show the soft edge
band once content scrolls under; hard style when `Page` has a pinned accessory.
Acceptance: `tst_kitnavigation` asserts the band opacity is 0 at scrollOffset 0 and
1 after 8 pt of scroll; screenshot `apps/kitgallery/screens/navigation-scrolled.png`.

**F-18. Appearance cross-fade** — `shell` (request to the architect), S, spec 4.10.
On `ShellState.darkMode` change, grab the window, overlay it, fade 300 ms (150 ms with
reduce motion). Acceptance: tessera-shot script toggles `darkMode` and shoots at
+100 ms: expect a mid-blend (pixel of the status bar clock between light and dark
values); `{"expect":{"darkMode":true}}`.

**F-19. App icon pressed state** — `modules/core`, S, spec 7.5.
`AppIcon.pressed` darkens with a masked black 0.30 overlay instead of opacity.
Acceptance: `tst_core` grabs a pressed AppIcon over a white backdrop and asserts the
centre pixel is darker and alpha 1.

**F-20. Fixed shell styles and tabular figures** — `modules/core`, S, spec 3.1, 3.6.
`Theme.fixed.*` styles (statusBar, iconLabel, badge, tabBarLabel, lockClock,
lockDate) that do not scale but do follow Bold Text; `Theme.tabularFeatures`.
Acceptance: `tst_core` asserts `fixed.iconLabel.pixelSize == 12` at text step 11 and
its weight == DemiBold with bold text.

**F-21. Adopt fixed styles in the status bar and lock screen** — `modules/statusbar`, S, spec 3.6.
Status bar uses `Theme.fixed.statusBar` with tabular figures (clock does not jitter).
Acceptance: test asserts the clock font has tnum and does not change size at step 11;
screenshot `modules/statusbar/screens/statusbar-ax.png`. (Lock screen: same change as
a separate `modules/lockscreen` S task, screenshot `lock-ax.png`.)

**F-22. Accessibility stacking in Kit rows** — `apps/kit`, M, spec 3.8.
`ListRow` stacks value under title and wraps text at AX steps; row min height grows;
`Alert` stacks buttons vertically at AX steps. Acceptance: `tst_kitcontrols` at step 9
asserts the value label's y > title's y + title height; screenshot
`apps/kitgallery/screens/lists-ax.png`.

### P2

**F-23. Button Shapes, On/Off Labels, Differentiate Without Colour in Kit** — `apps/kit`, M, spec 9.
`KitSettings` reads the three keys; `NavButton`/plain `KitButton` capsule background,
Toggle on/off glyphs. Acceptance: `tst_kitcontrols` asserts the toggle glyph items
are visible only when onOffLabels is on; screenshot `controls-a11y.png`.

**F-24. Same three settings in shell controls** — `modules/controlcenter`, S, spec 9.
CC toggles show slash glyphs / outlines for off states under Differentiate Without
Colour; Button Shapes on text buttons in expanded modules. Acceptance: CC test with
the setting on asserts the off-state indicator item is visible; screenshot
`cc-dwc.png`.

**F-25. Home Screen icon appearances** — `modules/core` (image provider), M, spec 7.4.
`image://tessera/appicon/<id>?style=dark|tinted&hue=` renders dark/tinted tiles;
`homescreen.iconStyle` key. Acceptance: `tst_appmodel` renders an icon in each style
and asserts tile background luminance < 0.15 for dark; a homescreen follow-up (S)
passes the style and adds `modules/homescreen/screens/home-dark-icons.png`.

**F-26. Enlarged-item viewer for tab bars** — `apps/kit`, M, spec 3.8.
Long press on a tab item at AX steps shows the viewer; slide to change; selection
haptic. Acceptance: `tst_kitnavigation` long-presses at step 8 and asserts the viewer
is visible and `KitHaptics.lastEvent == "selection"` after sliding to the next item.

**F-27. Literal colours and font sizes out of apps** — one task per app directory
(`apps/weather` M, `apps/camera` S, `apps/photos` S, `apps/browser` S,
`apps/clock` M, `apps/music` S, `apps/files` S, `apps/phone` S, `apps/contacts` S,
`apps/settings` S), spec 3.9, 4. Content colours become named local tokens with
light/dark(/IC) values; text uses Kit styles. Acceptance per app: a grep ctest
(`<app>.no_literal_font`) fails on `font.pixelSize: <number>`; dark screenshots of the
main screens updated.

**F-28. Same for shell modules** — one task each: `modules/homescreen` S,
`modules/lockscreen` S, `modules/widgets` S, `modules/setup` S, `modules/notifications`
S, spec 4. Acceptance: module tests pass in dark and IC; screenshots `*-ic.png`.

**F-29. Accent colour choice** — `modules/core` S + `apps/settings` S, spec 4.7.
`appearance.accent` key; `Theme.accent`/`KitTheme.accent` follow. Acceptance: test
sets the key to "pink" and asserts `accent` == pink in light and dark.

**F-30. Invert colours** — `shell` (request), M, spec 9.
Output-level inversion shader excluding media-flagged surfaces. Acceptance:
tessera-shot with the setting renders an inverted Settings window and an unchanged
wallpaper region.

---

## 15. Acceptance overview (what reviewers look at)

Required screenshots once P0 and P1 land (`tessera-shot` / `app-shot.sh`, scale 2):

| File | How |
|---|---|
| `modules/core/screens/cc-icons.png` | shell, CC open, dark, GL |
| `modules/core/screens/palette-{light,dark,ic-light,ic-dark}.png` | palette test component |
| `modules/core/screens/material-rt.png` | CC open with reduce transparency |
| `modules/core/screens/continuous-corners.png` | test component |
| `modules/core/screens/glass-{light,dark,clear}.png` | test component over striped/photo backdrop, GL |
| `apps/kitgallery/screens/alert-largetext.png` | step 6 + bold, alert open |
| `apps/kitgallery/screens/lists-ax.png` | step 9 |
| `apps/kitgallery/screens/sheet-dark.png` | elevated sheet |
| `apps/settings/screens/accessibility-display.png`, `text-size-ax.png` | Settings |

Required combination checks (tests, not only screenshots): dark + IC + RT; light + IC;
text steps 0, 3, 6, 11; Bold Text on at step 3 and 11.
