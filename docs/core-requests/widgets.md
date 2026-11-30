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
- Proposed API: none; homescreen can check `WidgetStack.dragging`.
- Workaround meanwhile: none.
