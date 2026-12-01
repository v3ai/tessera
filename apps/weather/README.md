# Weather

Forecasts for the places you care about. Full-bleed animated sky that follows the condition and
the time of day at each place, big current temperature, hourly strip, ten-day forecast with
temperature range bars, detail tiles, a places list with city search, and swipe between places.

Data comes from [Open-Meteo](https://open-meteo.com) (no key, CC BY 4.0; the app shows the
attribution). With `TESSERA_MOCK=1` (and in every test and screenshot) a deterministic mock provider
is used: no network, a pinned clock (2026-11-30 14:00 UTC), four demo places with very different
skies (sunny afternoon, snow, thunderstorm at night, rain at dusk).

## Using it

* Swipe left / right (or tap a dot) to change place. The bottom-right button opens **Places**.
* Scroll: the big temperature collapses into a pinned header (city, temperature, condition).
  Pull down at the top to refresh.
* Places: tap a card to show it, swipe it left to remove, long press for "Move to top" / "Remove".
  Type in the search field to find a city (Open-Meteo geocoding) and tap the result to add it.
  The **Units** row switches metric (C, km/h, mm, km, hPa) and imperial (F, mph, in, mi, inHg).
  Default unit rule: on first run (no saved choice) a real device follows the system locale
  (imperial only for the US measurement system, metric otherwise); with TESSERA_MOCK=1 and no
  data dir it is always metric so screenshots and tests are deterministic. A saved choice wins.
* Offline: the last forecast stays on screen with a "Can't refresh" notice; a place without any
  saved forecast shows the error and "Try again".

## Structure

```
src/weathercodes.*     WMO code -> condition kind + text, compass names
src/weatherparser.*    Open-Meteo JSON -> plain maps (forecast, geocoding); "wall clock ms" time model
src/weatherprovider.*  WeatherProvider interface, MockProvider (same JSON shape, through the parser),
                       OpenMeteoProvider (QNetworkAccessManager, 15 s timeout, friendly errors)
src/weatherstore.*     WeatherStore (QML_ELEMENT): places, forecasts, loading/errors, units, search,
                       persistence and the on-disk forecast cache
qml/Main.qml           AppWindow + NavigationStack
qml/HomeView.qml       pager of LocationViews, page dots, places button, empty state
qml/LocationView.qml   one place: sky, hero, cards, pinned header, pull to refresh, error state
qml/SkyBackground.qml  gradient + sun/moon + stars + clouds + rain + snow + fog + lightning
qml/HourlyCard / DailyCard / DetailTiles / RangeBar / GlassCard / WeatherIcon / CloudShape
qml/LocationsPage.qml  places list, search, units; LocationCard.qml one place's card
qml/Sky.js             palettes (condition x daylight), temperature colour ramp
qml/Format.js          units, times, summaries, hourly strip, daylight (pure functions)
```

### Data model

Times are "local wall clock milliseconds": the place's date and time read as UTC, so QML formats them
with `getUTC*()` and needs no time zone database. `fetchedAt` is real UTC ms; the place's "now" is
`nowLocal + (now - fetchedAt)`, so a cached forecast keeps a correct clock and a correct sky.

Files (the app id is the directory name; `QStandardPaths` app directories):

* `$XDG_DATA_HOME/org.tessera.Weather/locations.json` - `{version, imperial, locations:[{id,name,region,country,lat,lon}]}`
* `$XDG_CACHE_HOME/org.tessera.Weather/forecast-<lat>_<lon>.json` - the parsed forecast.
  Fresh for 10 minutes (no request on launch / page change), always shown first when older.

With `TESSERA_MOCK=1` nothing is read or written.

## Tests

| ctest | what |
|-------|------|
| `app.weather.tst_weatherdata` (C++) | condition codes, compass, forecast fixture parsing (nulls, wall clock, UV/visibility of the current hour), garbage input, geocoding, URLs, every mock city through the parser and the pinned clock, store: add / duplicate / move / remove / persist, units persisted, forecast cache reload, staleness, failures keep the saved forecast, outdated search answers ignored, removal while loading |
| `app.weather.tst_weather` (QML) | unit / time formatting, sky palette (dusk glow, dimming, fallback), places and conditions, swipe between places (and the ends), page dots, night / storm / dusk skies, hourly strip with sunset, ten-day rows and range bars, detail tiles and wind needle, header collapse, places list, selecting a place, units everywhere, search and add (Sydney at night), no results, already saved, swipe to remove, long press menu (move to top / remove), empty state |
| `app.weather.shot` | starts the app headless, fails on any QML warning |

## Known gaps / TODO

* No "My location" page (needs a shell location service, see `docs/core-requests/kit-weather.md`).
* The sky is plain items, not shaders (the build has no `.qsb` support for apps, and the software
  renderer used by tests cannot run `ShaderEffect`). Particle counts are small (<= 90 drops, 54
  flakes) and every clock stops when the page is off screen; not profiled on the Fairphone 4 yet.
* Programmatic page changes (dot tap, picking a place) use the ListView highlight animation, not a Kit spring.
* No notifications for severe weather, no radar / maps, no hourly precipitation chart.
* Open-Meteo has no alerts; the 10-day list shows what the API returns (up to 10 days).
* `KitIcon` shapes ignore ancestor clipping on the software renderer (a half visible hourly glyph
  paints past its card in headless screenshots only).
