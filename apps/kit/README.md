# Tessera.Kit

QML toolkit for Tessera apps: original, inspired by the reference phone UI (large titles,
inset grouped lists, springs, sheets). Import with `import Tessera.Kit`. It is a QML module
(`build/qml/Tessera/Kit`, lib `tessera_kit`) plus the app runner (`tessera_apprunner`). It does
**not** link `tessera_core`: tokens are copied (see "Tokens") and a ctest keeps them identical.

Owner: kit team. App agents only use it (APPS-AGENTS.md); requests go to `docs/core-requests/kit-<app>.md`.

## Layout

```
src/kitspring.*     KitSpring      damped spring with finger-velocity hand-off (C++)
src/kitsettings.*   KitSettings    dark / reduceMotion from the shell's shell.conf, live (C++ singleton)
src/kithaptics.*    KitHaptics     feedbackd over D-Bus, no-op + recorded in mock (C++ singleton)
src/kitgesture.*    KitGesture     attached claimsHorizontal + claimsAt() for the content back swipe (C++)
runner/apprunner.*  tessera::runApp   QGuiApplication + engine + the screenshot mode (see apps/README.md)
qml/                the components below, KitTheme/KitMotion singletons, KitIcons.js
screens/            Kit screenshots (make-screens.sh, scenes/*.qml loaded via TESSERA_APP_SHOT_QML)
tests/              tst_kitcontrols / tst_kitnavigation / tst_kitlists / tst_kittabs / tst_kitoverlays (QML), tst_kitsettings (C++),
                    check-tokens.sh (ctest kit.token_sync)
```

## Components

| Component | Purpose / main API |
|-----------|--------------------|
| `AppWindow` | Root of `Main.qml`. 393 x 807 default, themed background, children go into `contentRoot`. |
| `NavigationStack` | `initialItem` (Component), `push(componentOrUrl, props)`, `pop()`, `popTo(page)`, `popToRoot()`, `depth`, `pages`, `currentPage`, `progress` (1 = settled), `busy`, `backGesture`, `contentBackGesture`, `transitionProgress(p)`. Pages slide in from the right, the page below moves back at 30% and dims; bar items cross-fade with `p`. Interruptible: back taps during a pop go one level further, push during a pop completes it, pop during a push reverses with the spring velocity, the edge strip grabs a pop in flight. **Back swipe** from the left edge (20 pt) or anywhere on the content when nothing under the finger claims horizontal drags (`KitGesture`); release velocity goes to the spring. Ignores a double tap that pushes the same page twice. |
| `Page` | `title`, `subtitle`, `largeTitle` (true), `largeSubtitle`, `titleColor`, `titleContent`, `backTitle`, `backButtonStyle` ("minimal" chevron circle / "titled"), `backGesture`, `edgeEffect` ("soft"/"hard"/"none"), `leading` / `trailing` (bar items, grouped on floating `KitSurface`s), `toolbar` (bottom toolbar items), `hidesTabBar`, `bottomInset`, `flickable` (auto-detected), `stack`, `headerHeight`, `collapse`, `scrollOffset`, `inlineTitleShown`, `edgeEffectOpacity`, `scrollToTop(animated)`. The large title moves 1:1 with the content (grows slightly when pulled), the inline title appears with hysteresis past 40 pt, the edge effect fades in over 12 pt. Back button long press opens a menu of the pages below. |
| `NavButton` | Bar button: `text`, `iconName`, `bold`, `destructive`, `prominent` (tinted capsule), `accessibleName`, `onClicked`. In a bar or toolbar it draws label-coloured on a `KitSurface`; consecutive icon-only buttons share one capsule. |
| `GroupedList` / `InsetGroupedList` | Flickable of `ListSection`s. Inset = rounded cards. `topPadding`, `bottomPadding` (home indicator aware). Short, static lists. |
| `GroupedListView` | Virtualized `ListView` with `model`, `sectionProperty`, `rowDelegate: Component { ListRow { required property var model; required property int index; ... } }`. Draws inset cards, section headers and sets `isFirst`/`isLast` per section. Section footers are not supported (ListView has no section footer). |
| `ListSection` | `header`, `footer`; children are rows (or any Item). Marks `isFirst`/`isLast` so separators and corners are right; hide rows with `visible: false`. |
| `ListRow` | `title`, `subtitle` (detail line), `value`, `chevron`, `showSwitch` + `checked` + `onToggled(on)`, `checkmark`, `iconName` + `iconColor` (colour tile), `destructive`, `enabled`, `onClicked`, `onLongPressed(x, y)`, `trailingContent` (default property). |
| `SwipeActions` | Wraps a row: `actions` / `trailingActions` and `leadingActions: [{name, text, icon, color, style: "destructive", confirm}]`, `fullSwipe`, `leadingFullSwipe`, `onTriggered(name)`; `actions[0]` is the edge-most button and expands over the others on a long swipe (light impact at the threshold). One open row at a time; tapping it, tapping elsewhere or scrolling closes it. Destructive actions slide the row off and collapse it. `open(side)`, `close()`, `trigger(name)`, `revealed`, `opened`, `openSide`. |
| `PullToRefresh` | `flickable`, `refreshing`, `threshold` (80), `hold`, `progress`, `onRefresh`. Fires once during the drag at the threshold (light impact), holds the content 60 pt open while `refreshing` (also when set from code), closes after the spinner fades. |
| `Toggle` | `checked`, `onToggled`; tap or drag the knob. |
| `SegmentedControl` | `model: ["A", "B"]`, `currentIndex`, `onActivated(i)`; segments named `segment<i>`. |
| `Slider` | `from`, `to`, `value`, `stepSize` (haptic ticks when > 0), `onMoved`. |
| `Stepper` | `from`, `to`, `value`, `step`, `onValueModified`. |
| `SearchField` | `text`, `placeholder`, `active`, `onTextEdited(t)`, `onAccepted`, `onCancelled`; Cancel slides in while active. |
| `TabBar` | `model: [{title, icon, iconPath, badge (-1 = dot), tint}]`, `currentIndex`, `floating` (capsule look with a selection platter; default is the classic strip with the home-indicator inset), `onSelected(i)` (also on reselect), `highlightedIndex`, `dragging`. Tap selects on release (no haptic); press and drag moves the selection with a tick per item. Items `tab<i>`, platter `selectionPlate`. |
| `TabView` / `Tab` | `Tab { title; icon; iconPath; badge; tint; page: Component }` or `Tab { NavigationStack {...} }`; `currentIndex`, `currentStack`, `preload`, `tabBar`, `barInset`, `select(i)`, `onSelected(i)`, `onReselected(i)`. One stack per tab, created on first selection and kept alive (instant switch); reselect pops to root / scrolls to top; `hidesTabBar` pages slide the floating bar out with the push progress. Max 5 tabs. |
| `KitSurface`, `BarSpacer` | Floating circle/capsule behind bar, toolbar and tab items (`prominent`, `tint`, `pressed`, `fill`); `BarSpacer { flexible }` breaks bar groups / splits the toolbar. |
| `KitGesture` | Attached `KitGesture.claimsHorizontal: true` keeps the content back swipe off an item (Kit sliders, toggles, segmented controls, steppers, swipe rows and horizontal flickables claim automatically). |
| `Sheet` | `present("medium"\|"large")`, `dismiss()`, `detents`, `title`, `leading` / `trailing` (header slot items, e.g. `NavButton`), `onDismissed`; drag the header between detents or down to dismiss; dim tap dismisses. Content = children. Stays on its detent when the window resizes. |
| `ActionSheet` | `title`, `message`, `actions: [{text, destructive}]`, `present()`, `onTriggered(i)`, `onCancelled`. |
| `Alert` | `title`, `message`, `actions: [{text, destructive, bold}]` (2 side by side, more stacked), `present()`, `onTriggered(i)`. |
| `ContextMenu` | `items: [{text, icon, destructive}]`, `popupAt(x, y, rows?)` / `popupFrom(item, x, y, rows?)` (use from `onLongPressed`; `rows` replaces `items` for that popup), `backdropSource` (defaults to the window content), `onTriggered(i)`. Blur needs the GL renderer; software shows a dim. |
| `EmptyState` | `iconName`, `iconStyle` ("plain"/"platter"), `tint`, `title`, `message`, `actionText`, `secondaryActionText`, `kind` ("search" with `query`, "loading", "error"), `onAction`, `onSecondaryAction`. Fades in when shown again. |
| `Avatar` | `name` (initials + stable colour), `source`, `size`. |
| `Badge` | `count` (99+), `dot`, `showZero`, `tint`. |
| `KitButton` | `text`, `iconName`, `style: "filled"\|"tinted"\|"plain"`, `destructive`, `compact`. |
| `KitText`, `KitIcon`, `Spinner`, `Backdrop` | Text with the default style; 36 original line icons (`KitIcons.js`; unknown names fall back to "info"); activity indicator; blur + tint over a source item. |
| `KitTheme`, `KitMotion` | tokens and spring presets (singletons). |
| `KitSpring`, `KitSpringBehavior` | gesture springs (`snapTo` while dragging, `animateTo(target, velocity?)` on release) and a `Behavior`-style spring. |
| `KitSettings`, `KitHaptics` | `dark`, `reduceMotion`, `darkOverride`; `selection()`, `impact(style)`, `notification(type)`. |

The gallery (`apps/kitgallery`) shows every one of them; its screenshots are in
`apps/kitgallery/screens/`.

## Tokens: shared with Tessera.Core without linking it

`KitTheme.qml` / `KitMotion.qml` contain a block between `@shared-tokens begin <file>` and
`@shared-tokens end` markers: verbatim lines of `modules/core/qml/Theme.qml` (colours incl. the
accent palette, Inter type ramp, radii, spacing) and `Motion.qml` (spring presets). ctest
**`kit.token_sync`** (`tests/check-tokens.sh`) fails if any of those lines no longer exists
verbatim and in order in the core file, or if the core file has a property line inside that span
that the Kit block lacks. When core changes a token: copy the new line into the Kit block. Kit-only
metrics (nav bar height, row height, safe inset, ...) live outside the block.

## Overlays

`Sheet`, `ActionSheet`, `Alert` and `ContextMenu` derive from `Overlay`. Declare them inside the
Page that opens them: on `present()` they reparent into `AppWindow.overlay` (z above the content
layer, so they cover the nav bar and tab bar) and fill it; the QObject parent is unchanged, so
they are destroyed with their page. Outside an `AppWindow` (unit tests in a plain Item) they stay
where declared. `hosted: false` opts out.

## Light / dark, reduce motion

`KitSettings` reads `$XDG_CONFIG_HOME/tessera/shell.conf` (`darkMode`, `reduceMotion`; the file the
shell persists its preferences to) and watches it, so every running app flips when the user toggles
dark mode in Control Center. Overrides: `KitSettings.darkOverride` (0/1, -1 = follow) and the
environment variable `TESSERA_KIT_DARK=0|1`. `KitMotion.reduced` collapses durations. `KitSpring.animateTo()` jumps straight to the target and
`KitSpringBehavior` becomes very stiff when reduce motion is on, so components need no
branches of their own. In screenshot mode (`TESSERA_APP_SHOT`) `shell.conf` is ignored unless
`TESSERA_KIT_FOLLOW_SHELL=1`; ctest runs use `XDG_CONFIG_HOME=<build>/test-config`.

## Haptics

`KitHaptics` talks to feedbackd (`org.sigxcpu.Feedback`: `Haptic.Vibrate` patterns, falling back to
`TriggerFeedback` theme events). With `TESSERA_MOCK=1`, in screenshot mode, or without a session bus
nothing is sent; `lastEvent` / `eventCount` record what would have happened (tests assert on them).

## Adding a component

Create `qml/Name.qml` (file name = type name, CMake globs it), use `KitTheme`/`KitMotion`/`KitSpring`,
give anything tests must find an `objectName`, add behaviour tests to a `tests/tst_kit*.qml`, add it
to the gallery and this table. Icons: add a path (24 x 24 grid, stroke 2) to `qml/KitIcons.js`.

## Open gaps

* Search placements (stacked / toolbar search, `SearchConfig`), section index, scroll indicators, tab bar minimize-on-scroll and accessory are not built yet (docs/specs/kit-nav.md K-P1-5, K-P1-6, K-P1-8, K-P2-*).
* Keyboard: no keyboard-aware inset helper yet (the compositor shrinks the window, fields stay visible).
* Navigation bar is a translucent solid, not blurred (blur per frame is costly on the phone GPU).
* `Sheet` drags by its header only; no scroll-to-drag hand-off for scrolling sheet content (it
  would fight the content's own Flickable; the grabber and title strip is the drag area).
* Haptic patterns are copied from the shell's tuning and untested on a real device.
* Text editing controls (multi-line editor, date/time pickers, menus anchored to bar buttons) are not built.
* Qt Test is linked into every app binary for the screenshot mode.
