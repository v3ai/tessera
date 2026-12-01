# Calendar

Year, month and day views that zoom into each other, a month grid with event dots and a day agenda,
a day timeline with event blocks, an event sheet with wheel pickers, several coloured calendars.
Original design inspired by the reference phone calendar; original name, icon and copy.

## Using it

* **Month** (start): swipe sideways for other months, tap a day to select it (its agenda is listed below),
  tap the selected day again (or the agenda header) to zoom into the **day**. The back button
  (top left, "2026" / "Nov") zooms back out: day -> month -> **year**. Tapping a mini month in the year
  zooms into it. Agenda rows: tap = details, long press = menu (Edit / Delete), swipe left = Delete.
* **Day**: week strip (swipe a week, tap a day), swipe the timeline sideways for the next day. All-day events
  sit in a pinned area above the hours (two rows, "+N more" expands it). The now line is 1 pt red with a dot and
  the current time in the gutter (an hour label closer than 12 pt hides); block text sits above the line.
  Opens at now - 1.5 h (today), else at the first timed event - 30 min, else 08:00. Chrome buttons are red.
* **Today** (bottom left) returns to today at any level, **Calendars** (bottom right) shows/hides calendars,
  **+** creates an event on the selected day.
* **Event sheet**: title (focused for a new event), location, all-day, Starts / Ends as a date pill and a
  time pill (the date pill opens an inline month calendar, the time pill hour and minute wheels; time
  pills collapse on all-day; moving the start keeps the duration), Repeat (never, daily, weekly, every 2
  weeks, monthly, yearly) with End Repeat (Never / On Date, written as `UNTIL`), Alert and a Second Alert
  (two `VALARM`s), Calendar, notes. A new event starts at the next whole hour today, else 09:00, one
  hour long. Add / Done needs a title and an end not before the start; an early end strikes the end
  pills through in red (warning haptic once). Cancel, or dragging the sheet down, with changes asks
  "Discard Changes" / "Keep Editing". Editing a repeating event changes the series; deleting asks
  "this event only / this and future / all".

## Structure

```
src/icalendar.*       RFC 5545 subset: parser, writer, RRULE expansion (no Qt Quick, unit tested)
src/calendarstore.*   CalendarStore (QML singleton): calendars, queries per day, CRUD, upcoming.json
qml/CalendarPage.qml  root page: three zoom layers, toolbar, overlays, navigation between levels
qml/YearView / MiniMonth / MonthView / DayView / DayTimeline / WeekStrip   the views
qml/EventPage / EventEditor / CalendarsSheet / EventRow                    details, sheet, rows
qml/WheelColumn / DateTimeWheels / InlineCalendar / FieldRow    local widgets (Kit requests filed, see below)
qml/CalHelpers.js     dates, list indices, overlap layout, labels
shots.sh              regenerates screens/*.png (light + dark, states)
```

The zoom is one spring (`level`, 0 = year, 1 = month, 2 = day). Every layer scales and fades around the
tapped point as a function of `level - layer`, so the transition is also interruptible.

## Data

* Directory: `$XDG_DATA_HOME/tessera/calendar/` (default `~/.local/share/tessera/calendar/`).
* One iCalendar file per calendar: `<id>.ics` (id = file name). Header: `X-WR-CALNAME` (name),
  `X-TESSERA-COLOR` (`#RRGGBB`), `X-TESSERA-HIDDEN:1` when switched off in the app. First start creates
  `personal.ics` and `work.ics`. Foreign `.ics` files dropped into the directory show up as calendars
  (the directory is watched; external edits reload).
* `VEVENT`: `UID`, `SUMMARY`, `LOCATION`, `DESCRIPTION`, `DTSTART`/`DTEND` (or `DURATION`), `RRULE`, `EXDATE`,
  `VALARM` with `TRIGGER` (minutes before start), `DTSTAMP`. Anything else is kept verbatim and written back.
  Times are local wall-clock (a trailing `Z` is converted to local time on read; `TZID` is read as local).
  All-day events use `VALUE=DATE` with an exclusive `DTEND`.
* Recurrence: `FREQ=DAILY|WEEKLY|MONTHLY|YEARLY`, `INTERVAL`, `COUNT` (excluded dates still use up a slot),
  `UNTIL`, `BYDAY` (weekly lists; monthly with ordinals such as `2TU`, `-1FR`), `BYMONTHDAY` (incl. negative),
  months without the day are skipped. The editor writes the simple forms; richer rules written by other
  tools are kept ("Custom") and expanded.
* **`upcoming.json`** next to the calendars: the next 14 days, at most 50 expanded occurrences, rewritten
  after every change and at start-up. Format and the request for the widgets module are in
  `docs/core-requests/kit-calendar.md`.
* `TESSERA_MOCK=1`: deterministic in-memory data (3 calendars, ~30 events, recurring ones), the clock is frozen
  at Monday 2026-11-30 09:41, nothing is read from or written to disk.

## Tests

`scripts/test.sh -L app.calendar`

* `tst_icalendar.cpp` (21 cases): parsing (escapes, folding, all-day, DURATION, UTC, garbage, unterminated
  blocks, missing UID/start), write -> parse round trip (including 75-octet folding of non-ASCII text),
  triggers, daily/weekly/monthly/yearly rules (INTERVAL, COUNT, UNTIL, BYDAY, ordinals, BYMONTHDAY, leap day,
  EXDATE vs COUNT, multi-day all-day series), the store (persist and reload, upcoming.json contents,
  hiding calendars, delete this / future / all, moving between calendars with extras preserved, repeat keys,
  mock determinism, End Repeat `UNTIL` keys, second alert round trip).
* `tst_calendar.qml` (24 cases, touch driven): start state, selecting a day, zoom day <-> month <-> year,
  mini month tap, Today, swiping months, detail page, creating an event through the sheet (repeat, alert),
  start moves end, wheel drag, swipe delete, recurring delete choices, hiding a calendar, week strip + day pager,
  pinned all-day area (also when scrolled), "+N more", now label hiding an hour label, initial scroll,
  editor default start and title focus, end before start, date pill picking a day, discard on cancel and
  on drag-down, second alert + End Repeat saved and reloaded.
* `app.calendar.shot`: smoke start, fails on any QML warning.

## Known gaps / TODO

* Alerts are stored (`VALARM`) but nothing fires them yet (needs a notification/alarm service).
* Search, calendar creation/colour editing UI (the store has `addCalendar`), time zones (floating times only),
  invitations/attendees, custom repeat editor (rules written by other tools are preserved), "this event only"
  edits of a series, week view, pinch to zoom between levels.
* The year view shows no event marks (mini months are tiny).
* Local copies of the wheel picker and text field rows until the Kit gets them (`docs/core-requests/kit-calendar.md`).
* The horizontal pagers cover 1970-2100.
