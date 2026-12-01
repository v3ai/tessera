# Reminders

Lists, due dates and reminders for Tessera. Smart lists (Today, Scheduled, Flagged, All,
Completed) as coloured tiles, custom lists with a colour and icon, round animated checkboxes,
inline add, a details sheet (notes, date, time, priority, flag, list, subtasks), swipe actions,
context menus, search, and desktop notifications for due reminders while the app runs.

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
  sheet edit and create with a date and time, search, list editor.
* `app.reminders.shot`: smoke screenshot, fails on any QML warning.

## Notifications and undo

`ReminderStore::takeDue()` only peeks; the notifier calls `markNotified(id)` after a successful
delivery, so a missing notification service or failed D-Bus call is retried on the next check.
Deleting a reminder (swipe, menu, details) shows an Undo pill for 5 s (`restoreRemoved()`).

## Screenshots

`screens/`: home, home-dark, today, today-dark, list-home, swipe, details, details-dark,
details-lower, list-editor.

## TODO

* Notification click should open the reminder; due reminders while the app is closed need a
  shell scheduler (see core request 7).
* Repeating reminders, location/early alerts, tags, manual reordering (drag handles).
* Wheel-style date/time pickers once the Kit has them; tinted large titles.
* Sync of the JSON file with other apps (file watching for external edits).
