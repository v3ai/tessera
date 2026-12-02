## Bluetooth device battery level
- Status: open
- Need: `Bluetooth.devices` entries gain `battery` (0..1, -1 unknown) from BlueZ `org.bluez.Battery1`, and mock devices should be connected with levels.
- Why: BatteryWidget rings for accessories. It already reads `device.battery` when present.
- Proposed API: `{name, address, type, paired, connected, battery}`
- Workaround meanwhile: under TESSERA_MOCK BatteryWidget shows sample accessories (Earbuds, Watch, Keyboard).

## Home screen vertical drag vs. WidgetStack
- Status: open
- Need: homescreen should place widgets so that a vertical DragHandler on a WidgetStack wins over pull-down-for-search when the drag starts on the stack.
- Why: swiping a stack must not open search.
- Proposed API: `WidgetStack.gestureActive` (true while a stack swipe is in progress). The stack's vertical DragHandler uses `grabPermissions: PointerHandler.CanTakeOverFromAnything`, so it wins once the drag starts on it. Homescreen must NOT give its pull-down handler `CanTakeOverFromAnything`, and should bind that handler's `enabled` to `!stack.gestureActive` (or leave the default permissions).
- Also: set `smartRotate: true` on home-screen stacks to rotate by time of day when untouched; `pageTapped(widgetId)` fires on tap.
- Workaround meanwhile: none.

## Core status (core/requests wave)

- Bluetooth device battery level: **declined for core** (services).
- Home screen vertical drag vs. WidgetStack: **no core change** (homescreen/widgets agree on `WidgetStack.gestureActive`).
- Shared cell/gap: `Theme.grid.cellGap` and `Theme.grid.cellWidth` exist now (see homescreen.md).

## Grid frame sizes (CORE-1)
- Status: open
- Need: `Theme.grid.columnPitch` (90), `rowPitch` (98), `widgetOverhang` (4) and `Theme.grid.widgetSize(size)`
  (small 158 x 158, medium 338 x 158, large 338 x 354 on the 393 pt profile), with `Theme.iconSize.app` = 60.
- Why: widget frames must line up with the icon edges of the home grid (spec 2.2, W-2). Today
  `Theme.grid.cellWidth` gives 2 x 2 tiles of 170 pt and square large tiles.
- Workaround meanwhile: `WidgetCatalog.iconSize/columnPitch/rowPitch/overhang` and `WidgetCatalog.frameSize(size)`
  hold the values locally; `WidgetFrame` sizes itself from `frameSize`. Switch to the Theme tokens when they land.

## SpringValue `running` changes inside the animation tick
- Status: open (note for core)
- What: `SpringValue.running` flips to false from inside the ticker's `updateCurrentTime`. A QML `Timer`
  (internally a paused animation) started from a handler of that change makes Qt print
  `QUnifiedTimer::stopAnimationDriver: driver is not running` in tests (fails the QWARN regex).
- Workaround: WidgetStack's 1 s indicator linger is a `NumberAnimation` instead of a `Timer`.
- Proposed: emit `runningChanged`/`settled` queued (or after the tick), so handlers can start timers.

## WidgetFrame layer removed (paging performance)
- Status: done on `fix/homescreen-paging-perf` (no core change needed)
- What: WidgetFrame wrapped its Material in a `layer.enabled` + MultiEffect mask. Material already masks itself to the
  same continuous-corner outline, so the layer only cost an extra full-tile offscreen pass on every frame a widget moved
  (Home Screen page swipes). The tile is now the Material alone (`objectName: "widgetMaterial"`).
