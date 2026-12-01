# Kit requests from Reminders

Reminders builds local versions of everything below (in `apps/reminders/qml/`) and will switch
to the Kit versions once they exist.

## 1. DatePicker and TimePicker

**What**: a month-grid date picker (`selected`, `today`, `minimumDate`, `onPicked(date)`) and an
hour/minute picker (`hour`, `minute`, `minuteStep`, 12/24 h from the locale, `onModified`).
**Why**: Clock, Calendar, Reminders and Messages (scheduled send) all need them; the Kit has
nothing for dates. Local copies: `CalendarPicker.qml`, `TimePicker.qml` (steppers, not wheels).
**API**: `DatePicker { selected: someDate; onPicked: (d) => ... }`,
`TimePicker { hour: 9; minute: 30; minuteStep: 5 }` (a wheel/drum variant would be nicer).

## 2. Single- and multi-line text fields

**What**: `TextField` (placeholder, `accepted`, `edited`, enter-key type, clear button) and
`TextArea` (grows with its text, `minHeight`). Inline text entry inside list rows is common.
**Local copies**: `LineInput.qml`, `NotesInput.qml`.

## 3. Check circle

**What**: `CheckCircle { checked; tint; onToggled }` with the fill spring and tick. Reusable in
Notes (checklists), Reminders and Files (selection mode).
**Local copy**: `CheckCircle.qml`.

## 4. Swipe actions: stable `actions` and delegate teardown

`SwipeActions` rebuilds its buttons whenever `actions` is reassigned, and the buttons'
`height: parent.height` bindings log "Cannot read property 'height' of null" while the old
delegates go away (which fails every app test). Suggest `anchors.fill`/`Row` height from the
`root` id instead of `parent`, and a note in the docs that `actions` should be constant.
Also: `GroupedListView` creates the row with `createObject(cell, {model: cell.model})`, which
makes every row binding that reads `model` fail with null while a row is removed from a
`ListModel`. Rows should be real delegate children (or `GroupedListView` should reset the
row's `model` last). Reminders uses its own `ListView` with inline cards for this reason.

## 5. ListRow icon tile from a path

`ListRow { iconName }` only knows Kit names. Reminders needs a flag glyph in rows and tiles
(currently `KitIcon { path: ... }` in app code). Request: `ListRow.iconPath` (24 x 24 SVG path)
and a `flag` icon in `KitIcons.js`; also `repeat`, `checklist`.

## 6. Tinted large title

`Page.titleColor` so a list page can tint its large title with the list colour.

## 7. Shell: notifications from apps

Reminders posts `org.freedesktop.Notifications.Notify` (category `reminder`,
`desktop-entry=org.tessera.Reminders`) while the app runs. It would be nicer if the shell could
start the app (or a small helper) when a reminder is due while the app is closed: either a
`tessera-alarm://` style scheduler in the shell reading `$XDG_DATA_HOME/tessera/reminders/reminders.json`
(fields `due`, `hasTime`, `completed`, `notified`) or a generic "wake at" API for apps.
Clicking the notification should launch the app with `--reminder <id>` (not implemented yet).

## 8. Foreground-on-accent token

`KitTheme.onAccent` (white in both schemes) for glyphs and numerals drawn on accent or list
colour fills. Reminders currently uses the named colour `white` in CheckCircle, CalendarPicker,
SmartTile and ListEditor because the Kit has no token.

## 9. Undo toast

A Kit `KitToast` / snackbar with an action ("Undo") so apps need not hand-roll the pill used
after deleting a reminder.

## 10. Inline-editable list rows

Quick add and inline title editing (spec 4.3) live in `ReminderListView` / `ReminderRow`: a
`TextInput` swapped in for the title, a trailing "i" accessory, an empty-area tap target placed
after `ListView.footerItem`, and a focus sink to end editing. Notes' folder rename and Clock's
alarm labels want the same thing. Proposed Kit API: `ListRow { editable: true; onEditingFinished(text) }`
plus `accessory: Component` shown while editing, and `GroupedListView.emptyAreaTapped()`.
Workaround: local implementation in the app.
