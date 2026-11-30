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
