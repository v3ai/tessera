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
runner/apprunner.*  tessera::runApp   QGuiApplication + engine + the screenshot mode (see apps/README.md)
qml/                the components below, KitTheme/KitMotion singletons, KitIcons.js
tests/              tst_kitcontrols / tst_kitnavigation / tst_kitoverlays (QML), tst_kitsettings (C++),
                    check-tokens.sh (ctest kit.token_sync)
```

## Components

| Component | Purpose / main API |
|-----------|--------------------|
| `AppWindow` | Root of `Main.qml`. 393 x 807 default, themed background, children go into `contentRoot`. |
| `NavigationStack` | `initialItem` (Component), `push(componentOrUrl, props)`, `pop()`, `popToRoot()`, `depth`, `currentPage`, `progress` (1 = settled), `busy`, `backGesture`. Pages slide in from the right, the page below moves back at 30% and dims; **edge swipe back** (left 22 pt) follows the finger and hands the release velocity to a spring. |
| `Page` | `title`, `largeTitle` (true), `backTitle`, `leading` / `trailing` (bar buttons), `flickable` (auto-detected), `stack`, `headerHeight`, `collapse` (0..1), `scrollOffset`, `scrollToTop()`. Large title collapses into the inline title while its Flickable scrolls, stretches when pulled down. |
| `NavButton` | Bar button: `text`, `iconName`, `bold`, `destructive`, `onClicked`, `menu` (a `Menu`: tap opens it; press-and-drag or a 0.3 s hold opens it for scrubbing). |
| `GroupedList` / `InsetGroupedList` | Flickable of `ListSection`s. Inset = rounded cards. `topPadding`, `bottomPadding` (home indicator aware). Short, static lists. |
| `GroupedListView` | Virtualized `ListView` with `model`, `sectionProperty`, `rowDelegate: Component { ListRow { required property var model; required property int index; ... } }`. Draws inset cards, section headers and sets `isFirst`/`isLast` per section. Section footers are not supported (ListView has no section footer). |
| `ListSection` | `header`, `footer`; children are rows (or any Item). Marks `isFirst`/`isLast` so separators and corners are right; hide rows with `visible: false`. |
| `ListRow` | `title`, `subtitle` (detail line), `value`, `chevron`, `showSwitch` + `checked` + `onToggled(on)`, `checkmark`, `iconName` + `iconColor` (colour tile), `destructive`, `enabled`, `onClicked`, `onLongPressed(x, y)`, `trailingContent` (default property), `contextMenu` (+ `contextMenuItems`): a hold squeezes the row and opens that `ContextMenu` with a lifted preview; sliding onto a row and lifting chooses it. Moving 10 pt cancels the hold. |
| `SwipeActions` | Wraps a row: `actions: [{name, text, color}]`, `onTriggered(name)`; reveal by dragging left, long swipe runs the first action; `open()`, `close()`, `trigger(name)`. |
| `PullToRefresh` | `flickable`, `refreshing`, `onRefresh`; spinner follows the pull, haptic tick. |
| `Toggle` | 64 x 28 switch: `checked`, `onToggled` (only on user changes, light impact), `tint`, `classic` (51 x 31; follows `KitTheme.classicSwitch`). Tap flips on release; drag the lens knob, release projects; vertical moves go to the list. Knob `toggleKnob`. |
| `SegmentedControl` | `model: ["A", "B"]`, `currentIndex`, `onActivated(i)`; segments named `segment<i>`. |
| `Slider` | `from`, `to`, `value`, `stepSize` (ticks + haptic), `ticks`, `neutralValue`, `minIcon` / `maxIcon`, `momentum`, `jumpToTap` (default true for existing callers), `onMoved`. Capsule lens thumb, relative drag, end squash. |
| `Stepper` | `from`, `to`, `value`, `step` (reals allowed), `onValueModified`; hold to repeat. |
| `SearchField` | `text`, `placeholder`, `active`, `onTextEdited(t)`, `onAccepted`, `onCancelled`; Cancel slides in while active. |
| `TabBar` | `model: [{title, icon, badge}]`, `currentIndex`, `onSelected(i)`; includes the home-indicator inset. |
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
| `EmptyState` | `iconName`, `title`, `message`, `actionText`, `onAction`. |
| `Avatar` | `name` (initials + stable colour), `source`, `size`. |
| `Badge` | `count` (99+), `dot`, `showZero`, `tint`. |
| `KitButton` | `text`, `iconName`, `style` (filled / tinted / gray / plain / glass / prominentGlass), `size` (mini 28 / small 34 / medium 40 / large 50; default keeps the old heights), `role`, `destructive`, `compact`, `cornerStyle`, `busy` + `busyText`, `menu` + `menuOnLongPress`. Press scales to 0.96; 44 pt hit area. |
| `KitText`, `KitIcon`, `Spinner`, `Backdrop` | Text with the default style; 36 original line icons (`KitIcons.js`; unknown names fall back to "info"); 8-spoke stepping activity indicator (`size`, `hidesWhenStopped`); blur + tint over a source item. |
| `KitMaterial`, `KitShadow` | Panel material (blur of `source` + tint on GL, opaque fallback on software); layered soft shadow (`kind: "thumb" \| "panel"`). |
| `KitDragFilter` | C++ drag arbiter for sheets: decides once per gesture (`wants(dx, dy, x, y)`) whether to steal from child Flickables; `translation`, `velocity()`, `onStarted`, `onFinished(v)`. |
| `KitTheme`, `KitMotion` | tokens and spring presets (singletons). |
| `KitSpring`, `KitSpringBehavior` | gesture springs (`snapTo` while dragging, `animateTo(target, velocity?)` on release) and a `Behavior`-style spring. |
| `KitSettings`, `KitHaptics` | `dark`, `reduceMotion`, `darkOverride`, `reduceMotionOverride`; `selection(source?)` (35 ms rate limit per source), `impact(style)`, `notification(type)`. |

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

* Keyboard: no keyboard-aware inset helper yet (the compositor shrinks the window, fields stay visible).
* Navigation bar is a translucent solid, not blurred (blur per frame is costly on the phone GPU).
* No tab page container (`TabBar` only draws the bar; switch pages with a `Loader`/`StackLayout`).
* Haptic patterns are copied from the shell's tuning and untested on a real device.
* Text editing controls (multi-line editor) are not built; menu element sizes "medium" / "small"
  (tile rows) are not built.
* Qt Test is linked into every app binary for the screenshot mode.
