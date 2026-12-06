# Tessera.Kit

QML toolkit for Tessera apps: original, inspired by the reference phone UI (large titles,
inset grouped lists, springs, sheets). Import with `import Tessera.Kit`. It is a QML module
(`build/qml/Tessera/Kit`, lib `tessera_kit`) plus the app runner (`tessera_apprunner`). It does
**not** link `tessera_core`: tokens are copied (see "Tokens") and a ctest keeps them identical.

Owner: kit team. App agents only use it (APPS-AGENTS.md); requests go to `docs/core-requests/kit-<app>.md`.

## Layout

```
src/kitspring.*     KitSpring      damped spring with finger-velocity hand-off (C++)
src/kitsettings.*   KitSettings    dark, reduce motion, text size table, accessibility display options, live (C++ singleton)
src/kitdevice.*     KitDevice      tier, hasCamera/hasModem/hasHaptics/..., model: what the shell found (TESSERA_TIER, TESSERA_CAPS)
src/kithaptics.*    KitHaptics     feedbackd over D-Bus, rate limited, no-op + recorded in mock (C++ singleton)
src/kitelevation.*  Elevation      attached `Elevation.elevated`, inherited by every item below (sheets, alerts, menus)
src/kitgesture.*    KitGesture     attached claimsHorizontal + claimsAt() for the content back swipe (C++)
src/kitlayout.*     KitLayout      attached `immediate`: a Column / Row lays out at once instead of at the next frame (C++)
runner/apprunner.*  tessera::runApp   QGuiApplication + engine + the screenshot mode (see apps/README.md)
qml/                the components below, KitTheme/KitMotion singletons, KitIcons.js
src/kitclipboard.*  KitClipboard   plain-text system clipboard (C++ singleton)
src/kitcollation.*  KitCollation   natural, case-insensitive name order for C++ models ("a2" < "a10"), no ICU needed (C++)
tests/              tst_kitcontrols / tst_kitnavigation / tst_kitlists / tst_kittabs / tst_kitoverlays / tst_kittext /
                    tst_kittextfields, tst_kitperf (QML), tst_kitsettings, tst_kitcollation (C++), check-tokens.sh (ctest kit.token_sync),
                    qmloverrides.cpp (tessera-qml-overrides: ctests kit.no_member_overrides, apps.no_member_overrides),
                    check-literals.sh (ctest kit.no_literal_radius)
runner/             apprunner (runApp: every app's main; runHost: tessera-apphost, the prewarmed host), README
perf/               ListPerf.qml (app-perf.sh kit), RowBench.qml + kitbench.cpp (tessera-kit-bench), README: how to measure
screens/            Kit screenshots: foundations (text sizes, contrast, elevation, reduce transparency/motion) and
                    navigation/lists/tabs scenes (scenes/*.qml loaded via TESSERA_APP_SHOT_QML); make-screens.sh regenerates them
```

## Components

| Component | Purpose / main API |
|-----------|--------------------|
| `AppWindow` | Root of `Main.qml`. Edge to edge under the shell (393 x 851 default), themed background, children go into `contentRoot`. Hands the shell's insets to `KitSafeArea`; `statusBarStyle` ("auto" / "light" / "dark") is reported to the shell. |
| `KitSafeArea` | Attached, inherited safe-area insets (`top`, `right`, `bottom`, `left`, window units). Page bars, sheets, popovers, context and edit menus stay below `top`; set an edge on an item to override it for its subtree. |
| `NavigationStack` | `initialItem` (Component), `push(componentOrUrl, props)`, `pop()`, `popTo(page)`, `popToRoot()`, `depth`, `pages`, `currentPage`, `progress` (1 = settled), `busy`, `backGesture`, `contentBackGesture`, `transitionProgress(p)`. Pages slide in from the right, the page below moves back at 30% and dims; bar items cross-fade with `p`. Interruptible: back taps during a pop go one level further, push during a pop completes it, pop during a push reverses with the spring velocity, the edge strip grabs a pop in flight. **Back swipe** from the left edge (20 pt) or anywhere on the content when nothing under the finger claims horizontal drags (`KitGesture`); release velocity goes to the spring. Ignores a double tap that pushes the same page twice. |
| `Page` | `title`, `subtitle`, `largeTitle` (true), `largeSubtitle`, `titleColor`, `titleContent`, `backTitle`, `backButtonStyle` ("minimal" chevron circle / "titled"), `backGesture`, `edgeEffect` ("soft"/"hard"/"none"), `leading` / `trailing` (bar items, grouped on floating `KitSurface`s), `toolbar` (bottom toolbar items), `hidesTabBar`, `bottomInset`, `flickable` (auto-detected), `stack`, `headerHeight`, `collapse`, `scrollOffset`, `inlineTitleShown`, `edgeEffectOpacity`, `scrollToTop(animated)`. The large title moves 1:1 with the content (grows slightly when pulled), the inline title appears with hysteresis past 40 pt, the edge effect fades in over 12 pt. Back button long press opens a menu of the pages below. |
| `NavButton` | Bar button: `text`, `iconName`, `bold`, `destructive`, `prominent` (tinted capsule), `accessibleName`, `onClicked`, `menu` (a `Menu`: tap opens it; press-and-drag or a 0.3 s hold opens it for scrubbing). In a bar or toolbar it draws label-coloured on a `KitSurface`; consecutive icon-only buttons share one capsule. |
| `GroupedList` / `InsetGroupedList` | Flickable of `ListSection`s. Inset = rounded cards. `topPadding`, `bottomPadding` (home indicator aware). Short, static lists. |
| `GroupedListView` | Virtualized `ListView` with `model`, `sectionProperty`, `rowDelegate: Component { ListRow { required property var model; required property int index; ... } }`. Draws inset cards, section headers and sets `isFirst`/`isLast` per section. Section footers are not supported (ListView has no section footer). |
| `ListSection` | `header`, `footer`; children are rows (or any Item). Marks `isFirst`/`isLast` so separators and corners are right; hide rows with `visible: false`. |
| `ListRow` | `title`, `subtitle` (detail line), `value`, `chevron`, `showSwitch` + `checked` + `onToggled(on)`, `checkmark`, `iconName` + `iconColor` (colour tile), `destructive`, `enabled`, `onClicked`, `onLongPressed(x, y)`, `trailingContent` (default property), `contextMenu` (+ `contextMenuItems`): a hold squeezes the row and opens that `ContextMenu` with a lifted preview; sliding onto a row and lifting chooses it. Moving 10 pt cancels the hold. |
| `SwipeActions` | Wraps a row: `actions` / `trailingActions` and `leadingActions: [{name, text, icon, color, style: "destructive", confirm}]`, `fullSwipe`, `leadingFullSwipe`, `onTriggered(name)`; `actions[0]` is the edge-most button and expands over the others on a long swipe (light impact at the threshold). One open row at a time; tapping it, tapping elsewhere or scrolling closes it. Destructive actions slide the row off and collapse it. `open(side)`, `close()`, `trigger(name)`, `revealed`, `opened`, `openSide`. |
| `PullToRefresh` | `flickable`, `refreshing`, `threshold` (80), `hold`, `progress`, `onRefresh`. Fires once during the drag at the threshold (light impact), holds the content 60 pt open while `refreshing` (also when set from code), closes after the spinner fades. |
| `Toggle` | 64 x 28 switch: `checked`, `onToggled` (only on user changes, light impact), `tint`, `classic` (51 x 31; follows `KitTheme.classicSwitch`). Tap flips on release; drag the lens knob, release projects; vertical moves go to the list. Knob `toggleKnob`. |
| `SegmentedControl` | `model: ["A", "B"]`, `currentIndex`, `onActivated(i)`; segments named `segment<i>`. |
| `Slider` | `from`, `to`, `value`, `stepSize` (ticks + haptic), `ticks`, `neutralValue`, `minIcon` / `maxIcon`, `momentum`, `jumpToTap` (default true for existing callers), `onMoved`. Capsule lens thumb, relative drag, end squash. |
| `Stepper` | `from`, `to`, `value`, `step` (reals allowed), `onValueModified`; hold to repeat. |
| `SearchField` | `text`, `placeholder`, `active`, `onTextEdited(t)`, `onAccepted`, `onCancelled`; Cancel slides in while active. |
| `KitTextField` | Single-line field (spec `docs/specs/keyboard.md` 2.15): `text`, `placeholder` (hidden by text, not by focus), `contentType` ("text", "name", "email", "url", "phone", "number", "decimal", "digits", "password", "search", "username", "oneTimeCode" -> `inputMethodHints`), `returnKey` ("default", "done", "go", "search", "send", "next", "prev", "join", "route", "continue" -> `enterKeyType`; next / prev move focus to the neighbouring kit field), `returnKeyAutoEnable` (no `accepted` while empty), `clearButton` ("never", "whileEditing", "always"), `autocapitalization`, `autocorrection`, `secure` (dots, last character shown 1 s), `leading` / `trailing` items, `style` ("plain" in a row, "rounded" 36 pt), `tint`, `flickable` (kept around the caret; default: nearest Flickable), `shareEnabled` + `onShareRequested`, `extraActions` + `onActionTriggered`, `editor`, `interaction`. Children: `textInput`, `placeholder`, `clearButton`. |
| `KitTextArea` | Multi-line text, same traits plus `ImhMultiLine`; `scrollable` (own Flickable `textFlickable`, default) or grows inside the page; `readOnly` + `selectable` for selectable read-only text (long press / double tap select, menu Copy / Select All). |
| `KitTextInteraction` | What both use (put it inside any `TextInput` / `TextEdit`): 2 pt accent caret (solid while typing, blinks after 500 ms), tap / double tap (word) / triple tap (paragraph), long press = caret drag with loupe, drag the caret directly, selection handles (no crossing, finger offset kept), auto-scroll at the edges, pans scroll, keep-caret-visible (8 pt, spring), edit menu per context. Highlight: accent at 0.25 / 0.35, text colour unchanged. objectNames `caret`, `selectionStartHandle`, `selectionEndHandle`, `loupe`, `editMenu`, `editMenu_<id>`, `editMenuMore`. The mouse follows the touch model. |
| `KitEditMenu`, `KitLoupe` | The capsule menu (`openAt(items, centerX, top, bottom)`, overflow chevron -> list, `onTriggered(id)`) and the magnifier (`show / follow / hide`), hosted in `AppWindow.overlay`. |
| `KitClipboard` | Plain-text clipboard singleton: `text`, `hasText`, `clear()`. |
| `TabBar` | `model: [{title, icon, iconPath, badge (-1 = dot), tint}]`, `currentIndex`, `floating` (capsule look with a selection platter; default is the classic strip with the home-indicator inset), `onSelected(i)` (also on reselect), `highlightedIndex`, `dragging`. Tap selects on release (no haptic); press and drag moves the selection with a tick per item. Items `tab<i>`, platter `selectionPlate`. |
| `TabView` / `Tab` | `Tab { title; icon; iconPath; badge; tint; page: Component }` or `Tab { NavigationStack {...} }`; `currentIndex`, `currentStack`, `preload`, `tabBar`, `barInset`, `select(i)`, `onSelected(i)`, `onReselected(i)`. One stack per tab, created on first selection and kept alive (instant switch); reselect pops to root / scrolls to top; `hidesTabBar` pages slide the floating bar out with the push progress. Max 5 tabs. |
| `KitSurface`, `BarSpacer` | Floating circle/capsule behind bar, toolbar and tab items (`prominent`, `tint`, `pressed`, `fill`); `BarSpacer { flexible }` breaks bar groups / splits the toolbar. |
| `KitLayout` | Attached `KitLayout.immediate: true` on a Column / Row / Grid / Flow: it re-lays out synchronously when a child is added, removed, shown, hidden or resized, so a tap that arrives before the next frame hits the item where it now is. `GroupedList` / `ListSection` use it (type into a search field that swaps sections, tap a result at once: no wait needed). |
| `KitGesture` | Attached `KitGesture.claimsHorizontal: true` keeps the content back swipe off an item (Kit sliders, toggles, segmented controls, steppers, swipe rows and horizontal flickables claim automatically). |
| `Sheet` | `present(detent?)`, `dismiss()`, `setDetent()`, `cycleDetent()`, `detents` (`"medium"` = half of large, `"large"`, `"fit"`, `{name, fraction}`, `{name, height}`; default `["medium", "large"]`), `selectedDetent`, `largestUndimmedDetent`, `dismissible` + `onDismissAttempted`, `showGrabber`, `scrollView` / `scrollExpands`, `title`, `leading` / `trailing`, `onDismissed`, `onClosed`. Drags from header or content (hand-off with the content's Flickable), floats below large, recedes the page at large (`AppWindow.recession`), grows to large for a focused input when the keyboard shrinks the window. |
| `ActionSheet` | `title`, `message`, `actions: [{text, destructive}]`, `cancelText`, `present(sourceItem?)` (with a source: anchored card, no Cancel), `onTriggered(i)`, `onCancelled`. |
| `Alert` | `title`, `message`, `actions: [{text, destructive, bold}]` (2 side by side, more stacked), `textFields`, `requiresText`, `haptic` (none by default), `present()`, `onTriggered(i)`, `onCancelled`. |
| `ContextMenu` | `items: [{text, icon, destructive, disabled, checked, inline + children}]`, `title`, `popupFor(item, rows?)` (lifted preview of the item, or `previewComponent`), `popupAt(x, y, rows?)` / `popupFrom(item, x, y, rows?)`, `backdropSource`, `onTriggered(i)`, `onPreviewActivated`. Blur needs the GL renderer; software shows a dim. |
| `Menu` | Button menu on a `Popover` card: `items` (as above + `subtitle`, `keepsOpen`, `children` = submenu), `title`, `preserveOrder`, `open(source)`, `close()`, `onTriggered(item, index)`. Below or above the source (rows reversed above), one submenu level, scrubbing from the button. Rows `menuItem<i>`. |
| `PopUpButton` | `options` (strings or items), `currentIndex`, `onActivated(i)`; label + up/down glyph, menu checks the current option. |
| `Popover` | Anchored card base (menus, compact date editor, anchored action sheet): `open(source)` / `openAt(rect)`, `close()`, `preferredWidth`, `above`, `coverWindow`, `sourceItem`; content = children. |
| `MenuPanel` | The rows of a menu without a background (used by `Menu` / `ContextMenu`). |
| `KitWheelPicker` | Drum picker: `columns: [{model \| count + labelAt, wrap, width, unit, alignment, index}]`, `isEnabled(c, i)`, `setIndex()`, `onMoved` / `onSettled(column, index)`. Columns `wheelColumn<i>`. |
| `DatePicker` | `mode` (date / time / dateAndTime / countdown), `style` (wheels / inline / compact / automatic), `date`, `minimumDate`, `maximumDate`, `minuteInterval`, `locale`, `countdownDuration`, `onEdited` / `onCommitted`. Compact pills open a popover. |
| `DateCalendar`, `TimeRow` | Month grid with paging and month/year wheels (`date`, `onPicked`); a form row with a time pill that expands inline wheels. |
| `ProgressBar`, `ProgressRing` | `progress` (springs up, jumps down), `label` / `valueText`; ring `size`, `indeterminate`, `cancellable` + `onCancelled`. |
| `EmptyState` | `iconName`, `iconStyle` ("plain"/"platter"), `tint`, `title`, `message`, `actionText`, `secondaryActionText`, `kind` ("search" with `query`, "loading", "error"), `onAction`, `onSecondaryAction`. Fades in when shown again. |
| `Avatar` | `name` (initials + stable colour), `source`, `size`. |
| `Badge` | `count` (99+), `dot`, `showZero`, `tint`. |
| `KitButton` | `text`, `iconName`, `style` (filled / tinted / gray / plain / glass / prominentGlass), `size` (mini 28 / small 34 / medium 40 / large 50; default keeps the old heights), `role`, `destructive`, `compact`, `cornerStyle`, `busy` + `busyText`, `menu` + `menuOnLongPress`. Press scales to 0.96; 44 pt hit area. |
| `KitText` | Text in a text style: `textStyle` ("body", "headline", "footnote", ... see Typography), `emphasized`; fixed leading per style. Setting `font:` directly still works (natural line pitch). |
| `ContinuousRect` | Rounded rectangle with continuous (smoothed) corners: `radius`, `topLeftRadius` ... (-1 = `radius`), `smoothing` (0.6), `color`, `borderWidth`, `borderColor`. Cards, sheets, alerts. |
| `KitIcon`, `Spinner`, `Backdrop` | 36 original line icons (`KitIcons.js`; unknown names fall back to "info"); 8-spoke stepping activity indicator (`size`, `hidesWhenStopped`); blur + tint over a source item (opaque with Reduce Transparency). |
| `KitMaterial`, `KitShadow` | Panel material (blur of `source` + tint on GL, opaque fallback on software); layered soft shadow (`kind: "thumb" \| "panel"`). |
| `KitDragFilter` | C++ drag arbiter for sheets: decides once per gesture (`wants(dx, dy, x, y)`) whether to steal from child Flickables; `translation`, `velocity()`, `onStarted`, `onFinished(v)`. |
| `KitTheme`, `KitMotion` | tokens and spring presets (singletons). |
| `KitSpring`, `KitSpringBehavior` | gesture springs (`snapTo` while dragging, `animateTo(target, velocity?)` on release; without a velocity it uses `releaseVelocity()`, which is 0 when the finger rested > 80 ms) and a `Behavior`-style spring. |
| `KitSettings`, `KitHaptics` | `dark`, `reduceMotion`, `darkOverride`, `reduceMotionOverride` (-1 / 0 / 1, same as the `reduceMotion` override), `instantAnimations`, `timeoutScale` (tests: TESSERA_TEST_TIMEOUT_SCALE, at least 1), `startupDone` (true 100 ms after the app's first frame is on screen: gate everything the first screen does not show on it, e.g. `Loader { active: visible || KitSettings.startupDone }`), `textStep`, `largerText`, `boldText`, `reduceTransparency`, `blurQuality` (display.blurQuality, `"efficient"` default or `"full"`), `increaseContrast`, `buttonShapes`, `onOffLabels`, `differentiateWithoutColor`, `accent` (appearance.accent), `setOverride(key, value)`, `clearOverrides()`; `selection(source?)` (35 ms rate limit per source and after any haptic), `impact(style)`, `notification(type)`. |
| `Elevation` | attached: `Elevation.elevated` (set by `Overlay`); `KitTheme.bg(name, Elevation.elevated)` picks the lifted dark backgrounds. |

The gallery (`apps/kitgallery`) shows every one of them; its screenshots are in
`apps/kitgallery/screens/`. The text components are shown by `apps/kit/screens/TextDemo.qml`
(`apps/kit/screens/make-text-screens.sh`): `kit-textfields.png`, `kit-textfields-dark.png`,
`kit-selection.png`, `kit-loupe.png`, `kit-editmenu.png`, `kit-editmenu-dark.png`.

## Tokens: shared with Tessera.Core without linking it

`KitTheme.qml` / `KitMotion.qml` contain a block between `@shared-tokens begin <file>` and
`@shared-tokens end` markers: verbatim lines of `modules/core/qml/Theme.qml` and `Motion.qml`.
KitTheme's block holds the whole foundations colour set (labels, backgrounds incl. `elevated.*` and
`bg(name, elevated)`, fills, separators, palette, `accent` from `appearance.accent` via
`KitSettings.accent`, dimming layers), the type helpers (`weight()`, `tracking()`, `familyFor()`,
`_styleWeights`) with the font tokens, and spacing; KitMotion's holds the spring presets (incl.
`push page bounceBack momentum fade press thumb lens popIn popOut`) and the deceleration rates.
The Kit-side pieces those lines call (`textSize()` from the KitSettings table, `_makeFont()`) and
Kit-only metrics (nav bar height, row height, radii, control colours, ...) live outside the block.
ctest **`kit.token_sync`** (`tests/check-tokens.sh`) fails if any block line no longer exists
verbatim in the same group of the core file, if a group the Kit copies whole (spacing) gained a
token, or if the blocks shrink below 100 lines. When core changes a token: copy the new line into
the Kit block.

## Overlays

`Sheet`, `ActionSheet`, `Alert` and `ContextMenu` derive from `Overlay`. Declare them inside the
Page that opens them: on `present()` they reparent into `AppWindow.overlay` (z above the content
layer, so they cover the nav bar and tab bar) and fill it; the QObject parent is unchanged, so
they are destroyed with their page. Outside an `AppWindow` (unit tests in a plain Item) they stay
where declared. `hosted: false` opts out.

`ActionSheet`, `Alert` and `ContextMenu` build their visual part (dim, panel, rows, material,
preview) at the first `present()` / popup and keep it: until then each is a single item (about
1.4 / 0.8 / 1.7 ms of creation saved per declared overlay on a desktop, several times that on the
phone). Their rows and buttons are therefore not found by `objectName` before the first
presentation; `Alert.fieldText(i)` returns "" until then.

## Light / dark, reduce motion

`KitSettings` reads `$XDG_CONFIG_HOME/tessera/shell.conf` (`darkMode`, `reduceMotion`; the file the
shell persists its preferences to) and watches it, so every running app flips when the user toggles
dark mode in Control Center. Overrides: `KitSettings.darkOverride` (0/1, -1 = follow) and the
environment variable `TESSERA_KIT_DARK=0|1`. Reduce motion clamps every `KitSpring` to critical
damping (no overshoot, never a jump); sliding presentations (push, sheet, action sheet) cross-fade in
place and alerts/menus do not scale. Tests that want no animation at all set
`TESSERA_INSTANT_ANIMATIONS=1` or `KitSettings.instantAnimations = true`: springs jump and
`KitMotion` durations are 0. In screenshot mode (`TESSERA_APP_SHOT`) `shell.conf` is ignored unless
`TESSERA_KIT_FOLLOW_SHELL=1`; ctest runs use `XDG_CONFIG_HOME=<build>/test-config`.

## Typography, colour, shape (foundations spec)

* Text size: `display.textSize` 0..11 from settings.json (3 = default; 7..11 need
  `accessibility.largerText`, else clamp to 6). `KitTheme.largeTitle` ... `caption2` (plus
  `*Regular` for the emphasized titles) are fonts from the 12 x 11 table; `KitTheme.leading.<style>`,
  `textStyle(name, {emphasized, tight, loose, maxStep, tabular})`, `scaled(value, style)`,
  `isAccessibilitySize` (step >= 7). Bar buttons cap at step 6 (`chromeMaxStep`), the tab bar label
  and badge are fixed (`KitTheme.fixed`). Bold Text raises every weight one step (`KitTheme.weight(w)`).
  Tracking follows the Inter curve for the final size (`KitTheme.tracking(size)`).
* Colour: labels, fills, backgrounds (`bg(name, elevated)`), separators, palette `red` ... `brown`,
  `gray` ... `gray6`, all with dark and Increase Contrast variants. `accentForeground` /
  `foregroundOn(color)` for text on tinted fills. `dim.modal` behind alerts and sheets.
* Reduce transparency: `Backdrop` and bars draw opaque `chromeFill`.
* Blur quality (`display.blurQuality`, read by `KitSettings.blurQuality`, exposed as `KitTheme.blurQuality` /
  `blurEfficient`): `KitMaterial` and `Backdrop` blur a `ShaderEffectSource` capture of `source`. Both
  qualities capture live (a live layer only re-renders when its source changes, so an open alert / popover /
  menu costs 0 frames/s while nothing moves behind it; there are no refresh timers).
  `"full"` captures at device resolution, `blurMax: 48` (the original behaviour).
  `"efficient"` (default) captures at `KitTheme.blurTextureScale` (0.5) texels per point (`textureSize`)
  and runs the blur passes on a small proxy item: the capture, the rounded mask and the `MultiEffect`
  live on an item `blurScale = KitTheme.blurProxyScale(Screen.devicePixelRatio)` (`min(1, 1/dpr)`: 0.36 on
  the phone, 0.5 at dpr 2) times the panel's size, drawn with `scale: 1 / blurScale`, because MultiEffect
  sizes its blur levels from the item size, so this (not just the capture) makes the passes cheap: the first
  level has 1 texel per point (7x fewer texels than full on the phone). `blurMax = KitTheme.blurProxyMax(k)`
  (`64 k`; 48 without a proxy) was swept against full on `screens/scenes/Blur.qml` and the context menu: the
  result matches full (RMSE 0.004-0.013 at dpr 1, 2, 2.75; `screens/blur-{full,efficient}-{scene,menu,alert}.png`).
  Going below 1 texel per point makes MultiEffect leave a ghosted, readable copy of text behind the blur
  whatever blurMax is, so that is the floor. The mask layer is rendered at device resolution (a tiny mask
  gave jagged corners). Reduce Transparency wins over both (solid colour, no capture). The effective values
  are readable on the items (`efficient`, `captureLive`, `captureTextureSize`, `blurScale`, `blurMax`,
  `captureItem`, `proxyItem`). `KitMaterial._area` (the panel rectangle in source coordinates) must use its
  dependencies in the expression: with a bare `void syncKey;` it went stale and an Alert's blur sampled outside
  the window (no blur behind alerts). `KitLoupe` (magnifier) and the `ContextMenu` source preview are live
  copies, not blurs, and stay live. `KitButton` glass has no `source`, so it never captures.
  `screens/scenes/Blur.qml` (moving content behind) and `BlurIdle.qml` (nothing moves: frames/s must be 0) are
  the measurement scenes.
* Shape: `KitTheme.radius.*` (`groupedCard`, `alert`, `menu`, `button`, `iconTile`, `capsule(h)`,
  `concentric(outer, inset, fallback)`), `hairline` (one device pixel), `safeTop` / `safeBottom` (the window's safe-area insets: 0 / 34 in a plain window, the
  shell's under Tessera, e.g. 41 / 32 units on the FP4; bottom 0 while the keyboard is up).
  ctest `kit.no_literal_radius` rejects numeric `radius:` / `font.pixelSize:` / `Font.<Weight>` in qml/.
* Rows and alerts stack at accessibility sizes (value under the title, alert buttons vertical).
* Screenshots with other settings: `TESSERA_KIT_SETTINGS='{"display":{"textSize":9},"accessibility":{"largerText":true}}'`
  (same shape as settings.json; also `reduceMotion`, `dark`).

## Haptics

`KitHaptics` talks to feedbackd (`org.sigxcpu.Feedback`: `Haptic.Vibrate` patterns, falling back to
`TriggerFeedback` theme events). With `TESSERA_MOCK=1`, in screenshot mode, or without a session bus
nothing is sent; `lastEvent` / `eventCount` record what would have happened (tests assert on them).
Rate limits (motion spec): a selection tick within 35 ms of any haptic is dropped, an impact of the
same style within 50 ms is dropped, notifications always play. Presentations (sheet, alert, action
sheet, back swipe) play no haptic; `impact("long-press")` = medium.

## Adding a component

Create `qml/Name.qml` (file name = type name, CMake globs it), use `KitTheme`/`KitMotion`/`KitSpring`,
give anything tests must find an `objectName`, add behaviour tests to a `tests/tst_kit*.qml`, add it
to the gallery and this table. Icons: add a path (24 x 24 grid, stroke 2) to `qml/KitIcons.js`.

**Never redeclare a member of the base type** (`property bool enabled`, `property var palette`,
`function forceActiveFocus()`, `signal clicked` on a MouseArea root, a `Page` subclass redeclaring
`bottomInset`...). The new property shadows the base one: callers' `enabled: false` no longer reaches
Item.enabled, and Qt 6.11+ logs "Member X of the object Y overrides a member of the base object"
(the device run showed disabled Kit buttons still taking taps). Drive disabled visuals from
Item.enabled (`opacity: enabled ? 1 : 0.4`; it is false under a disabled parent too). Inputs that
forward focus are `FocusScope`s with the editor as `focus: true` child, so Item's own
`forceActiveFocus()` reaches the editor.

ctest **`kit.no_member_overrides`** runs `build/bin/tessera-qml-overrides` on `Tessera.Kit`: it
creates one instance of every type in the qmldir and fails on any QML level of a metaobject that
redeclares a base member (plus Qt's own "overrides a member" log lines on Qt 6.11+, so the check is
the same on the desktop Qt and the phone). **`apps.no_member_overrides`** runs it on every
`TesseraApp.*` module; findings not fixed yet are listed in `tests/member-overrides-allow.txt` and
reported as "known" (drop the line once fixed; the test prints lines that no longer match). An app
can also register it for itself:

```cmake
add_test(NAME app.<name>.overrides COMMAND tessera-qml-overrides --import ${TESSERA_QML_DIR} TesseraApp.<Name>)
```

## Open gaps

* Search placements (stacked / toolbar search, `SearchConfig`), section index, scroll indicators, tab bar minimize-on-scroll and accessory are not built yet (docs/specs/kit-nav.md K-P1-5, K-P1-6, K-P1-8, K-P2-*).
* Keyboard: no keyboard-aware inset helper yet (the compositor shrinks the window, fields stay visible).
* Navigation bar is a translucent solid, not blurred (blur per frame is costly on the phone GPU).
* Haptic patterns are copied from the shell's tuning and untested on a real device.
* Text editing controls (multi-line editor) are not built; menu element sizes "medium" / "small"
  (tile rows) are not built.
* Qt Test is linked into every app binary for the screenshot mode.
