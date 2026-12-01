# Weather

Forecasts for the places you care about. Full-bleed animated sky that follows the condition and
the time of day at each place, big current temperature, hourly strip, ten-day forecast with
temperature range bars, detail tiles, a places list with city search, and swipe between places.

Data comes from [Open-Meteo](https://open-meteo.com) (no key, CC BY 4.0; the app shows the
attribution). With `TESSERA_MOCK=1` (and in every test and screenshot) a deterministic mock provider
is used: no network, a pinned clock (2026-11-30 14:00 UTC), four demo places with very different
skies (sunny afternoon, snow, thunderstorm at night, rain at dusk).

## Using it

* Swipe left / right (or tap a dot: the pager springs there) to change place. The bottom-right
  button opens **Places**. The bottom toolbar is a floating bar tinted with the current sky's
  bottom colour (blurred page behind it on GL) with a scroll edge fade above it.
* Scroll: the big temperature collapses over 140 pt into a pinned header ("21°  |  Sunny"). The
  header has no fill, so the sky stays whole behind it; cards **stack** under it instead: each
  card's title row sticks to the header's bottom edge while its body slides up beneath it and is
  clipped there (tiles of one row stick together). Pull down at the top to refresh.
* Tap the hourly card, a day row or a tile: the **detail sheet** opens on that metric and day
  (ten day buttons, a metric menu, a 24 h chart with a scrubber and per-hour accessibility
  elements, a written daily summary). Charts: Conditions (temperature line coloured by the ramp
  with condition glyphs), Precipitation (bars), Wind, UV, Feels Like, Humidity, Visibility,
  Pressure.
* Places ("Weather"): 116 pt cards on each place's sky with a static sun / moon / cloud hint, name,
  local time, condition, temperature and the day's high / low. Tap a card to show it, swipe it left
  to remove, long press for "Move to top" / "Remove". The "..." menu has **Edit List** (cards
  shrink to 64 pt rows with a red remove button and a drag handle; drag to reorder, the others make
  room, a selection tick per slot; Done leaves) and **Celsius / Fahrenheit**.
  Type in the search field to find a city (Open-Meteo geocoding). Tapping a new result opens a
  **preview sheet** with its full page (nothing saved yet): "Cancel" forgets it, "Add" appends the
  place, closes the sheet and the search and flashes the new card. A result that is already saved
  opens its page directly.
  Celsius / Fahrenheit currently switches all units together: metric (C, km/h, mm, km, hPa) or
  imperial (F, mph, in, mi, inHg), until the per-quantity units sheet (W12) exists.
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
qml/GlassCard.qml      card material + sticky header / clipped body (stickY, headerY, visibleBodyHeight)
qml/DetailSheet.qml    detail sheet (day strip, metric menu, chart, summary); DetailChart.qml the chart
qml/Glyph.qml          a path glyph: KitIcon on GL, Canvas on the software renderer (clips correctly)
qml/Glyphs.js          original 24x24 card glyphs (clock, calendar, sun, sunrise/sunset, wind,
                       droplet, thermometer, humidity, eye, gauge, list, warning, chart, moon)
qml/LocationsPage.qml  places list, search, more menu, Edit List (reorder); LocationCard.qml one card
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
| `app.weather.tst_weather` (QML) | toolbar tint follows the sky (sunny vs storm), pinned header without fill while collapsed (sun pixels intact), card stacking (headerY pinned, visibleBodyHeight shrinking), particles subdued inside cards (luminance range), hourly glyphs stay inside the card (window edge strip is sky), glyph meaning, dot tap springs the pager (intermediate contentX), detail sheet from the hourly card (Conditions, today, scrubbing, per-hour elements), day row opens that day, unit / time formatting, sky palette (dusk glow, dimming, fallback), places and conditions, swipe between places (and the ends), page dots, night / storm / dusk skies, hourly strip with sunset, ten-day rows and range bars, detail tiles and wind needle, header collapse, places list, selecting a place, units everywhere (more menu), place cards per spec (116 pt, gap 10, sun / cloud hint), Edit List (drag Oslo to the top, order saved, remove, Done), search preview then add / cancel (Sydney at night), no results, already saved, swipe to remove, long press menu (move to top / remove), empty state |
| `app.weather.shot` | starts the app headless, fails on any QML warning |

## Known gaps / TODO

* No "My location" page (needs a shell location service, see `docs/core-requests/kit-weather.md`).
* The sky is plain items, not shaders (the build has no `.qsb` support for apps, and the software
  renderer used by tests cannot run `ShaderEffect`). Particle counts are small (<= 90 drops, 54
  flakes) and every clock stops when the page is off screen; not profiled on the Fairphone 4 yet.
* No notifications for severe weather, no radar / maps, no hourly precipitation chart.
* Open-Meteo has no alerts; the 10-day list shows what the API returns (up to 10 days).
* `KitIcon` shapes ignore ancestor clipping on the software renderer; card glyphs therefore use the
  local `Glyph` (Canvas in software). Kit request K7 in `docs/core-requests/kit-weather.md`.
* Cards have no backdrop blur (no blur source for app content on the software renderer): the
  spec's ~35 % material is replaced by a denser sky-tinted fill (55 % GL, 60 % software) so rain and
  clouds stay subdued behind text. Stacked bodies are hard-clipped at the header (no 8 pt soft fade).
* The pressure trend (rising / falling / steady) is computed from the hourly pressure (+-0.8 hPa
  over 3 h); Open-Meteo has no trend field.
* Places list: no zoom transition between the list and a page yet (the list is a pushed page; the
  shared-element zoom needs a custom NavigationStack transition). The edit-mode remove button
  removes right away (no confirming Delete button). Not done yet: units sheet (W12), current
  location (W13), Air Quality / Averages / Moon tiles (W14), GL sky upgrade (W11).

## Screenshots

`screens/` (apps/tools/app-shot.sh weather, scale 2): `home`, `collapsing`, `stacking`,
`tiles`, `tiles2`, `detail`, `preview`, `snow`, `storm-night`, `dusk-rain`, `places`, `search`, each
`-light` and `-dark`; `places-edit-light`.
