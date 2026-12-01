# Reminders

Lists, due dates and reminders for Tessera. Smart lists (Today, Scheduled, Flagged, All,
Completed) as coloured tiles, custom lists with a colour and icon, round animated checkboxes,
inline add, a details sheet (notes, date, time, priority, flag, list, subtasks), swipe actions,
context menus, search, and desktop notifications for due reminders while the app runs.

## List look and completion

* The large title is in the list colour (smart lists: their tile colour); priority marks
  ("!", "!!", "!!!") before a title are in the list colour too.
* The completion control is a 1.5 pt ring (tertiary label when open) that turns the list
  colour and grows a solid 14 pt dot on the bouncy spring; no tick, no strike-through, the
  title and detail turn secondary. `selection` haptic.
* Custom lists hide completed reminders. A line under the title reads "3 Completed  ·  Clear"
  with "Show" / "Hide" at the trailing edge (also in the "..." menu). A row completed where
  completed rows are hidden (custom list, Today, Scheduled, Flagged, All, search) stays 1.5 s,
  then leaves; tapping again within that window takes it back and nothing is written.

## Smart list sections

* Today: Overdue (red header), Morning (before 12:00 or date only), Afternoon (12:00-17:59),
  Tonight (from 18:00). Scheduled: Overdue, Today, Tomorrow, each of the next 7 days ("Thursday
  3 Dec"), then one section per month ("January 2027"). All: one section per list, header in the
  list colour (no per-section add row yet). Completed: by completion day (Today, Yesterday,
  weekday, date), newest first. Grouping lives in `ReminderStore::groupFor()`.

## Quick add and inline edit

* Tapping the empty area below the rows, or the "New Reminder" row, starts a new row (empty
  ring, keyboard up). **Return** adds it and keeps the keyboard up for the next one; Return on
  an empty row, a tap elsewhere or scrolling ends adding (typed text is kept, an empty row is
  dropped). Smart lists add into the default list (Today: due today, Flagged: flagged).
* Tapping a row edits its title in place (caret at the tap); a circled "i" at the trailing edge
  saves the title and opens Details. Emptying the title keeps the old one. Return, a tap
  elsewhere or scrolling ends editing. The checkbox, swipe actions and long press are unchanged;
  search results still open Details on tap.

## Structure

```
src/reminderstore.*     Reminders (QML singleton): lists + reminders, queries, JSON persistence
src/remindernotifier.*  ReminderNotifier: polls the store, posts org.freedesktop.Notifications;
                        mock sink records into `sent` (TESSERA_MOCK / screenshot mode)
qml/Main.qml            AppWindow + NavigationStack + notifier
qml/HomePage.qml        search, smart-list tiles, "My Lists", bottom "New Reminder", list editor
qml/ListPage.qml        one smart or custom list, "..." menu (list info, delete completed/list)
qml/ReminderListView.qml  live grouped list (own ListView), swipe actions, context menu, inline add
qml/ReminderRow.qml     checkbox, title, detail line, flag
qml/DetailsSheet.qml    edit / create sheet working on a draft (Cancel drops, Done writes)
qml/ListEditor.qml      new list / list info sheet
qml/CalendarPicker.qml, TimePicker.qml, CheckCircle.qml, LineInput.qml, NotesInput.qml,
    FormRow.qml, SmartTile.qml, Dates.js      local components (see docs/core-requests/kit-reminders.md)
```

## Data

`$XDG_DATA_HOME/tessera/reminders/reminders.json` (override the directory with
`TESSERA_REMINDERS_DIR`), written atomically on every change:

```json
{ "version": 1,
  "lists": [{ "id", "name", "color": "blue", "icon": "list" }],
  "reminders": [{ "id", "listId", "title", "notes", "due": "2026-06-01T09:00:00" | "",
                  "hasTime", "priority": 0..3, "flagged", "completed", "completedAt",
                  "notified", "subtasks": [{ "id", "title", "done" }], "created" }] }
```

`color` is a Kit colour token name, `icon` a Kit icon name. A corrupt file is moved to
`reminders.json.corrupt`. With `TESSERA_MOCK=1` (and in screenshot mode) the store is
memory-only and seeded with deterministic data; the clock is today at 09:30
(`TESSERA_REMINDERS_NOW=yyyy-MM-ddTHH:mm:ss` overrides it).

Notifications: a reminder is announced once when it becomes due (date-only reminders at 09:00).
Reminders more than a day overdue at launch are marked announced silently. Without a
notification service on the bus nothing is posted.

## Tests

* `tests/tst_store.cpp` (ctest `app.reminders.tst_store`): lists, add/update/complete/remove,
  subtasks, smart-list queries and groups, list order, search, due text, JSON round trip,
  corrupt file, notification firing once / re-arming / mock sink, seed data.
* `tests/tst_reminders.qml` (`app.reminders.tst_reminders`): tile counts, opening lists, back,
  checkbox completion (spring then store), inline add, swipe delete / flag / reveal, details
  sheet edit and create with a date and time, search, list editor, quick add from the empty
  area, Return chaining, blur keeping a typed draft, inline title edit, info button, scrolling
  ending an edit, complete-then-undo within 1.5 s, Show / Clear of completed, list colour on
  the title and the circle, smart list section headers (Today dayparts, All in list colours).
* `app.reminders.shot`: smoke screenshot, fails on any QML warning.

## Notifications and undo

`ReminderStore::takeDue()` only peeks; the notifier calls `markNotified(id)` after a successful
delivery, so a missing notification service or failed D-Bus call is retried on the next check.
Deleting a reminder (swipe, menu, details) shows an Undo pill for 5 s (`restoreRemoved()`).

## Screenshots

`screens/`: home, home-dark, today, today-dark, list-home, swipe, details, details-dark,
details-lower, list-editor, list-home-dark, complete-mid, quick-add, quick-add-dark,
inline-edit. `shots.sh` regenerates list-home(-dark), complete-mid, quick-add(-dark) and
inline-edit. With completed rows hidden, the spec's quick-add script ends with
`reminderView.count` 7 on the seed (6 open + "Buy milk").

## TODO

* Notification click should open the reminder; due reminders while the app is closed need a
  shell scheduler (see core request 7).
* Repeating reminders, location/early alerts, tags, manual reordering (drag handles).
* Wheel-style date/time pickers once the Kit has them; tinted large titles.
* Sync of the JSON file with other apps (file watching for external edits).
