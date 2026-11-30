# Clock

World clock, alarms, stopwatch and timers (`org.tessera.Clock`, binary `tessera-app-clock`).
Built with Tessera.Kit; runs with `TESSERA_MOCK=1` (frozen time, seeded alarms and cities, no disk
writes, no sound process, no D-Bus, no systemd).

## Tabs

| Tab | What it does |
|-----|--------------|
| World Clock | Large analog face for this device, then a list of cities (digital time, day and offset against local time). Tap a city to flip its row to an analog face. `+` opens a searchable sheet over a bundled list of ~75 cities (name, IANA zone, country); Edit shows remove buttons, rows also swipe to delete. Cities persist in `$XDG_DATA_HOME/tessera-app-clock/clock.json` (`AppDataLocation`). |
| Alarms | Inset list with big times, repeat summary and a switch per alarm, "Next alarm in ..." line, swipe to delete, long press for Edit / Duplicate / Delete. The edit sheet has wheel time pickers (12 or 24 h by locale), weekday chips, label and snooze. |
| Stopwatch | Fixed-width big digits (no jitter), Lap / Reset and Start / Stop round buttons, lap list with best (green) and worst (red) lap and the running lap on top. Swipe the face sideways (or tap it) for the analog dial with a 30-minute sub-dial. |
| Timers | Hour / minute / second wheels, Start, several timers at once, each with a progress ring, pause / resume on tap, swipe to delete. At zero the shared alert fires. |

## Alerts: alarm and timer end

`AlarmManager` (C++, `src/alarmmanager.*`) owns alarms and the *ring* state shared by alarms and timers:

* full-screen `RingOverlay` (always dark) with Stop and, for alarms with snooze on, Snooze 9 min;
* haptic pulse every ~1.1 s (`KitHaptics`) while it shows;
* sound: a synthesised two-tone WAV (original, generated in `clocklogic.cpp`) looped through the first of
  `pw-play`, `paplay`, `aplay` found in `PATH`; no player means silent (haptics and screen still alert);
* a desktop notification over `org.freedesktop.Notifications` (urgency critical); missing service is ignored;
* a one-time alarm switches itself off after it rang; an alarm that is more than two minutes late
  (app was suspended) is skipped silently and rescheduled.

### Alarms while the app is closed (systemd --user timers)

Every enabled alarm's *next* occurrence is written as `tessera-clock-alarm-<id>.timer` / `.service` in
`~/.config/systemd/user/` and enabled with `systemctl --user` (best effort, rewritten on every change).
The service runs `tessera-app-clock --alarm=<id>`, and the app rings that alarm right after start
(`ClockContent.qml`). While the app runs, a 1 s in-app timer fires the alarms itself.

Limitations (see `docs/core-requests/kit-clock.md`): the systemd user manager must be running and have
`WAYLAND_DISPLAY` imported so the app can map a window; a suspended phone is not woken (a user manager
cannot arm an RTC wake alarm); if the app is already running, the unit starts a second instance (the
alarm rings there as well); timers (countdowns) are in-app only and are lost when the app exits.

## Structure

```
CMakeLists.txt              tessera_add_app (LIBS Qt6::DBus)
assets/icon.svg             original icon
src/clocklogic.*            pure helpers: city table, zone info, next alarm, repeat label, unit texts, tone WAV
src/clockcore.*             ClockCore singleton: time source (frozen in mock), cities load/save
src/alarmmanager.*          AlarmManager singleton: alarms, store, ring/snooze, systemd units, sound, notification
qml/Main.qml                AppWindow around ClockContent
qml/ClockContent.qml        four NavigationStacks, TabBar, RingOverlay, --alarm=<id> handling
qml/WorldClockPage.qml  ClockRow.qml  CityPicker.qml  AnalogClock.qml
qml/AlarmsPage.qml  AlarmRow.qml  AlarmEditor.qml  TimePicker.qml  WheelPicker.qml
qml/StopwatchPage.qml  StopwatchFace.qml  DigitsText.qml  RoundButton.qml
qml/TimersPage.qml  TimerRing.qml  RingOverlay.qml  Fmt.js
tests/                      tst_clock.qml (QML behaviour), tst_clocklogic.cpp (logic)
screens/                    light + dark screenshots (apps/tools/app-shot.sh)
```

## Data

`$XDG_DATA_HOME/tessera-app-clock/clock.json` (Qt `AppDataLocation`): `{"alarms":[{id,hour,minute,days:[1..7],label,enabled,snooze}], "cities":[{name,zone,country}]}`.
Days are Qt day-of-week numbers (1 = Monday). Each writer re-reads the file and patches only its key.

## Tests

`scripts/test.sh -L app.clock`

* `tst_clocklogic` (C++): sorted city table with valid zones, offsets / day shift / half-hour zones, next fire
  (once, weekdays, Sundays, across the DST jump), repeat labels, unit file texts, WAV header; AlarmManager:
  persistence and sort order, firing, one-time switch-off, repeating alarm and late-skip, snooze (with and
  without), unit files written / removed on enable, disable and delete, timer alerts share the ring.
* `tst_clock.qml`: wheel follows a drag and ticks haptics, world clock rows / offsets / tap to analog face,
  add a city through search and remove it in edit mode, alarm list and "next alarm", switch toggling, add alarm
  through the sheet (time, days, label), wheel drag inside the editor, cancel and delete, ring overlay stop and
  snooze, tab switching, stopwatch run / lap / stop / reset and swipe to the dial, timer countdown ending in
  the alert, pause / resume / delete, wheels feeding the duration.
* `app.clock.shot`: the real executable renders headless without QML warnings.

## TODO / known gaps

* Alarm sound is the generated tone only (no picker); no per-alarm sound or volume ramp.
* Timers do not survive an app restart and cannot start the app (no systemd unit for them yet); no timer labels
  in the UI, no "when timer ends" choice.
* The world clock list cannot be reordered; the Edit mode removes only.
* Stopwatch: laps are not persisted.
* Wheel pickers are local (`WheelPicker`, `TimePicker`), see the core request for Kit components.
