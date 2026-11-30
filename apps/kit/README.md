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
| `NavButton` | Bar button: `text`, `iconName`, `bold`, `destructive`, `onClicked`. |
| `GroupedList` / `InsetGroupedList` | Flickable of `ListSection`s. Inset = rounded cards. `topPadding`, `bottomPadding` (home indicator aware). |
| `ListSection` | `header`, `footer`; children are rows (or any Item). Marks `isFirst`/`isLast` so separators and corners are right; hide rows with `visible: false`. |
| `ListRow` | `title`, `subtitle` (detail line), `value`, `chevron`, `showSwitch` + `checked` + `onToggled(on)`, `checkmark`, `iconName` + `iconColor` (colour tile), `destructive`, `enabled`, `onClicked`, `onLongPressed(x, y)`, `trailingContent` (default property). |
| `SwipeActions` | Wraps a row: `actions: [{name, text, color}]`, `onTriggered(name)`; reveal by dragging left, long swipe runs the first action; `open()`, `close()`, `trigger(name)`. |
| `PullToRefresh` | `flickable`, `refreshing`, `onRefresh`; spinner follows the pull, haptic tick. |
| `Toggle` | `checked`, `onToggled`; tap or drag the knob. |
| `SegmentedControl` | `model: ["A", "B"]`, `currentIndex`, `onActivated(i)`; segments named `segment<i>`. |
| `Slider` | `from`, `to`, `value`, `stepSize` (haptic ticks when > 0), `onMoved`. |
| `Stepper` | `from`, `to`, `value`, `step`, `onValueModified`. |
| `SearchField` | `text`, `placeholder`, `active`, `onTextEdited(t)`, `onAccepted`, `onCancelled`; Cancel slides in while active. |
| `TabBar` | `model: [{title, icon, badge}]`, `currentIndex`, `onSelected(i)`; includes the home-indicator inset. |
| `Sheet` | `present("medium"\|"large")`, `dismiss()`, `detents`, `title`, `onDismissed`; drag the header between detents or down to dismiss; dim tap dismisses. Content = children. |
| `ActionSheet` | `title`, `message`, `actions: [{text, destructive}]`, `present()`, `onTriggered(i)`, `onCancelled`. |
| `Alert` | `title`, `message`, `actions: [{text, destructive, bold}]` (2 side by side, more stacked), `present()`, `onTriggered(i)`. |
| `ContextMenu` | `items: [{text, icon, destructive}]`, `popupAt(x, y)` / `popupFrom(item, x, y)` (use from `onLongPressed`), `backdropSource` (sibling item to blur), `onTriggered(i)`. Blur needs the GL renderer; software shows a dim. |
| `EmptyState` | `iconName`, `title`, `message`, `actionText`, `onAction`. |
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
verbatim in the core file. When core changes a token: copy the new line into the Kit block. Kit-only
metrics (nav bar height, row height, safe inset, ...) live outside the block.

## Light / dark, reduce motion

`KitSettings` reads `$XDG_CONFIG_HOME/tessera/shell.conf` (`darkMode`, `reduceMotion`; the file the
shell persists its preferences to) and watches it, so every running app flips when the user toggles
dark mode in Control Center. Overrides: `KitSettings.darkOverride` (0/1, -1 = follow) and the
environment variable `TESSERA_KIT_DARK=0|1`. `KitMotion.reduced` collapses durations; components
snap instead of springing.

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
* `Sheet` drags by its header only; no scroll-to-drag hand-off for scrolling sheet content.
* Haptic patterns are copied from the shell's tuning and untested on a real device.
* Text editing controls (multi-line editor, date/time pickers, menus anchored to bar buttons) are not built.
* Qt Test is linked into every app binary for the screenshot mode.
