# Tessera.Widgets (widgets)

Widget frame (sizes small/medium/large, material backed) and built-in widgets.

Status: **implemented** - frame, clock, battery, weather, calendar, stack, catalog and gallery.

## Owner scope

The agent owning this module may edit only:

- `modules/widgets/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/widgets.md` (requests for changes in core, the shell or other modules)

Shell slot: none; used by HomeScreen and later the Today view.

## Public QML API (`import Tessera.Widgets`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **WidgetFrame**
  - `size: string` small (2x2 cells) | medium (4x2) | large (4x4)
  - `backdrop: Item` (default Backdrops.wallpaper)
  - `cell: real` (readonly), `framed`, `interactive`, `contentMargin`, `pressed`, `pressScale`, signal `tapped()`
  - continuous-corner outline, spring press-scale; the tap handler is passive so pagers still scroll
- **ClockWidget** `face: auto|analog|digital`, `city`, `utcOffsetMinutes`; child objectName `widgetTime`, `widgetAnalog`
- **BatteryWidget** rings for the phone + connected Bluetooth devices that report `battery` (0..1); sample accessories in mock
- **WeatherWidget** data from `WeatherData` (C++ singleton)
- **CalendarWidget** data from `CalendarStore` (C++ singleton)
- **WidgetStack** `widgetIds`, `currentIndex`, `position`, `goTo/next/previous`; vertical swipe with page dots
- **WidgetCatalog** (singleton) `list() entry(id) sizes(id) cells(size) create(id,size,parent,props) component(id)`
- **WidgetHost** `{ widgetId, size, interactive }` renders a stored placement or a preview
- **WidgetGallery** the "add widget" sheet: `show()/hide()/open`, `addRequested(widgetId, size)`, `dismissed()`
- **WeatherData** `source (mock|cache|open-meteo|none)`, `online` (default false), `useLocation`, `latitude/longitude`, `fahrenheit`, `hourly`, `daily`, `refresh()`
- **CalendarStore** `provider (mock|ics)`, `sources`, `eventsBetween(from, to)`, `loadIcs(text)`, `reload()`

Weather online mode: off by default. Enable with `[weather] online=true` in `~/.config/tessera/widgets.conf` or `TESSERA_WEATHER=open-meteo`. Position comes from GeoClue2 (city accuracy) when `useLocation`, else `latitude/longitude`; only 2-decimal coordinates are sent to Open-Meteo. The last answer is cached in `<dataDir>/widgets/weather.json` and shown until a refresh succeeds. Never active in mock mode. Calendar ics: files/directories in `CalendarStore.sources` (default `<dataDir>/calendars`, plus `$TESSERA_ICS`), DAILY/WEEKLY/MONTHLY/YEARLY rules, COUNT/UNTIL/BYDAY/EXDATE.

## ShellState

Reads: darkMode, lowPowerMode; Services: Battery, Bluetooth

Writes: - (read only)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Sizes match the home grid (tests exist)
- Weather uses mock data in TESSERA_MOCK; real data source optional (no network in tests)
- Screens: `widgets-small.png`, `widgets-medium.png`, plus `<widget>-light/dark.png`, `stack-light.png`, `stack-dark.png`, `stack-mid-dark.png` (mid-drag), `gallery-light/dark.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L widgets` passes with no QML warnings
- Existing tests in `modules/widgets/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/widgets/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Rings for battery levels of devices
- [x] Calendar with next event
- [x] Analog/digital clock
- [x] Stack (swipe between widgets)
- [x] Widget gallery data + sheet for edit mode
- [x] Stack time-of-day rotation (`smartRotate`, `suggestedIndex`); per-event relevance later

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L widgets --output-on-failure
build/bin/tessera-shot --component Tessera.Widgets/ClockWidget --props '{"size":"small"}' --implicit --out modules/widgets/screens/widgets-small.png
build/bin/tessera-shot --component Tessera.Widgets/WeatherWidget --props '{"size":"medium"}' --implicit --out modules/widgets/screens/widgets-medium.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
