# Tessera.Widgets (widgets)

Widget frame (sizes small/medium/large, material backed) and built-in widgets.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/widgets/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/widgets.md` (requests for changes in core, the shell or other modules)

Shell slot: none; used by HomeScreen and later the Today view.

## Public QML API (`import Tessera.Widgets`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **WidgetFrame**
  - `size: string` small | medium | large
  - `backdrop: Item` (default Backdrops.wallpaper)
  - `cell: real` (readonly)
- **ClockWidget**
  - child objectName `widgetTime`
- **BatteryWidget**
- **WeatherWidget**
- **CalendarWidget**

## ShellState

Reads: darkMode; Services: Battery, Bluetooth

Writes: - (read only)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Sizes match the home grid (tests exist)
- Weather uses mock data in TESSERA_MOCK; real data source optional (no network in tests)
- Screens: `widgets-small.png`, `widgets-medium.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L widgets` passes with no QML warnings
- Existing tests in `modules/widgets/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/widgets/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Rings for battery levels of devices
- [ ] Calendar with next event
- [ ] Analog/digital clock
- [ ] Stack (swipe between widgets) later

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L widgets --output-on-failure
build/bin/tessera-shot --component Tessera.Widgets/ClockWidget --props '{"size":"small"}' --implicit --out modules/widgets/screens/widgets-small.png
build/bin/tessera-shot --component Tessera.Widgets/WeatherWidget --props '{"size":"medium"}' --implicit --out modules/widgets/screens/widgets-medium.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
