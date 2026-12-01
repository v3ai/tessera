# Core requests from apps/calendar

## Widgets calendar provider: read the Calendar app's data
- Status: open
- Need: the widgets module's `CalendarStore` (`modules/widgets/src/calendarstore.cpp`) should
  read what the Calendar app writes. Two options, either is enough:
  1. (preferred, cheap) Add `<dataDir>/calendar/upcoming.json` as a provider `"app"`.
  2. Add `<dataDir>/calendar` (singular, `$XDG_DATA_HOME/tessera/calendar`) to the default
     `sources` of the `ics` provider (today it only scans `<dataDir>/calendars`, plural).
- Why: the widget's "next event" should show the user's real events, with the calendar colour,
  without the shell parsing .ics files for every refresh.
- Proposed API: no new QML API. `CalendarStore.provider: "app"` reads the JSON below and
  `eventsBetween(from, to)` filters it; `reload()` re-reads when the file changes (QFileSystemWatcher
  on the file or its directory; the app rewrites it atomically with a rename).

### `upcoming.json` (written by the Calendar app after every change and at start-up)

Path: `$XDG_DATA_HOME/tessera/calendar/upcoming.json` (UTF-8, pretty printed). Not written in mock mode.

```json
{
  "version": 1,
  "generated": "2026-11-30T09:41:00",
  "events": [
    {
      "uid": "9d3c...@tessera",
      "title": "Design review",
      "location": "Studio",
      "calendar": "Work",
      "color": "#FF9300",
      "allDay": false,
      "start": "2026-11-30T10:30:00",
      "end": "2026-11-30T11:30:00"
    }
  ]
}
```

* Window: from "now" (the app's clock at write time) up to 14 days ahead, at most 50 entries,
  sorted by `start`. Events that already started and are still running are included. Recurring
  events are already expanded (one entry per occurrence, `uid` is the series uid).
* Only calendars the user has switched on in the app are listed (hidden ones are left out).
* `start` / `end` are local wall-clock ISO 8601 without offset (`Qt::ISODate`). For `allDay`
  events `start` is the first day at `00:00:00` and `end` the exclusive end day at `00:00:00`.
* `color` is `#RRGGBB`; use it as the dot/stripe colour next to the title.
* Readers must ignore unknown fields and unknown `version` values greater than 1 (fall back to the
  ics provider). The file can be up to ~24 h stale when the app is not running, so widgets should
  re-evaluate `start`/`end` against the current time themselves and treat `generated` only as
  a hint. Recurring events scheduled further than 14 days away appear after the next time the
  app starts; if that is too coarse, option 2 above (reading the .ics files) covers it.
* Event format on disk (if option 2 is chosen): one iCalendar file per calendar,
  `<dataDir>/calendar/<id>.ics`, `X-WR-CALNAME` = name, `X-TESSERA-COLOR` = `#RRGGBB`,
  `X-TESSERA-HIDDEN:1` = switched off. Local (floating) times, DAILY/WEEKLY/MONTHLY/YEARLY
  RRULEs with INTERVAL, COUNT, UNTIL, BYDAY (with ordinals for MONTHLY), BYMONTHDAY, EXDATE.
- Workaround meanwhile: none needed in the app; the file is written and documented. The widget
  keeps using its mock/ics sources.

## Kit: date/time wheel picker
- Status: done (Kit): `KitWheelPicker`, `DatePicker`, `TimeRow`.
- Need: a reusable wheel picker (`DatePicker`, `TimePicker`, or one `DateTimeWheels`).
- Why: every app with dates (Calendar, Clock alarms, Reminders, Health) needs it; the Kit README
  lists "date/time pickers" as an open gap.
- Proposed API: `WheelColumn { count, modulo, labelAt(i), value, onPicked(v) }` as the primitive and
  `DateTimeWheels { value: date; allDay: bool; onEdited(date) }` on top (see
  `apps/calendar/qml/WheelColumn.qml` and `DateTimeWheels.qml`: a snapping ListView with a highlight
  band, fading rows, selection haptic per tick, endless wrap for hours/minutes).
- Workaround meanwhile: local copies in `apps/calendar/qml`.

## Kit: text field for grouped lists
- Status: done (Kit): `KitTextField` / `KitTextArea` (`style: "plain"` in a row).
- Need: a `TextField` / `TextArea` row for `ListSection` (single line with placeholder, multi-line
  notes), styled with Kit tokens, with an optional clear button.
- Why: forms (new event, new contact, rename) all need one; `SearchField` is the only text input.
- Proposed API: `FieldRow { text, placeholder, multiline, onAccepted }`; see `apps/calendar/qml/FieldRow.qml`.
- Workaround meanwhile: local `FieldRow.qml`.

## Kit: Shape-based icons are not clipped / hidden in the software renderer
- Status: open
- Need: check `KitIcon` (QtQuick.Shapes) under `TESSERA_APP_SOFTWARE=1` / the offscreen screenshots.
  Icons inside items that are clipped, scaled and faded to opacity 0 (a zoomed-away layer) were still
  painted, as ghosts over the toolbar, in headless screenshots; text glyphs in the same place were
  not. Not seen with the GL renderer.
- Why: screenshots and software-rendered hosts show stray icons during transitions.
- Workaround meanwhile: the calendar uses a text glyph for the repeat marker in list rows.

## Kit: on-accent text colour token
- Status: done (Kit) under another name: QML reserves `on*` property names (they read as signal handlers), so the token is `KitTheme.accentForeground` (alias `labelOnAccent`), plus `KitTheme.foregroundOn(color)` for light fills.
- Need: `KitTheme.onAccent` (white in both modes) for text on accent/tint fills (today marker, selected day).
- Workaround meanwhile: MiniMonth/WeekStrip/MonthView/FieldRow each define a local `onAccent`.

## Widgets: hidden calendars in upcoming.json
- Status: note
- `upcoming.json` lists only calendars switched on in the app (hidden ones, `X-TESSERA-HIDDEN:1`, are omitted, so a reader cannot tell hidden from missing). If the widgets owner wants hidden events too, the app can add a per-event `"hidden": true` flag; a one-line change on request.

## Kit: per-app tint for NavButton (CAL-1 follow-up)

Calendar chrome is red. Until `AppWindow.tint` exists (KIT-1) every Calendar `NavButton`
sets `tint: KitTheme.red` explicitly. Remove those once the window tint is read by Kit.

## Kit: Sheet that can refuse a dismissal (CAL-3)

The event editor must not close on a drag-down while it has unsaved changes (it shows "Discard
Changes" / "Keep Editing" instead). `Sheet` always dismisses and then emits `dismissed()`, so the
editor sets the sheet's private `_target` back and presents again from where it was let go.
Proposed: `Sheet.canDismiss: bool` (when false a drag past the threshold springs back) plus a
`dismissRequested()` signal for the app to ask.

## Kit: DatePill / InlineCalendar (KIT-2)

The editor's date and time pills, `InlineCalendar.qml` (month grid with chevrons, selected day as a
filled circle) and the time-only mode of `DateTimeWheels` are local. They map onto the planned Kit
`DatePill`, `InlineCalendar` and `TimeWheel`; Reminders' `CalendarPicker` is the same widget.
