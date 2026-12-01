# Productivity apps: Notes, Reminders, Calendar, Clock, Calculator

Clean-room functional specification. Implementers code from this document only; it is written
in our own words from behaviour observed on the reference platform, public design guidance and
the running Tessera apps. Numbers are facts and are given as precisely as known; a value marked
**(est.)** is an engineering estimate where no source gives one.

Scope: `apps/notes`, `apps/reminders`, `apps/calendar`, `apps/clock`, `apps/calculator`, plus the
`apps/kit` pieces these apps share (wheel picker, swipe actions, per-app tint). Shell-side needs
(alarms and reminders firing while an app is closed) are listed as requests, not specified here.

Conventions used below:

* Sizes in points (pt) of the 393 x 807 pt app area (`KitTheme.screenWidth`); the bottom 21 pt is
  the home-indicator inset (`KitTheme.safeBottom`).
* Springs are `{response s, dampingFraction}` exactly like `KitMotion` presets. "standard" means
  `KitMotion.standard` (0.55, 0.825), "smooth" (0.50, 1.0), "snappy" (0.35, 0.90), "bouncy" (0.50,
  0.70), "interactive" (0.15, 0.86). A gesture always hands its release velocity to the spring.
* Fonts are the Kit text styles: largeTitle 34 bold, title1 28 bold, title2 22 bold, title3 20
  semibold, headline 17 semibold, body 17, callout 16, subheadline 15, footnote 13, caption1 12,
  caption2 11. These match the reference default text-size table (large title 34/41 line, body
  17/22, footnote 13/18, caption 12/16 and 11/13).
* "Tint" is the app's accent colour (see 2.2). "Destructive" is `KitTheme.red`.
* Haptics: `selection` (detents, toggles, wheel ticks), `impact(light|medium)` (snaps, commits),
  `notification(success|warning|error)`.

---

## 1. Overview and design intent

These five apps are the ones people open many times a day for a few seconds each: jot a line,
tick a box, check the next meeting, start a timer, add two numbers. The reference platform makes
them feel instant through four habits that this spec asks for everywhere:

1. **Zero-step capture.** The fastest path to a new item is one tap from the list (compose
   button, tap empty space under a list, "+" in the toolbar), with the keyboard already up.
   Nothing asks for a title or a folder first; content is saved continuously, never via "Save".
2. **Direct manipulation with springs.** Rows swipe, wheels spin and decelerate, views zoom
   from the tapped element and back. Every moving thing follows the finger 1:1 and settles on a
   spring that inherits the release velocity; endpoints are chosen from the *projected*
   position (momentum), not the release position.
3. **Quiet, legible type.** Big light numerals for times and results, tabular digits so nothing
   jitters, one tint colour per app, secondary text in the secondary label colour, red only
   for destructive or overdue.
4. **Forgiving.** Deletes go to a holding area or offer Undo; tapping a checkbox twice quickly
   cancels the completion; editors with unsaved changes ask before discarding.

---

## 2. Shared foundations

### 2.1 Layout skeleton

| Element | Value |
|---|---|
| Navigation bar | 44 pt, title headline 17 semibold centred; bar buttons body 17 in tint |
| Large title block | 52 pt (`KitTheme.largeTitleHeight`), largeTitle 34 bold, 16 pt leading margin; collapses into the inline title while the list scrolls (Kit `Page`) |
| Side margin | 16 pt for content and inset-grouped cards |
| Inset grouped card | Kit `InsetGroupedList`/`GroupedListView`; row min height 44 pt; separator 0.5 pt inset to the text start |
| Bottom toolbar | 44 pt + 21 pt inset, chrome material (`KitTheme.chromeFill`), hairline or scroll-edge fade on top |
| Tab bar (Clock) | 49 pt + 21 pt inset (`KitTheme.tabBarHeight`) |
| Minimum touch target | 44 x 44 pt; visual glyphs may be smaller but the hit area is not |
| Sheet | Kit `Sheet`, detents medium/large, header 56 pt with leading Cancel and trailing prominent action (Done/Add/Save, semibold) |

### 2.2 Per-app tint

The reference gives each of these apps its own accent. Tessera mirrors that with tokens (the
Kit needs a settable tint, see task KIT-1):

| App | Tint (fills, glyphs, bar buttons) | Notes |
|---|---|---|
| Notes | `KitTheme.yellow` for glyphs and checkbox fills; bar-button text uses a darkened yellow in light mode, approx. `#C99A00` (est.), to keep >= 3:1 contrast on white | folder glyphs, checklist circles, caret, selection handles |
| Reminders | `KitTheme.blue` for chrome; every list has its own colour that tints its title, checkboxes and priority marks | |
| Calendar | `KitTheme.red` for "today", current year/month titles and the now line; chrome buttons in `KitTheme.red` too | |
| Clock | `KitTheme.orange` for bar buttons, tab selection, analog second hand, pause buttons; switches stay `KitTheme.green` | |
| Calculator | operator keys `KitTheme.orange` | |

Dark mode: every tint uses the token's dark variant (already defined in `KitTheme`). Never read
the colour scheme directly; derive from `KitTheme.dark` only where a token is missing and file a
token request.

### 2.3 Wheel picker (shared component; Kit task KIT-2)

Used by Clock (alarm time, timer duration), Calendar (start/end) and Reminders (time). Today
each app has its own copy (`clock/qml/WheelPicker.qml`, `calendar/qml/WheelColumn.qml`,
`reminders/qml/TimePicker.qml` which is a stepper, not a wheel).

| Property | Value |
|---|---|
| Overall height | 216 pt (standard picker height) |
| Row pitch | 32 pt (est.); 7 rows visible (centre + 3 above + 3 below), outer rows partially clipped |
| Selection band | one continuous rounded rectangle across **all** columns, height 34 pt (est.), radius 8 pt, inset 8 pt from the card edges, fill `KitTheme.tertiaryFill`; drawn behind the text |
| Centre text | 21 pt regular (est.), `label` colour; date column uses 21 pt with "Today" for the current day |
| Off-centre text | same size, colour fades with distance: row +-1 at 60 %, +-2 at 35 %, +-3 at 15 % (est.); rows are also compressed vertically by `cos(angle)` to suggest a drum (angle = 18 deg per row, est.) |
| Large variant | Alarm and timer wheels: centre text 28 pt (est.), pitch 40 pt (est.), height 216 pt |
| Columns | each column has its own width and alignment: hours right-aligned, minutes left-aligned with a fixed gap of 8 pt (est.) around an invisible colon; AM/PM column is not cyclic |
| Cyclic columns | hours, minutes, seconds wrap around (scrolling past 59 shows 00); the visual list is the model repeated, the value is index mod count |
| Unit labels (timer) | "hours" / "min" / "sec" fixed beside the centre row, body 17 semibold, do not scroll; singular "hour" when the value is 1 |
| Drag | follows the finger 1:1 vertically; horizontal drags pass through to the parent |
| Release | project the rest position with deceleration 0.998 per ms (normal scroll rate), round to the nearest row, animate there with a spring (0.35, 1.0) (est.) carrying the release velocity |
| Tap | tapping a non-centre row scrolls it to the centre with the same spring |
| Haptics | `selection()` each time a row crosses the centre line, max one per 30 ms (est.) |
| Value change | emitted when a row settles; while scrolling, `currentIndex` updates live but `valueChanged` waits for rest (so editors do not thrash) |
| Minute interval | optional step (1, 5, 10, 15, 30 minutes); a value not on the step is shown rounded |
| Accessibility | each column is an adjustable element: name "Hours", value "7 o'clock"; increment/decrement move one row |
| Binding safety | the component never assigns its own input property; it emits `moved(value)` and the owner writes back (see clock core-request 7) |

### 2.4 Compact date/time pill and inline calendar (Kit task KIT-2)

Used in the Calendar event editor and the Reminders details sheet.

* A row shows its label on the left and, on the right, up to two **pills**: date ("30 Nov 2026")
  and time ("10:00"). Pill: height 34 pt (est.), horizontal padding 11 pt, radius 8 pt, fill
  `KitTheme.tertiaryFill`, text body 17 in `label`. While its editor is open the pill text turns
  tint colour.
* Tapping the date pill expands an **inline month calendar** under the row; tapping the time pill
  expands a **time wheel** (2.3). Only one expansion is open in a sheet at a time; opening one
  closes the other. Expansion animates the row height with the smooth spring (0.5, 1.0) and
  fades the content in over the first 40 % of the travel.
* Inline calendar: header "December 2026 >" (headline, tint chevron that toggles a month/year
  wheel), previous/next chevrons on the right (tint, 44 pt targets); weekday letters caption2
  semibold secondary; 7 x 6 day grid, cell 44 x 44 pt (est. 40 pt high), day numbers 20 pt;
  selected day = tint disc 40 pt (est.) with white semibold number; today (not selected) = tint
  coloured number; days of other months are not shown (blank cells). Horizontal swipe pages
  months (snappy spring, projected endpoint); haptic `selection` on day tap.

### 2.5 Swipe actions on rows (Kit task KIT-3)

| Aspect | Behaviour |
|---|---|
| Directions | trailing actions revealed by dragging left; leading actions by dragging right. Both are needed (Notes pin, Reminders flag/complete) |
| Button size | each action fills the row height; width 74 pt (est.) each; label footnote/subheadline 15 medium white, optional glyph 20 pt above the label |
| Tracking | row follows the finger 1:1; beyond the total action width the drag continues 1:1 (no rubber band) for the expanding first action |
| Full swipe | when the row is dragged past 50 % of the row width (est.), the outermost action expands to fill the revealed area (spring 0.3, 0.9) and `impact(medium)` fires once; dragging back below the threshold collapses it with another `selection` tick. Release while expanded = perform that action |
| Release | open if the projected offset (deceleration 0.998/ms) exceeds half of the total action width, else close; standard spring with release velocity |
| Lock axis | the swipe engages only if the first 10 pt of movement is more horizontal than vertical (|dx| > |dy|); otherwise the list scrolls |
| One open row | opening a row closes any other open row; scrolling the list, tapping elsewhere or tapping the row itself closes it |
| Destructive action | runs a row-removal animation: height collapses to 0 on the smooth spring while the row slides fully out; neighbours move up on the same spring |
| **Corner rendering** | the action layer is invisible while the row is at rest (offset 0); no action colour may show at rounded card corners |

### 2.6 Context menus, undo and confirmations

* Long press (500 ms, est.) on a row lifts it (scale 1.0 -> 1.03, shadow) and opens the Kit
  `ContextMenu` with `impact(medium)` at the moment the menu appears. Moving > 10 pt before the
  timer fires cancels the long press and lets the list scroll.
* Destructive bulk actions (delete folder, empty Recently Deleted, delete list) ask with an
  `ActionSheet` anchored to the triggering control; single-item deletes do not ask but offer
  Undo (Reminders: Undo pill for 5 s; Notes: the note goes to Recently Deleted).
* Tessera devices have no shake-to-undo, so apps that edit text expose **Undo/Redo bar buttons**
  while editing (guidance: provide explicit undo controls in a toolbar when the system gesture is
  not available). Undo steps are grouped: one formatting command = one step; continuous typing
  is grouped until a pause of 1 s (est.), a newline, or a caret jump.

### 2.7 Haptics matrix (all five apps)

| Event | Haptic |
|---|---|
| Wheel row crosses centre, segmented change, chip/day toggle, checkbox toggle | `selection` |
| Swipe action reaches full-swipe threshold; context menu appears; item dropped after reorder | `impact(medium)` |
| Key press (Calculator), stopwatch/timer buttons | `impact(light)` |
| Item created/saved from a sheet (Done/Add/Save) | `notification(success)` |
| Destructive confirmation shown; invalid input (end before start) | `notification(warning)` |
| Calculator error | `notification(error)` |

### 2.8 Accessibility

* Every interactive element has `Accessible.name` (and `Accessible.role`), every value-bearing one
  `Accessible.description`/value. Examples given per app below.
* Text sizes follow `KitTheme.textScale`; layouts must reflow (rows grow, never clip) up to 1.3x.
  Big numerals (clock times, calculator display) scale down to fit instead of wrapping.
* Colour is never the only carrier of meaning: overdue dates are red **and** say "Overdue"/the
  date; best/worst laps are green/red **and** keep their order; priority shows "!" marks.
* Reduce motion: zooms become cross-fades of 200 ms (Kit springs already shorten); wheel and
  swipe tracking stay 1:1.

---

## 3. Notes

### 3.1 Structure

```
Folders (root)  ->  Note list (one folder, All Notes, Recently Deleted, search results)  ->  Editor
```

Pushes use the Kit `NavigationStack` (edge-swipe back). The compose button exists on Folders and
on every note list; composing from Folders creates the note in the default folder "Notes" and the
back button of that editor returns to Folders.

### 3.2 Folders screen

| Element | Spec |
|---|---|
| Title | large "Folders" |
| Top bar | trailing "Edit" (text button, tint) |
| Section 1 | "All Notes" row (only when there are >= 2 folders with notes): tray glyph in tint, count |
| Section header | "On This Phone" (footnote, secondary, uppercase as Kit section headers do) |
| Folder rows | 44 pt min; folder glyph 24 pt in tint at x = 16 + 4; title body; count subheadline secondary right-aligned before a chevron |
| Default folder | "Notes" always first in its section; cannot be renamed or deleted |
| Recently Deleted | separate last section; trash glyph in tint; only shown while it has notes |
| Bottom toolbar | leading: "new folder" glyph button (folder with plus); trailing: compose glyph (square with pencil), both tint, 44 pt targets |

Behaviour:

* Tap folder -> push its note list.
* Swipe left on a user folder: **Delete** (red, trash glyph) and **Rename** (gray `KitTheme.gray`,
  pencil glyph). Full swipe = Delete, which asks via action sheet "Delete Folder" / message
  "All notes in this folder will be moved to Recently Deleted." / actions "Delete Folder"
  (destructive), "Cancel".
* Edit mode: rows show a red minus disc on the leading side (tap reveals the trailing Delete
  button, like a swipe) and a reorder grip (three lines) on the trailing side. Drag the grip to
  reorder user folders (long-press not needed in edit mode); the dragged row lifts (scale 1.03,
  shadow), others make room on the standard spring, `impact(medium)` on drop. "Done" ends edit.
  The default folder and Recently Deleted are not movable.
* New Folder: a `Sheet` (medium detent, est.) titled "New Folder" with a single text field
  (placeholder "Name"), keyboard up, Cancel / Save. Save disabled while the trimmed name is empty
  or equals an existing folder name (case-insensitive); in the duplicate case a footnote in red
  under the field says "Name Taken" (our wording). Return key = Save.

### 3.3 Note list

Layout (List mode):

| Element | Spec |
|---|---|
| Title | large, folder name ("All Notes", "Recently Deleted", user name) |
| Top bar | leading back; trailing "more" glyph (three dots in a circle) opening a menu |
| Search field | under the large title, Kit `SearchField`, placeholder "Search"; hides under the nav bar when the list is scrolled (it is part of the list header) |
| Sections | **Pinned** (only when pinned notes exist), then date buckets of the sort key: "Today", "Yesterday", "Previous 7 Days", "Previous 30 Days", then one section per month of the current year ("October"), then one per earlier year ("2025") |
| Pinned header | headline-styled header with a disclosure chevron; tapping it collapses/expands the pinned section (rotates the chevron 90 deg on the snappy spring), state remembered per folder |
| Row height | 3 text lines: 8 pt top/bottom padding (est.), total about 68 pt with folder line, 52 pt without (est.) |
| Row line 1 | title (first non-empty line of the note, markdown markers stripped), headline 17 semibold, 1 line, elided |
| Row line 2 | date text in `label` colour, then 6 pt gap, then snippet (first non-empty line after the title) in secondary; subheadline 15; "No additional text" in secondary when there is none |
| Row line 3 | only in All Notes and search results: small folder glyph + folder name, footnote secondary |
| Date text | today -> time ("11:25", locale format); yesterday -> "Yesterday"; within 6 days -> weekday ("Friday"); otherwise short date ("3/6/2026" per locale; current Tessera uses "3 Jun 2026", acceptable) |
| Pin mark | pinned notes show a small pin glyph in tint after the title (Tessera already does) |
| Bottom toolbar | centred count "8 Notes" (caption1 12 secondary; "1 Note"; "No Notes"), trailing compose |
| Empty state | centred "No Notes" title3 secondary; no illustration |

More menu (top bar):

* "View as Gallery" / "View as List" (toggle; remembered per folder across launches).
* "Sort Notes By" submenu: Date Edited (default), Date Created, Title; each sort shows a
  checkmark; direction toggles on re-selection (newest first / oldest first, A-Z / Z-A).
  Date sections use the chosen date; Title sort disables date grouping.
* "Group By Date" toggle (default on).
* "Select Notes" -> selection mode.
* In a user folder also "Rename Folder", "Move Folder" is out of scope.

Row gestures:

* Tap -> push editor.
* Swipe right (leading): **Pin**/**Unpin** (orange `KitTheme.orange`, pin glyph). Full swipe pins.
  The row moves to/from the Pinned section with the model's move animation (no reset).
* Swipe left (trailing): **Delete** (red, trash), **Move** (indigo `KitTheme.indigo`, folder
  glyph), **Share** (blue, share glyph). Full swipe = Delete (moves to Recently Deleted).
* Long press -> context menu: Pin Note / Unpin Note, Share Note, Move Note, Delete (destructive).

Selection mode: rows indent by 40 pt and show a 22 pt selection circle (empty ring, or tint disc
with white check); top bar shows "Done" (prominent) and leading "Select All"/"Deselect All"; the
bottom toolbar shows "Move" (leading) and "Delete" (trailing, red; "Delete All" when nothing is
selected in Recently Deleted). Count text shows "2 Selected".

Gallery mode: two columns (est.) of cards, card width (393 - 2*16 - 12)/2 = 174.5 pt, preview
area 174.5 x 200 pt (est.) on `groupedRowBackground` with radius 12, showing the first ~8 lines
of the note at 70 % scale (est.); under the card the title (footnote semibold, 2 lines centred)
and the date (caption1 secondary). Same sections as the list. Tap opens; long press = same
context menu; no swipe actions in gallery.

Search:

* Typing filters live (debounce 150 ms est.), across **all** folders regardless of where the
  search started, case- and accent-insensitive, every word must match title or body.
* Results: section "Top Hits" (the 3 most recently edited title matches, est.) then "Notes" (the
  rest, by sort key). Rows show the folder line. The matched words are drawn semibold in label
  colour inside title and snippet; the snippet is taken from the first body line that contains a
  match.
* No result: centred "No Results" title3 + "Check the spelling or try a new search." subheadline
  secondary (our wording).
* Cancel clears the query, dismisses the keyboard, restores the list scroll position.

### 3.4 Recently Deleted

* Rows like the list, but line 2 shows the remaining days ("29 days") instead of the date.
  Footer text at the top of the list (footnote secondary): "Notes are removed permanently after
  30 days." (our wording).
* Notes deleted more than 30 days ago are purged on app start and once per day while running.
* Tapping a deleted note opens the editor read-only; any tap into the text shows an Alert
  "Recover Note?" / "Deleted notes cannot be edited. Recover it to make changes." / "Cancel",
  "Recover" (bold). Recover moves it back to its original folder (or "Notes" if that folder is
  gone) and makes it editable in place.
* Swipe left: **Delete** (red, permanent, no confirmation; full swipe allowed) and **Recover**
  (blue). Edit/Select mode bottom bar: "Recover All"/"Recover" and "Delete All"/"Delete" (Delete
  All asks via action sheet).

### 3.5 Editor

Layout:

| Element | Spec |
|---|---|
| Background | `KitTheme.background` (pure white / black), not grouped gray |
| Nav bar (reading) | back (folder name), trailing: share glyph, more glyph (three dots in a circle) |
| Nav bar (editing, keyboard up) | trailing: Undo glyph (curved arrow left), Redo glyph (curved arrow right, hidden when nothing to redo), share, **Done** (prominent, tint). Undo is disabled (secondary colour) when the stack is empty |
| Date line | first line of the scroll content, centred, caption1 12 secondary: "15 June 2026 at 11:25"; it is the note's **last-modified** time and updates after every save |
| Text insets | 16 pt left/right (est. reference uses about 16-20), 8 pt below the date line |
| Title line | the first line of a new note is styled Title (28 bold) automatically; pressing Return after it switches the next line to Body |
| Body | body 17, line height 1.3x (est. 22 pt) |
| Bottom inset | content can scroll until the caret is 8 pt above the keyboard accessory bar |

Paragraph styles (each line has exactly one; stored as markdown, see 3.7):

| Style | Font | Markdown |
|---|---|---|
| Title | 28 bold | `# ` |
| Heading | 22 bold | `## ` |
| Subheading | 17 semibold | `### ` |
| Body | 17 regular | plain |
| Monospaced | 15 mono (system monospace), tinted block background `tertiaryFill`, radius 6 | fenced with three backticks |
| Bulleted list | body; bullet glyph in tint at the indent | `- ` |
| Dashed list | body; en-dash glyph | `* ` (our mapping) |
| Numbered list | body; "1." numbers in label colour, auto-renumbered | `1. ` |
| Checklist | body; 22 pt circle | `- [ ] ` / `- [x] ` |

Inline styles: bold (`**`), italic (`_`), underline (`<u>..</u>`), strikethrough (`~~`).
Indent levels: up to 4, 24 pt per level (est.), stored as two spaces per level before the marker.

Keyboard accessory bar (44 pt high, chrome material, sits on top of the keyboard; when the
keyboard is hidden but the editor has focus it sits on the bottom inset):

| Slot | Item |
|---|---|
| 1 | **Aa**: opens the format panel |
| 2 | **Checklist** toggle (circle-with-lines glyph; tint fill when the caret line is a checklist) |
| 3 | **Bulleted list** toggle |
| 4 | **Table** (P2, hidden until implemented) |
| 5 | **Attach** (P2, hidden) |
| trailing | keyboard-dismiss chevron |

Format panel: replaces the keyboard area (same height as the keyboard, min 260 pt est.) with
a sheet-styled panel: header "Format" + close (x) button; row 1: horizontally scrolling chips
Title / Heading / Subheading / Body / Monospaced, the current one filled with tint; row 2: four
square toggles B / I / U / S (selected = tint fill, white glyph); row 3: list buttons bulleted /
dashed / numbered, then outdent / indent. Applying a paragraph style affects every line touched
by the selection; inline toggles wrap/unwrap the selection or, with an empty selection, set the
style for the next typed characters. The panel stays open after a choice; closing it brings the
keyboard back with the caret unchanged.

Checklists (the most used feature after plain typing):

| Aspect | Spec |
|---|---|
| Circle | 22 pt diameter, 1.5 pt stroke; unchecked stroke `tertiaryLabel` (gray); checked = filled tint disc with a white check mark 12 pt wide |
| Position | circle at the line's indent x, vertically centred on the **first text line** of the item; item text starts 30 pt (est.) after the circle's left edge |
| Line pitch | checklist paragraphs get 4 pt (est.) extra space above and below, so consecutive circles have at least 6 pt gap (22 pt circle in a pitch of >= 28 pt) |
| Hit target | 44 x 44 pt centred on the circle, clipped so neighbouring items' targets do not overlap (each target ends half-way to the next item) |
| Tap | toggles the item, `selection` haptic, circle fill scales from 0.6 to 1.0 on the bouncy spring; saving follows the normal autosave |
| Checked text | stays `label` colour, no strike-through (reference behaviour). (Tessera currently strikes and dims checked text: change, see task) |
| Return | on a non-empty item: new unchecked item after it (same indent). On an empty item: the line becomes Body (ends the list) |
| Backspace | at the start of an item's text: removes the circle (line becomes Body with the same text); a second Backspace joins with the previous line |
| Swipe on item | horizontal swipe right on an item's text >= 40 pt (est.) indents one level, left outdents; `selection` haptic; only when the gesture is clearly horizontal |
| Reorder | long press on the circle (400 ms est.) lifts the item; drag vertically to reorder within the checklist; `impact(medium)` on drop (P2) |
| More menu items | "Check All", "Uncheck All", "Move Checked to Bottom", "Delete Checked" (shown only when the note has checklist items) |
| Auto-sort | optional setting "Move checked items to the bottom automatically" (default off) |

Other editor behaviour:

* **Autosave** 500 ms after the last change, on leaving the page, on app backgrounding. The date
  line and the list update after each save. A new note exists only once it has non-whitespace
  text; a note emptied by the user is deleted (not trashed) when leaving.
* **Undo/Redo** per 2.6, also through Ctrl+Z / Ctrl+Shift+Z. Each format command (toggle bold,
  checklist, style) and each checklist tap is one undo step; implement edits through one
  document edit block so remove+insert undo together.
* **Tap on blank space** below the text puts the caret at the end; when the last line is a
  non-empty checklist item, tapping below it does **not** create a new item (the user presses
  Return for that).
* **Links** (http/https, e-mail) are detected and tinted; tap opens with the default handler
  when not editing (P2).
* **More menu** (three dots): Pin/Unpin, Move Note, Find in Note (P2: search bar with match
  count and up/down), Lines & Grids (out of scope), Delete (destructive). In Recently Deleted:
  Recover, Delete.
* **Share**: Kit share sheet; until the shell share service exists: Copy (plain text with
  markdown markers removed), Save to Files (markdown). Disabled targets are hidden, not greyed.
* **Large notes**: highlighting must stay incremental (per block); typing latency under 16 ms
  for a 5,000-line note (est. budget).
* **External change**: if the note file changes on disk while open and the user has no pending
  edits, reload silently keeping the caret line; with pending edits keep the user's text and
  write it (last writer wins), logging the conflict.

### 3.6 Transitions and motion (Notes)

| Transition | Motion |
|---|---|
| Push list -> editor | Kit page push (slide from right, under-page parallax 30 %, standard spring) |
| Compose | same push; keyboard requested after the push settles (Tessera uses 450 ms; keep it tied to `stack.busy` becoming false rather than a timer) |
| Row removal (delete/move) | height to 0 + fade, smooth spring; neighbours slide up |
| Pin/unpin | row moves between sections (model move), standard spring |
| Pinned section collapse | rows fold up (height spring smooth), chevron rotates |
| List <-> gallery | cross-fade 200 ms (est.) |

### 3.7 Data

Keep the current store (`$XDG_DATA_HOME/tessera/notes/`, one `<id>.md` per note, `index.json`).
Extend:

* `index.json` notes entries gain `"sortKeyEdited"` = existing `modified`; folders gain `"order"`
  (integer) for user ordering.
* Per-folder view settings in `index.json` under `"views": { "<folderId>": { "mode": "list" |
  "gallery", "sort": "edited" | "created" | "title", "desc": true, "group": true,
  "pinnedCollapsed": false } }`.
* Markdown mapping per the table in 3.5; unknown markdown is preserved verbatim.
* Mock mode (`TESSERA_MOCK=1`) keeps the 9 seeded notes and frozen clock (15 June 2026 12:00).

### 3.8 Accessibility (Notes)

Folder row: name "Home, 3 notes". Note row: "Weekend trip packing, pinned, 11:25, Passport and
tickets". Checklist circle: role checkbox, name = item text, checked state. Format toggles: role
button, checked state, names "Bold", "Italic", "Underline", "Strikethrough", "Checklist".

---

## 4. Reminders

### 4.1 Structure

```
Home (smart lists + my lists)  ->  List (smart or user)  ->  Details sheet (per reminder)
                                \->  List editor sheet (new list / list info)
```

### 4.2 Home

| Element | Spec |
|---|---|
| Top bar | trailing "Edit" |
| Search | Kit `SearchField` at the top of the scroll content; searching replaces the content with results grouped by list |
| Smart-list grid | 2 columns, gap 12 pt (est.), side margins 16 pt; tile height 80 pt (est.), radius 12 pt (est., card radius), fill `groupedRowBackground` |
| Tile content | icon disc 30 pt (est.) at (12, 12) with a white 17 pt glyph; count title1 28 bold at top-right (12 pt inset); name subheadline 15 semibold secondary at bottom-left (12 pt inset) |
| Smart lists | Today (blue, calendar glyph), Scheduled (red, calendar-with-clock glyph), All (dark gray `label` at 70 %, tray glyph), Flagged (orange, flag glyph), Completed (gray, check glyph). Order and visibility editable in Edit mode |
| Odd tile count | the last tile spans one column (left), not full width |
| "My Lists" header | title3 20 bold, label colour, 16 pt above the card (est.) |
| List rows | icon disc 28 pt (est.) in the list colour with a white glyph; name body; count subheadline secondary; chevron |
| Bottom toolbar | leading: "New Reminder" = filled plus-in-circle glyph 22 pt + text body semibold, tint; trailing: "Add List" text button |

Edit mode: tiles show a check circle (visible/hidden) and drag handles to reorder; user lists show
a red minus disc and reorder grips. Deleting a list asks "Delete List?" / "This will delete all
reminders in this list." / "Delete" (destructive), "Cancel".

New Reminder from Home creates the reminder in the default list (the first user list) via the
Details sheet in "New Reminder" mode (title field focused).

### 4.3 List screen

| Element | Spec |
|---|---|
| Title | large title in the **list colour** (smart lists: their tile colour) |
| Top bar | trailing more (three dots): Show/Hide Completed, Sort By (Manual, Due Date, Creation Date, Priority, Title), List Info (user lists), Select Reminders, Delete List (user lists, destructive) |
| Completed summary | when completed items are hidden and exist: a line under the title "3 Completed  ·  Clear" (subheadline secondary, "Clear" in tint; "Show" toggles visibility) |
| Rows | plain rows on the grouped background in a single card per section; separator inset to the text (x = 52 pt) |
| Row geometry | check circle 22 pt (est.) at x = 16, aligned to the first title line; text column from x = 52 pt; vertical padding 11 pt (est.); min height 44 pt |
| Title | body 17, wraps up to 3 lines (est.) |
| Priority | prefix "!", "!!", "!!!" in the list colour, followed by a space, same font as the title |
| Detail line | subheadline 15 secondary: notes first line (if any) on its own line; then a meta line: due text ("Today, 17:30", "Tomorrow", "Thu 3 Dec, 10:00"), repeat glyph if repeating, list name (only in smart lists), subtask summary ("1/4"); overdue due text in red |
| Flag | orange flag glyph 15 pt at the trailing edge, vertically centred on the title |
| Info button | while a row is being edited inline: circled "i" glyph in tint at the trailing edge (44 pt target) |

Check circle (differs from Notes):

* Unchecked: 1.5 pt ring, `tertiaryLabel`.
* Checked: ring in the list colour plus a **solid inner dot** in the list colour, 14 pt diameter
  (est.), no check mark. Completed title and detail turn secondary colour (no strike-through).
* Tap: `selection` haptic; the dot grows 0 -> 14 pt on the bouncy spring. If completed items are
  hidden, the row stays for **1.5 s** (est.) and then collapses (height to 0 + fade, smooth
  spring). Tapping again within that window un-completes and cancels the collapse.

Quick add / inline edit (the core flow):

1. Tapping the **empty area below the last row** (or the "New Reminder" footer row) inserts a
   new empty row at the end with an empty circle and focuses its title with the keyboard up.
2. Typing edits the row in place. A keyboard accessory bar (44 pt) offers: date (calendar
   glyph -> chips "Today", "Tomorrow", "This Weekend", "Date & Time..." which opens Details),
   flag toggle, and the info button.
3. **Return** commits the row and inserts another new row below it (rapid entry). Return on an
   empty new row, tapping elsewhere or scrolling ends adding; an empty new row is discarded.
4. Tapping an existing row's **title** puts it into the same inline edit mode (caret at tap
   position); the "i" button appears; tapping "i" opens the Details sheet.
5. Natural-language date hint (P1): while typing, phrases are recognised and offered as a chip
   above the keyboard ("Tomorrow at 17:00"); tapping the chip sets the due date and removes the
   phrase from the title. Recognised: today, tonight (21:00), tomorrow, this weekend (Sat 09:00),
   next week (Mon 09:00), weekday names (next occurrence), "at 5", "at 5pm", "at 17:30", "in N
   minutes/hours/days", explicit dates "3 Dec", "12/3". Never applied without the tap.

Row gestures:

* Swipe left: **Delete** (red), **Flag**/**Unflag** (orange), **Details** (gray). Full swipe =
  Delete with a 5 s Undo pill (existing).
* Swipe right: **Complete** (green, P1 once Kit has leading actions); full swipe completes.
* Long press: context menu Flag, Priority submenu, Due Date submenu (Today, Tomorrow, Next
  Weekend, Custom...), Move to List, Delete.
* Drag reorder (P2): long press 500 ms lifts the row; manual order is stored per list and used
  when "Sort By: Manual".

Smart list content:

| List | Content and grouping |
|---|---|
| Today | incomplete reminders due today or earlier. Sections: "Overdue" (header in red) then "Morning" (due time < 12:00 or date-only), "Afternoon" (12:00-17:59), "Tonight" (>= 18:00) (est. boundaries) |
| Scheduled | everything with a due date. Sections: "Overdue", "Today", "Tomorrow", then each day of the next 7 days by weekday name + date, then each later month ("January 2027") |
| Flagged | flagged incomplete, sorted by due date then creation |
| All | every incomplete reminder grouped by list; section headers in the list colour; each section ends with its own inline-add row |
| Completed | completed reminders grouped by completion day ("Today", "Yesterday", weekday, date), newest first |

Adding inside a smart list: Today -> due today (date only); Scheduled -> due today; Flagged ->
flagged; All -> into the list of the section tapped. The new reminder goes to the default list.

### 4.4 Details sheet

Sheet, large detent, title "Details" ("New Reminder" when creating), Cancel / Done (Add when new).
Works on a draft; Cancel drops it; Done writes and fires `notification(success)`.

| Group | Rows |
|---|---|
| 1 | Title (body, multi-line), Notes (multi-line, placeholder "Notes", grows to 6 lines then scrolls) |
| 2 | **Date** (icon tile red calendar, toggle; subtitle shows the chosen date in tint when on); when on and expanded: inline calendar (2.4). **Time** (icon tile blue clock, toggle; subtitle shows time); when on: time wheel (2.3). Turning Time on also turns Date on (today) |
| 3 | **Repeat** (only when Date is on): Never, Daily, Weekdays, Weekends, Weekly, Biweekly, Monthly, Every 3 Months, Every 6 Months, Yearly, Custom... (P2); **End Repeat**: Never / On Date |
| 4 | Flag (icon tile orange, toggle); Priority (menu: None, Low "!", Medium "!!", High "!!!") |
| 5 | List (shows colour dot + name, pushes a picker) |
| 6 | Subtasks (count, pushes a list where subtasks can be added, completed, deleted) |
| 7 | Delete Reminder (destructive, only when editing) |

Only one of the date calendar / time wheel is expanded at a time; tapping the row's subtitle
toggles its expansion. A repeating reminder, when completed, gets its next due date and stays
incomplete; the completed occurrence is recorded in Completed.

### 4.5 List editor sheet

Title "New List" / "List Info", Cancel / Done. Top: a large preview disc 80 pt (est.) in the
chosen colour with the chosen glyph (white, 40 pt), below it the name field (title2 22 bold,
centred, in the list colour, rounded fill `tertiaryFill`, radius 12). Then a card with the colour
swatches: 12 colours (red, orange, yellow, green, teal, blue, indigo, pink, purple, brown (est.),
gray, ...), 6 per row, 40 pt discs (est.), selected one with a 3 pt ring offset 3 pt. Then a card
of glyphs, 6 per row, 40 pt tiles (`tertiaryFill` discs), selected tile in a ring. Done is disabled
while the name is empty.

### 4.6 Notifications

Due reminders post a notification "Reminders" app name, title = reminder title, body = notes
first line or list name, actions "Mark as Completed" and "Snooze" (1 hour) (needs shell support;
existing request kit-reminders 7). Date-only reminders fire at 09:00. Tapping opens the app on the
reminder's list with the row highlighted (flash `pressedFill` for 600 ms est.).

### 4.7 Accessibility (Reminders)

Row: "Call the dentist, high priority, due yesterday 16:00, overdue, list Reminders, has notes".
Circle: role checkbox, name "Complete", checked state. Tiles: "Today, 5 reminders".

---

## 5. Calendar

### 5.1 Structure and zoom levels

Three levels connected by zoom transitions: **Year -> Month -> Day**. A list mode (month grid
plus agenda) is a toggle of the month level. Event detail is a pushed page; the editor is a
sheet. Level changes are one spring (`level` 0..2, smooth (0.45, 1.0) est.); every layer scales
and fades around the tapped element, so the back transition shrinks into the same element. This
already exists in Tessera and is kept.

Top bar (all levels): leading back to the parent level labelled with it ("2026" from a month,
"Nov" from a day); trailing: list-mode toggle (month level only), search (magnifier, P2), "+".
Bottom toolbar: leading "Today", centre "Calendars", trailing "Inbox" (out of scope, hidden).
All chrome buttons in the Calendar tint (red).

### 5.2 Year view

* Continuous vertical scroll through years (1970-2100 like today). Each year: header title1-ish
  34 bold (est.), red for the current year, 16 pt margin; a separator line under it.
* 3 columns x 4 rows of mini months, column width (393 - 32 - 2*12)/3 = 112.3 pt (est. gutter
  12). Mini month: name headline 17 semibold (red for the current month), then 6 rows of day
  numbers caption2 11 pt (est. 10 pt), no weekday header; today = red disc 16 pt (est.) with white
  number.
* Tap a mini month -> zoom into the month level (that month scrolled to top).
* Initial position: the current year at top.

### 5.3 Month view (default mode: compact grid)

| Element | Spec |
|---|---|
| Weekday header | pinned under the nav bar: 7 letters caption2 semibold secondary (weekend letters secondary at 60 %), 20 pt tall, hairline under it; first weekday from the locale |
| Scrolling | **continuous vertical scroll** of months, not horizontal pages. Each month starts with a month label row: abbreviated month (title3 20 semibold) placed above the column of its first day, red for the current month |
| Week row | height 64 pt (est.) in compact mode; hairline separator between weeks spanning the cells of that month only |
| Day number | 20 pt regular, centred horizontally, 8 pt from the row top; weekend numbers secondary colour |
| Other-month days | not drawn (blank); each month only shows its own days |
| Today | red disc 34 pt (est.) behind a white semibold number |
| Selected (not today) | `label`-colour disc (black in light, white in dark) with inverted number |
| Event marker | compact mode: one gray dot 6 pt (est.) under the number when the day has events (not one dot per calendar) |
| Tap day | selects it; a second tap on the selected day zooms into the day level. (Reference opens day on first tap; Tessera's select-then-open is acceptable in list mode only - in compact mode one tap opens the day) |

**List mode** (toggle in the top bar): the month grid shrinks to 44 pt rows (est.) showing only
the month containing the selection, coloured dots per calendar (max 3) under each number, and an
agenda of the selected day underneath (Tessera's current month screen). Swiping the grid
**vertically** pages months (snappy spring, projected endpoint); swiping the agenda scrolls it.
Agenda header: "Today, Monday, 30 November" (headline) with a chevron that opens the day.
Agenda row: time column 72 pt (est.) with start (subheadline label) and end (subheadline
secondary), a 4 pt colour bar radius 2, title headline, location subheadline secondary; repeat
glyph trailing. All-day rows show "all-day" in the time column. Swipe left: Delete. Long press:
Edit / Duplicate / Delete.

Transitions month -> day: the tapped day number zooms; the timeline fades in. Back from day ->
month: reverse, then the selected-day disc remains on the day that was shown.

### 5.4 Day view

| Element | Spec |
|---|---|
| Week strip | 7 cells under the nav bar: weekday letter caption2 secondary, date number 20 pt; selected = disc 34 pt (est.) in `label` colour (red if it is today), today unselected = red number. Height 56 pt (est.) |
| Week strip swipe | horizontal paging by whole weeks (snappy spring); the selected weekday is kept (Tuesday -> next Tuesday) |
| Day title | under the strip: "Monday, 30 November 2026" (footnote 13 semibold, est.), centred; hairline below |
| **All-day area** | **pinned** between the day title and the timeline; never scrolls with the hours. Each all-day event is a chip 24 pt high (est.), calendar colour fill at 20 % with a 3 pt bar, title footnote semibold. Up to 2 rows visible; with more, a "+N more" toggle expands the area (smooth spring) |
| Hour gutter | 56 pt wide (est.); hour labels caption1 12 secondary, right-aligned 8 pt before the grid, vertically centred on the hour line; "Noon" for 12:00 in 12-hour locales |
| Hour height | 50 pt (est.; Tessera uses 56, acceptable); half-hour lines are not drawn |
| Grid lines | hairline `separator` from the gutter to the right edge |
| Now indicator | red line 1 pt from the gutter edge to the right edge, red dot 7 pt (est.) at the left end; the **current time** in red caption1 semibold replaces the gutter label at that height, and an hour label closer than 12 pt to it is hidden. Only on today's page. Moves each minute |
| Event block | x from the gutter + 2 pt to the right edge - 4 pt (divided into columns for overlaps); fill = calendar colour at 18 % (light) / 32 % (dark) (est.); 3 pt solid bar on the left; radius 4 pt; title footnote 13 semibold, then time/location caption1 when the block is >= 40 pt; min block height 22 pt (15-minute events) |
| Past events | no dimming |
| Overlaps | events that overlap share the width in columns; each event takes the leftmost free column; widths extend to the right if no later overlap (Tessera `CalHelpers.layoutDay` already does columns) |
| Initial scroll | today: current time minus 1.5 h, clamped; other days: the first timed event minus 30 min, else 08:00 |
| Day swipe | horizontal swipe on the timeline pages to the previous/next day, follows the finger, snappy spring with projection; the week strip selection follows; vertical scroll position is kept across days |
| Tap event | push Event detail |
| Long press empty slot (P2) | creates a 1-hour "New Event" block snapped to 15 min at the finger, then drags with the finger (`selection` haptic per 15-min step); release opens the editor prefilled |
| Long press event (P2) | lift and drag to move in 15-min steps (`selection` per step), grab handles top/bottom to resize; release saves (repeating events ask "This Event Only / All Future Events") |
| Pinch (P2) | changes hour height between 30 and 150 pt around the pinch centre |

### 5.5 Event detail page

Pushed page, no large title. Content (16 pt margins):

1. Title title2 22 bold (wraps); location subheadline secondary under it.
2. Date block: "Monday, 30 Nov 2026" (body) and "from 10:00 to 11:00" (body secondary); for
   all-day "all-day"; multi-day "from Mon 30 Nov 10:00 to Tue 1 Dec 12:00". Repeat summary line
   ("Repeats every week") in secondary.
3. Inset card: Calendar (colour dot + name), Alert ("15 minutes before").
4. Notes card when notes exist (selectable text, links detected).
5. "Delete Event" destructive centred row at the bottom. Repeating events ask "Delete This Event
   Only" / "Delete All Future Events" / "Cancel"; non-repeating ask "Delete Event" / "Cancel".

Top bar trailing "Edit" opens the editor sheet.

### 5.6 Event editor sheet

Sheet, large detent, title "New Event" / "Edit Event", leading Cancel, trailing **Add** / **Done**
(prominent; disabled while the title is empty or the end is before the start).

| Group | Rows |
|---|---|
| 1 | Title (placeholder "Title", focused on open for new events), Location (placeholder "Location or Video Call") |
| 2 | All-day (toggle); **Starts** with date pill + time pill (2.4); **Ends** likewise; Time zone (P2) |
| 3 | Repeat (Never, Every Day, Every Week, Every 2 Weeks, Every Month, Every Year, Custom (P2)); End Repeat (Never / On Date, only when repeating) |
| 4 | Calendar (colour dot + name, pushes a picker) |
| 5 | Alert (None, At time of event, 5 minutes before, 10, 15, 30 minutes, 1 hour, 2 hours, 1 day, 2 days, 1 week before; for all-day: None, On day of event (09:00), 1 day before (09:00), 2 days before (09:00), 1 week before); Second Alert (appears once Alert is not None) |
| 6 | URL (P2), Notes (multi-line) |
| 7 | Delete Event (edit only, destructive) |

Rules:

* New event default: the selected day at the **next whole hour** after now if the day is today,
  else 09:00; duration 1 hour; calendar = default calendar; alert None.
* Moving **Starts** keeps the duration (end moves with it). Moving **Ends** before the start
  draws the end pills' text in red with strike-through, fires `notification(warning)` once and
  disables Add/Done until fixed.
* All-day on: time pills disappear (pills collapse with the smooth spring); end date is
  inclusive in the UI (stored exclusive in ICS as today).
* Cancel with changes: action sheet "Discard Changes" (destructive) / "Keep Editing". Dragging the
  sheet down with changes snaps it back and shows the same sheet. Without changes Cancel just
  closes.
* Editing one occurrence of a repeating event: on Done ask "Save for This Event Only" / "Save for
  Future Events" (P1; Tessera currently edits the whole series).

### 5.7 Calendars sheet

Medium/large sheet "Calendars", trailing Done. Rows: colour-filled check circle (filled when
visible, ring when hidden) + name + trailing info "i" (P2: name/colour editing, delete). Footer
buttons "Show All" / "Hide All". "Add Calendar" row (P2): name + colour grid like 4.5.

### 5.8 Alerts

Event alerts fire as notifications at the trigger time: title = event title, body = "10:00 -
11:00, Room 4" (est. format). Needs a shell scheduler while the app is closed (see SHELL-1).

### 5.9 Accessibility (Calendar)

Day cell: "Monday 30 November, today, 3 events". Event block: "Stand-up, 9:30 to 9:45, Room 4,
Work calendar". Week strip day: role button, selected state.

---

## 6. Clock

### 6.1 Structure

Tab bar with four tabs, tint orange: **World Clock** (globe glyph), **Alarms** (alarm-bell glyph),
**Stopwatch** (stopwatch glyph), **Timers** (timer glyph). The selected tab is remembered across
launches. Each tab keeps its own navigation state. Switching tabs is instant (no slide).

### 6.2 World Clock

| Element | Spec |
|---|---|
| Top bar | leading "Edit", trailing "+" (tint orange) |
| Local clock header | Tessera addition (keep): analog face for the device zone, date and zone name; it scrolls away with the list |
| City row | height 92 pt (est.); separator full-width minus 16 pt |
| Row line 1 | relative day + offset, subheadline 15 secondary: "Today, -5 h", "Tomorrow, +8 h", half-hour zones "+5.5 h" (our format "+5:30 h" also fine) |
| Row line 2 | city name title2-size 24 pt regular (est.), elided |
| Time | trailing, light weight, 54 pt (est.), tabular digits; 12-hour locales append AM/PM at 22 pt (est.) baseline-aligned |
| Tap row | toggles that row between digital time and a 64 pt analog face (Tessera addition, keep) |
| Update | every minute on the minute boundary (timer aligned to the next :00 second) |

Edit mode: leading red minus discs (tap reveals Delete), trailing reorder grips; drag to reorder
(the order persists in `clock.json`). Swipe left on a row also deletes (outside edit mode).

Add city sheet: large detent, title "Choose a City", search field focused with the keyboard up,
Cancel. List of all cities alphabetically with section index letters on the trailing edge (index
tap/drag jumps with `selection` ticks); search filters by city and country name prefix-of-word.
Tapping a city adds it at the end, `notification(success)`, dismisses the sheet. Cities already
present are shown disabled (secondary).

### 6.3 Alarms

| Element | Spec |
|---|---|
| Top bar | leading "Edit", trailing "+" |
| Next alarm line | Tessera addition (keep): footnote secondary "Next alarm in 49 min" |
| Alarm row | height 90 pt (est.); time 56 pt light (est.) + AM/PM 24 pt; below: label + repeat summary subheadline 15 ("Wake up, every weekday"; "Alarm" when no label; repeat omitted when Never) |
| Switch | trailing Kit `Toggle` (green) |
| Disabled alarm | time and text in secondary colour |
| Tap row | opens the editor sheet (outside edit mode too; reference behaviour on current releases) |
| Swipe left | Delete |
| Sort | by time of day (00:00 first) |

Repeat summary strings: Never -> nothing; all 7 -> "every day"; Mon-Fri -> "every weekday";
Sat+Sun -> "every weekend"; one day -> "every Monday"; otherwise short names in locale week
order separated by spaces ("Mon Wed Fri").

Editor sheet ("Add Alarm" / "Edit Alarm", Cancel / Save):

1. Time wheel, large variant (2.3): hour, minute (1-minute steps, cyclic), AM/PM column in
   12-hour locales; 24-hour locales show 00-23 two-digit hours. Default for a new alarm: the
   current time rounded **up** to the next minute (est.; Tessera uses 07:00 - acceptable).
2. Card: **Repeat** (value summary, pushes a page with seven rows "Every Monday" ... "Every
   Sunday" with checkmarks; Tessera's weekday chips are an acceptable compact alternative and may
   stay), **Label** (inline text field, placeholder "Alarm"), **Sound** (pushes a list of tones
   incl. "None"; P2), **Snooze** (toggle, default on).
3. "Delete Alarm" destructive row (edit only).

Saving fires `notification(success)`; an alarm whose time+repeat equals an existing one is
merged (no duplicates).

Ring screen (exists as `RingOverlay`; keep and match): always dark; current time 96 pt light
(est.) centred in the upper third; label title3 under it; **Snooze** as a large orange capsule
(height 56 pt est., width 60 % of the screen) in the middle when snooze is on; **Stop** as a
capsule at the bottom, or swipe up on the bottom bar (P2). Snooze = 9 minutes. Haptic pulse and
tone loop until stopped; auto-stop after 15 minutes (est.).

### 6.4 Stopwatch

| Element | Spec |
|---|---|
| Faces | two pages, swipe horizontally (snappy spring) or tap the face: **digital** and **analog**; page dots under the face; chosen page remembered |
| Digital | "00:00.00" (minutes:seconds.hundredths; "1:00:00.00" past an hour), 84 pt thin/light (est.), tabular digits, centred in the upper area (top 40 % of the screen, est.) |
| Analog | 300 pt (est.) dial, 60-second scale with labels every 5 s, orange second hand, blue lap hand (current lap) (est.), a 30-minute sub-dial in the upper half, digital time small (title3) under the centre |
| Buttons | two 80 pt (est.) round buttons, left and right, 16 pt from the edges, vertically between face and laps: a filled disc with a 2 pt ring separated by a 2 pt gap |
| Left button | stopped at 0: "Lap", disabled (secondary text); running: "Lap"; stopped > 0: "Reset". Fill `KitTheme.fill`-based gray, text label colour |
| Right button | "Start" (green text on green 20 % fill), "Stop" (red text on red 20 % fill) |
| Laps list | full width minus 16 pt margins, rows 44 pt, "Lap N" left, time right (body 17, tabular), hairline separators, newest on top; the **running lap** is the top row (label colour) |
| Best/worst | with >= 2 completed laps, the fastest completed lap is green and the slowest red; the running lap is never coloured |
| Precision | display refresh at the frame rate while visible; computations from a monotonic start timestamp, never accumulated ticks |
| Persistence | running state (start timestamp, accumulated time, laps) is saved; the stopwatch keeps running across app restarts (P1) |

Haptics: `impact(light)` on Start/Stop/Lap/Reset.

### 6.5 Timers

Layout top to bottom (scrolling page, large title "Timers"):

| Element | Spec |
|---|---|
| Duration wheel | large variant, three columns hours (0-23), minutes (0-59), seconds (0-59) with fixed unit labels ("hours", "min", "sec"); 216 pt; default last used duration (initially 0 h 5 min 0 s est.) |
| Buttons row | under the wheel: left "Cancel" round button (gray, disabled when no timer is running), right "Start" round button (green); 80 pt (est.) like the stopwatch. Start is disabled at 0:00:00 |
| Options card | **Label** (inline text, placeholder "Timer"), **When Timer Ends** (pushes a tone list incl. "Stop Playing"; P2) |
| Active timers | section listing every running or paused timer, newest first |
| Active row | remaining time light 48 pt (est.) tabular ("4:58" = M:SS under 1 h, "1:04:58" above), label (or the original duration "5 min") subheadline secondary; trailing 44 pt round button: pause (orange disc 20 % fill, orange pause glyph) / resume (green play), surrounded by a 3 pt progress ring that empties as time passes |
| Recents | section "Recents": previously started durations (max 10, est.), each with time + label and a trailing green play button that starts it immediately; swipe left to delete |

Behaviour:

* Start creates a timer, adds it to the active list (insert animation, standard spring), fires
  `impact(light)`, and keeps the wheel at the chosen value.
* Each active timer counts down from its end timestamp (wall clock), survives app restarts
  (existing), and when it reaches 0 shows the shared ring screen (6.3) titled with its label.
* Swipe left on an active timer: Delete. Tap an active row: expands to the full timer view (P2):
  280 pt progress ring (stroke 8 pt est., orange), remaining time 64 pt light in the centre,
  end time line ("bell 17:42") under it, Cancel / Pause buttons.
* Time text never jumps width (tabular digits / fixed digit boxes, Tessera `DigitsText`).

### 6.6 Accessibility (Clock)

City row: "New York, 4:41 PM, today, 5 hours behind". Alarm row: "6:45 AM, Wake up, every
weekday, on" with the switch as a separate checkbox. Stopwatch: live region announcing the time
only on Stop/Lap. Timer rows: "Tea, 3 minutes 12 seconds remaining, paused".

---

## 7. Calculator

### 7.1 Layout (portrait, basic)

Key grid: 4 columns x 5 rows plus the display above.

| Metric | Value |
|---|---|
| Side margin | 16 pt (est.) |
| Gap between keys | 12 pt (est.) both directions |
| Key diameter | (393 - 2*16 - 3*12) / 4 = 81.25 pt; keys are circles |
| Bottom of grid | 8 pt above the home-indicator inset |
| Display | right-aligned, 16 pt margins; main value light weight, max 88 pt, shrinks continuously to fit down to 40 pt, then switches to exponent notation |
| Expression line | above the value, the expression so far ("12 x 3 +"), 26 pt regular (est.) secondary, elided at the left |

Key layout (target, newest reference arrangement):

| Row | Col 1 | Col 2 | Col 3 | Col 4 |
|---|---|---|---|---|
| 1 | AC / delete | +/- | % | divide |
| 2 | 7 | 8 | 9 | multiply |
| 3 | 4 | 5 | 6 | minus |
| 4 | 1 | 2 | 3 | plus |
| 5 | **mode** (calculator glyph) | 0 | . (locale decimal) | = |

* The "0" key is a single circle (the double-width zero belongs to the older arrangement; Tessera
  currently has it - change, see task). The mode key opens a menu: "Basic", "Scientific" (radio),
  and later "Convert" (P2 toggle).
* History is a button at the top-left (list glyph, 44 pt), opening the history sheet.

Key colours:

| Kind | Light mode | Dark mode | Glyph |
|---|---|---|---|
| Digits, decimal, mode | dark gray, approx `#333333` (both modes; est.) | `#333333` | white, 38 pt regular |
| Functions (AC, +/-, %) | light gray `#A5A5A5` (dark mode) / `#D4D4D2` (light) (est.) | `#A5A5A5` | black, 32 pt medium |
| Operators (/, x, -, +, =) | `KitTheme.orange` | `KitTheme.orange` (dark variant) | white, 40 pt |
| Selected operator | white fill | white fill | orange glyph |

Pressed feedback (applies to all keys): highlight **immediately on touch down** (digits lighten to
about `#737373`, functions to `#D9D9D9`, operators to a pale orange, est.); confirm on lift only;
dragging off the key (with an extra 12 pt tolerance margin around it, est.) removes the highlight
and cancels; dragging back on restores it. After release the highlight fades out over 300 ms
(est.; the only eased animation here, because it is a colour, not motion). `impact(light)` on
touch down is acceptable but must be subtle; no haptic on cancel.

### 7.2 Entry semantics

* **Digits**: up to 15 typed digits (Tessera choice; the reference basic mode allows 9 in
  portrait), grouping separators while typing, leading zero rules ("0" then "5" -> "5"; "." first
  -> "0.").
* **AC / delete key**: shows a **delete-left glyph** while a number is being typed (entry
  non-empty and not just "0"); tapping it deletes the last typed digit. When the entry is empty
  or after a result, the key shows **AC** and clears everything (pending operation, expression).
  After an operator has been pressed and before a new digit, the key shows AC; pressing it clears
  all. (Classic behaviour with a "C" label that clears only the entry is acceptable as an
  alternative; pick one and test it.)
* **Operators** bind with precedence (x and / before + and -): `2 + 3 x 4 =` -> 14. Pressing an
  operator highlights it until the next digit; pressing another operator replaces it.
* **=** evaluates; repeated **=** repeats the last operation (`2 + 3 = =` -> 8). Pressing a digit
  after a result starts a new calculation; pressing an operator continues from the result.
* **%**: alone divides by 100; after `a +` or `a -`, `b %` means b percent of a (`200 + 10 % =`
  -> 220); after x or / it is b/100.
* **+/-** negates the entry (or the result); with an empty entry after an operator it starts a
  "-0" entry.
* Errors (divide by zero, domain errors) show "Error" (the display shakes: 3 oscillations, spring
  (0.28, 0.3), and `notification(error)`); any digit or AC recovers.
* Exact decimal arithmetic (existing `engine.js`): `0.1 + 0.2 = 0.3`.

### 7.3 Display gestures

* **Swipe to delete**: a horizontal swipe on the display (either direction) deletes **one** digit
  per gesture. Recognise when |dx| >= 24 pt (est.) and |dx| > 2|dy| before lift; delete at
  recognition, `selection` haptic; further movement in the same gesture does nothing. The number
  does not slide with the finger (Tessera's follow-the-finger offset can stay as a 1:1 nudge of at
  most 8 pt with rubber-banding, est.; it must spring back with the interactive spring). Swipes
  do nothing while showing a result or Error.
  (Tessera currently deletes one digit every 36 pt of the same drag - change to one per swipe.)
* **Long press** (500 ms) on the display shows a small edit callout above the number with "Copy"
  and "Paste" (Paste only when the clipboard holds a number). Copy puts the plain number (no
  grouping) on the clipboard and shows a "Copied" pill for 1.2 s.

### 7.4 Scientific mode

Selected from the mode menu (Tessera's current "fx" toggle becomes this menu entry). The basic
keys compress from circles to capsules (key height 54 pt, est.) and a 5 x 4 scientific panel
slides in above them: ( ) x^2 x^3 x^y / 1/x sqrt cbrt y-root x! / sin cos tan ln log / 2nd pi e
Rand Deg|Rad. "2nd" swaps to asin acos atan e^x 10^x and shows in operator colours while active.
Animation: the keypad height and the panel height share the smooth spring; the display moves up
accordingly. Deg/Rad state is shown as a small label left of the expression line. Mode persists.

### 7.5 History sheet

Sheet medium/large titled "History", leading "Clear" (destructive, asks nothing), trailing Done.
Rows newest first: expression (subheadline secondary) above result (title2 22 regular); grouped
by day ("Today", "Yesterday", dates). Tap inserts the result as the current entry and dismisses.
Swipe left deletes one entry (P2). Max 100 entries (est.). Persisted (existing ini).

### 7.6 Accessibility (Calculator)

Keys: role button, names "seven", "decimal point", "divide", "multiply", "minus", "plus",
"equals", "all clear", "delete", "plus minus", "percent", "mode". The selected operator reports
"selected". The display is a live region: announce the value after "=" and after AC, not after
every digit.

---

## 8. Current Tessera vs spec

All five apps start in mock mode without QML warnings and their QML tests pass on the prebuilt
trunk binaries (notes 20/20, reminders 15/15, calendar 16/16, clock 20/20, calculator 22/22).
Observations below come from `apps/tools/app-shot.sh` runs (software and `--gl`) and the code.

### 8.1 Broken now (observed by running)

1. **Notes editor shows the wrong date.** `apps/notes/qml/EditorPage.qml` initialises
   `dateLong: NoteStore.nowLong()` and only updates it after a save. Opening "Weekend trip
   packing" (last edited 11:25) shows "15 June 2026 at 12:00" (the mock "now"). Verified:
   `{"expect":{"objectName":"editorDate","property":"text","value":"15 June 2026 at 11:25"}}`
   fails with '15 June 2026 at 12:00'. Expected: the note's modified time until it is edited.
2. **Notes checklist circles collide.** In the editor, checklist items are placed at body line
   pitch (~21 pt) while the circles are 22 pt: consecutive circles touch, and the 44 pt hit
   areas (`CheckCircle` width 44, height = line height) of neighbours overlap, so a tap between
   items can toggle the wrong one. Screenshot: Weekend trip packing editor.
3. **Red fringe on rounded card corners.** Every inset card whose rows use Kit `SwipeActions`
   shows a faint red arc at its rounded corners at rest (Clock alarms, world clock, timers;
   Calendar agenda). Seen in software and GL renders. Cause: `apps/kit/qml/SwipeActions.qml`
   keeps the action `Row` (red Delete with matching corner radius) visible behind the row face at
   offset 0; the anti-aliased face edge lets it through.
4. **Calendar all-day events disappear in the day view.** `DayTimeline.qml` puts the all-day
   chips inside the scrolling timeline content; the view opens scrolled to ~08:00, so all-day
   events ("Grandma visiting" on 30 Nov) are not visible at all unless the user scrolls to the
   top. Expected: a pinned all-day area.
5. **Calendar now-line has no time label and covers event titles.** The red line at 09:41 runs
   through "Stand-up"'s title and the gutter shows no current time; the "10 AM" label stays even
   when it collides. Expected per 5.4.
6. **Calculator operators are purple.** `CalcKey.qml`/`CalculatorView.qml` use
   `KitTheme.indigo` as the accent, while its README (and the reference) uses an orange/amber
   operator colour.
7. **Reminders inline add loses typing when tapping empty space.** In a list, tapping the empty
   area below the "New Reminder" row does nothing; text typed afterwards goes nowhere. Only the
   footer row itself starts adding. Expected: empty-area tap starts a new row (4.3).

Software-renderer-only (not reproducible with `--gl`, so not counted as broken on device):
Clock Timers progress rings (`Shape`) draw above the tab bar when scrolled under it.

### 8.2 Notes

Exists and is good: folders with counts, All Notes, Recently Deleted (restore, delete forever,
empty), list with Pinned + date sections, search, trailing swipe actions, long-press menu,
gallery, editor with markdown highlighting, title line, bullets, round checklist boxes, format
bar (heading, bold, italic, bullets, checklist), Return continuation, autosave, move/share sheets.

Wrong:
* Date header (8.1-1); checklist pitch and hit targets (8.1-2).
* Checked checklist items are struck through and dimmed (reference keeps the text unchanged).
* Notes tint is the system blue (checkbox fill, bullets, caret, bar buttons); spec: yellow tint.
* Folder/compose glyph colours blue; All Notes uses an orange tile icon and folders yellow
  tiles (settings-style tiles) instead of plain tinted glyphs.
* Search is scoped to the current folder (`NoteStore::rebuild` applies the folder filter to the
  search); spec: search always covers all notes and shows the folder line.

Missing: leading swipe (pin), selection mode, sort/group options, remembered view mode,
pinned-section collapse, folder reorder/edit mode, 30-day purge and day counter, recover-on-edit
alert, undo/redo buttons, paragraph styles beyond heading (subheading, mono), numbered/dashed
lists, underline/strike, indent, format panel, check-all/uncheck-all/move-checked, find in note.

### 8.3 Reminders

Exists: home tiles (Today, Scheduled, Flagged, All, Completed) with counts, My Lists with
colours/icons, list pages with Overdue/Today sections, animated check circles that complete and
then disappear, inline add via the footer row, details sheet (notes, date via inline calendar,
time via steppers, flag, priority segmented, list, subtasks), swipe actions, context menu,
search, list editor, undo pill, notifications while the app runs.

Wrong:
* Tapping a row opens the Details sheet; spec: inline title edit, "i" opens details.
* Completed circle is a filled disc with a check mark in the app accent; spec: list-colour ring
  plus inner dot.
* Large titles are not tinted with the list colour (README TODO).
* Time selection uses hour/minute steppers (`TimePicker.qml`); spec: wheel.
* Priority is a segmented control in the sheet; spec: menu (acceptable to keep, P2).
* Tiles are 2 x 3 with Completed alone; order not editable.

Missing: empty-area tap to add (8.1-7) (Return already chains new rows from the footer), accessory bar with
date chips, natural-language hint, repeat, completed summary line ("N Completed · Clear"),
Scheduled grouping by day, All grouped by list, time-of-day groups in Today, sort options,
leading swipe (complete), drag reorder, notification actions.

### 8.4 Calendar

Exists: year/month/day zoom levels on one spring (interruptible), month grid with coloured
dots and agenda below, day timeline with overlap columns and a now line, week strip, event
detail page, event editor sheet with date/time wheels, repeat, alert, calendar choice, recurring
delete choices, calendars visibility sheet, ICS storage with RRULE expansion, `upcoming.json`.

Wrong:
* All-day area scrolls away (8.1-4); now-line label (8.1-5).
* Month level pages **horizontally** and always shows the agenda (this equals the reference's
  list mode); the compact continuous vertical month scroll is missing.
* Month grid draws the neighbouring months' days (faded) in leading/trailing cells; spec: blank.
* Year view matches the spec closely (vertical years, red current year/month, today disc); the
  hidden back button at year level is correct.
* Editor shows Starts/Ends as text + full date-time wheels; spec: compact pills with inline
  calendar or time wheel; wheel band is three separate pills instead of one band.
* New event default start is a fixed 10:00 on the selected day; spec: next whole hour (today).

Missing: end-before-start validation UI, discard-changes guard, second alert, end repeat,
"this event only" edits, list-mode toggle, search, drag-to-create/move, pinch zoom, calendar
add/edit UI, alert notifications.

### 8.5 Clock

Exists: four tabs, world clock with relative day/offset and analog flip, city picker with search,
alarm list with switches and next-alarm line, alarm editor (wheels, weekday chips, label, snooze),
ring overlay with snooze/stop, systemd user timers for closed-app alarms, stopwatch with digital
and analog faces, laps with best/worst colouring, timers with wheels, multiple timers with
progress rings, pause/resume.

Wrong:
* Tint is blue (tab selection, bar buttons); spec: orange.
* Timers page: single centred Start inside the wheel card, no Cancel; times shown as "04:58"
  (leading zero); the label row shows a default "Timer"; no Recents.
* Alarm rows already open the editor on tap (matches spec); the editor's default time is a fixed
  07:00 (acceptable).

Missing: world clock reorder, sound pickers, stopwatch persistence across restarts, alarm
duplicate merge, timer full view, Recents.

### 8.6 Calculator

Exists: correct precedence engine with exact decimals, repeat equals, percent semantics,
operator highlight (inverted), expression line, shrinking display with grouping, swipe delete,
long-press copy/paste, scientific panel with 2nd and Deg/Rad, history sheet with persistence,
error shake.

Wrong:
* Operator colour indigo (8.1-6).
* Double-width 0 and an "fx" toggle button; spec: single 0 + mode key, history at top-left.
* Swipe deletes one digit per 36 pt of a continuous drag; spec: one digit per swipe.
* Clear key: "C" only while typing and AC after an operator; spec: delete glyph while typing.
* Key press feedback is a spring "wash" overlay with `selection` haptic on press; spec:
  immediate highlight, fade-out on release, slide-off cancel with tolerance margin.
* Long press opens the full blurred context menu; spec: small Copy/Paste callout.

### 8.7 Shared / Kit

* No shared wheel picker, date pill or inline calendar: three local copies diverge.
* `SwipeActions`: trailing only; no full-swipe expansion feedback; corner fringe (8.1-3).
* No settable per-app tint (`KitTheme.accent` is fixed blue).
* Notes keeps local `SwipeRow`/`NoteListView` copies of Kit components (kit-notes requests 1-2).

---

## 9. Implementation tasks

Each task touches **one** directory. Kit tasks are for the Kit owner (`apps/kit`); app agents
keep local fallbacks until they land (APPS-AGENTS.md rule 2). Acceptance checks name the tests to
add, the screenshots to commit (`apps/<app>/screens/`, light + dark) and `app-shot.sh` expect
steps (exit 6 on mismatch).

### P0 (broken or core to feel)

**NOTES-1 (apps/notes, S) Editor date line shows the note's modified time.**
Initialise `dateLong` from `NoteStore.info(noteId).dateLong` for existing notes; keep "now" only
for a new note; refresh after each flush.
Accept: new test `test_editorDateIsModifiedTime` (open seeded note, compare with the row date;
type, wait 600 ms, expect the frozen now). Script:
`[{"tap":[200,125]},{"wait":900},{"tap":[200,250]},{"wait":900},{"expect":{"objectName":"editorDate","property":"text","value":"15 June 2026 at 11:25"}}]`.

**NOTES-2 (apps/notes, M) Checklist geometry and hit targets.**
Add paragraph spacing to checklist blocks (MarkdownHighlighter/QTextBlockFormat top/bottom
margins 4 pt) so the pitch is >= 28 pt; circle 22 pt aligned to the first text line; hit areas
44 pt wide, height limited to the block's own height; checked text unchanged (no strike/dim);
circle fill in the Notes tint (local token until KIT-1); `selection` haptic + bouncy fill.
Accept: test `test_checklistTargetsDoNotOverlap` (adjacent `checkBox` items: y-ranges disjoint,
pitch >= 28); test `test_tapBetweenItemsTogglesNearest`; screenshots `editor-checklist.png`,
`editor-checklist-dark.png`.

**KIT-0 (apps/kit, S) SwipeActions: no action colour at rest.**
Hide the action row (`visible: revealed > 0.5`) and clip action corners to the card; same fix in
`apps/notes/qml/SwipeRow.qml` is done by the Notes owner separately (NOTES-5).
Accept: kit test asserting `swipeAction_*` items are invisible at offset 0; GL screenshot crop of
a card corner shows no red pixels (`apps/clock` alarms with `--gl`).

**CAL-1 (apps/calendar, M) Pinned all-day area and now-line label.**
Move all-day chips out of the timeline Flickable into a fixed area above it (2 rows + "+N more"
expander); now-line: red dot 7 pt, current time label in the gutter, hide colliding hour labels;
event titles stay readable (line drawn above blocks but block title text not obscured: draw the
line with 1 pt and leave titles legible, or offset the label).
Accept: test `test_allDayVisibleWhenScrolled` (open 30 Nov, timeline at 08:00, `allDayChip`
visible and inside the viewport); test `test_nowLabelHidesHourLabel`; screenshots `day-light.png`,
`day-dark.png` regenerated; script
`[{"tap":[84,346]},{"wait":1200},{"expect":{"objectName":"allDayChip","property":"visible","value":true}}]`.

**CALC-1 (apps/calculator, S) Operator colour and key press feedback.**
Operators `KitTheme.orange` (selected = white fill, orange glyph); immediate highlight on press,
300 ms fade on release, 12 pt drag-off tolerance with cancel; keep exact semantics.
Accept: test `test_keyCancelsWhenDraggedOff` (press on "7", move 40 pt away, release: display
unchanged), `test_keyHighlightImmediate`; screenshots `main-light.png`, `main-dark.png`,
`operator-selected.png`.

**REM-1 (apps/reminders, M) Inline quick add and inline title edit.**
Tap empty area under the list = new row in edit mode; Return commits and opens the next row;
empty row discarded on blur; tapping a row title edits inline with an "i" button that opens
Details; checkbox and swipe unchanged.
Accept: tests `test_tapEmptyAreaAddsRow`, `test_returnChainsNewRows` (type "A", Return, "B",
Return, Return -> two reminders), `test_tapTitleEditsInline` (Details sheet not opened),
`test_infoButtonOpensDetails`; script
`[{"tap":[200,513]},{"wait":900},{"tap":[200,760]},{"type":"Buy milk"},{"key":"Return"},{"wait":500},{"expect":{"objectName":"reminderView","property":"count","value":8}}]`
(adjust the count to the seed).

**NOTES-3 (apps/notes, M) Undo/Redo while editing.**
Undo and Redo bar buttons (shown while the editor has focus) driven by the document's undo
stack; format commands and checkbox taps are single steps (apply edits in one edit block via
`NoteOps` C++ helper); typing groups break after 1 s pause or newline.
Accept: tests `test_undoFormatIsOneStep` (bold then undo restores text and selection),
`test_undoCheckboxToggle`, `test_redo`; screenshot `editor-editing.png`.

### P1

**KIT-1 (apps/kit, S) Per-app tint.** `AppWindow.tint` (default `KitTheme.blue`) read by
`NavButton`, `TabBar` selection, `SearchField` caret, `Toggle`? (no, stays green), `ListRow`
checkmark, `SwipeActions` default; expose `KitTheme.tint` bound to it. Accept: kit test that a
`NavButton` inside an `AppWindow { tint: KitTheme.orange }` paints orange; kitgallery screenshot.

**KIT-2 (apps/kit, L) WheelPicker, TimeWheel, DateWheel, DatePill, InlineCalendar** per 2.3/2.4
(single band across columns, cyclic columns, projection + spring snap, selection haptics,
large variant, unit labels, accessibility). Accept: tests for drag/flick/tap-to-row/cyclic wrap/
haptic count/no binding loops; kitgallery screenshots `wheels.png`, `date-pill.png`.

**KIT-3 (apps/kit, M) SwipeActions leading actions and full-swipe feedback** per 2.5 (axis
lock, 50 % threshold expansion with `impact(medium)`, one open row per list helper). Accept:
tests `test_leadingActions`, `test_fullSwipeExpandsAndCommits`, `test_verticalDragScrolls`.

**NOTES-4 (apps/notes, L) Paragraph styles and format panel.** Title/Heading/Subheading/Body/
Monospaced, bulleted/dashed/numbered lists with renumbering, underline and strikethrough, indent
levels, the format panel replacing the keyboard (3.5), accessory bar layout. Markdown mapping
per 3.5 with round-trip tests in `tst_notestore.cpp` (`test_markdownRoundTripStyles`). Accept:
QML tests for each style button and renumbering after deleting an item; screenshots
`format-panel.png`, `format-panel-dark.png`, `editor-styles.png`.

**NOTES-5 (apps/notes, M) Note list interactions.** Leading pin swipe (local until KIT-3),
selection mode with Move/Delete, sort/group menu, per-folder remembered view mode, collapsible
Pinned section, search across all folders with match highlighting and "Top Hits"; fix the
local `SwipeRow` corner fringe like KIT-0. Accept: tests `test_swipeRightPins`,
`test_selectAndMove`, `test_sortByTitle`, `test_viewModePersists`, `test_searchAllFolders`;
screenshots `select.png`, `sort-menu.png`.

**NOTES-6 (apps/notes, M) Recently Deleted lifecycle.** Day counter rows, 30-day purge on start
and daily, recover-on-edit alert, Recover swipe, Recover All / Delete All. Accept: store tests
`test_purgeAfter30Days`, `test_recoverToMissingFolder`; QML `test_editDeletedAsksRecover`;
screenshot `trash.png` refreshed.

**NOTES-7 (apps/notes, S) Notes tint and folder glyphs.** Yellow tint for glyphs/checkboxes/
caret, darkened text tint in light mode; plain tinted folder glyphs instead of tiles. Accept:
screenshots `folders.png`, `folders-dark.png`, `list.png` refreshed and inspected.

**REM-2 (apps/reminders, M) List look: tinted titles, ring-and-dot completion, completed
summary.** Large title in list colour (local until Kit tinted title), ring+dot circle in list
colour, 1.5 s collapse with cancel-on-retap, "N Completed · Clear / Show" line. Accept: tests
`test_completeThenUndoWithinDelay`, `test_clearCompleted`; screenshots `list-home.png`,
`list-home-dark.png`, `complete-mid.png`.

**REM-3 (apps/reminders, M) Smart list grouping.** Today (Overdue/Morning/Afternoon/Tonight),
Scheduled (by day then month), All (by list with per-section add), Completed (by completion
day). Store queries + C++ tests (`test_scheduledGroups`, `test_todayDayparts`), QML test for
section headers; screenshots `today.png`, `scheduled.png`, `all.png`.

**REM-4 (apps/reminders, M) Repeat and wheel time.** Repeat options + End Repeat in Details;
completing a repeating reminder advances it; replace the stepper `TimePicker` with a wheel
(local copy until KIT-2). Accept: C++ `test_repeatAdvancesOnComplete` (weekdays across a
weekend, monthly on the 31st), QML `test_timeWheelSetsTime`; screenshot `details-repeat.png`.

**REM-5 (apps/reminders, M) Accessory bar and natural-language hint.** Date chips (Today,
Tomorrow, This Weekend, Date & Time), flag toggle, info; phrase parser in C++ with unit tests
(`test_parseTomorrowAt5pm`, `test_parseWeekday`, `test_parseInTwoHours`, `test_noFalsePositive`
for "Read 5 books"). Accept: QML test tapping the suggestion chip sets the due date and strips
the phrase; screenshot `quick-add-hint.png`.

**CAL-2 (apps/calendar, L) Compact month mode with vertical scroll.** Continuous vertical month
list (ListView of months, lazy), month labels at the first-day column, blank other-month cells,
one gray dot per day with events, one tap opens the day; list-mode toggle keeps the current
month+agenda screen, paged vertically. Accept: tests `test_monthScrollsVertically`,
`test_tapOpensDayInCompactMode`, `test_listModeToggle`; screenshots `month-compact-light.png`,
`month-compact-dark.png`, `month-list-light.png`.

**CAL-3 (apps/calendar, M) Editor pills and validation.** Date/time pills with inline calendar or
time wheel (local until KIT-2), next-whole-hour default, end-before-start strike + disabled Add,
discard-changes action sheet (also on drag-down), Second Alert, End Repeat. Accept: tests
`test_defaultStartNextHour`, `test_endBeforeStartDisablesAdd`, `test_cancelWithChangesAsks`,
`test_secondAlertSaved`; screenshots `editor-pills.png`, `editor-calendar-open.png`.

**CAL-4 (apps/calendar, M) Edit a single occurrence.** "Save for This Event Only / Future
Events" choice; this-only writes an override VEVENT with `RECURRENCE-ID` (store + ICS writer);
future splits the series with `UNTIL`. Accept: `tst_icalendar.cpp` cases
`test_overrideOccurrence`, `test_splitSeriesFuture`; QML test through the sheet.

**CLK-1 (apps/clock, S) Orange tint and time formats.** Orange bar buttons/tab selection (local
until KIT-1); timer remaining "M:SS"/"H:MM:SS" without leading zero. Accept: tests
`test_timerFormat` (299 s -> "4:59", 3900 s -> "1:05:00"), `test_tabSelectionUsesTint`;
screenshots `alarms-light.png`, `alarms-dark.png`.

**CLK-2 (apps/clock, L) Timers page layout.** Wheel with unit labels, Cancel/Start round
buttons under the wheel, Label + When Timer Ends card, active timers with ring-around-button
rows, Recents with one-tap restart, persistence of recents. Accept: tests
`test_startAddsActiveRow`, `test_cancelStopsNewest`, `test_recentRestarts`; screenshots
`timers-light.png`, `timers-dark.png`, `timers-running.png`.

**CLK-3 (apps/clock, M) World clock edit mode reorder** (drag grips, persisted order) and
disabled already-added cities in the picker. Accept: tests `test_reorderCities`,
`test_pickerDisablesExisting`; screenshot `world-edit.png`.

**CLK-4 (apps/clock, S) Stopwatch persistence.** Save start timestamp/accumulated/laps; resume
after restart. Accept: C++ test with a fake clock; QML test recreating `StopwatchPage`.

**CALC-2 (apps/calculator, M) Key layout, delete key and swipe semantics.** Single-width 0 +
mode key with Basic/Scientific menu (fx toggle removed), history button top-left, delete-left
glyph while typing, one digit per swipe gesture (24 pt, 2:1 axis), small Copy/Paste callout.
Accept: tests `test_deleteKeyRemovesDigit`, `test_oneDigitPerSwipe` (one long drag of 150 pt
deletes exactly one digit), `test_modeMenuOpensScientific`; screenshots `main-light.png`,
`main-dark.png`, `scientific-light.png`, `copy-callout.png`.

**SHELL-1 (shell, L; core-request, not app work) Scheduled alerts while apps are closed.**
A shell-owned scheduler that apps register one-shot/recurring alerts with (Clock alarms and
timers, Reminders due dates, Calendar alerts), wakes the app or posts the notification with
actions, and survives restarts; Clock's systemd units become a fallback. Filed through
`docs/core-requests/kit-clock.md` / `kit-reminders.md` / `kit-calendar.md`; app tasks only consume
it.

### P2

**NOTES-8 (apps/notes, M)** Checklist extras: check/uncheck all, move/delete checked, swipe to
indent, long-press reorder, auto-sort setting. Tests per action; screenshot `checklist-menu.png`.

**NOTES-9 (apps/notes, M)** Find in note, link detection/opening, folder edit mode with reorder.

**REM-6 (apps/reminders, M)** Drag reorder (manual sort), leading Complete swipe (after KIT-3),
home Edit mode (tile order/visibility), sort menu.

**CAL-5 (apps/calendar, L)** Day view direct manipulation: long-press to create, drag to move,
resize handles, pinch hour height; 15-min snapping with selection haptics.

**CAL-6 (apps/calendar, M)** Search (events by title/location/notes, upcoming first) and
calendar add/edit UI (name, colour, delete).

**CLK-5 (apps/clock, M)** Alarm Repeat list page, Sound and When Timer Ends tone pickers,
alarm duplicate merge, full-screen timer view.

**CALC-3 (apps/calculator, S)** History grouping by day and swipe-to-delete entries; screen
reader names and live-region announcements.

### Task summary

| ID | Module | Priority | Size | Spec |
|---|---|---|---|---|
| NOTES-1 | apps/notes | P0 | S | 3.5 date line |
| NOTES-2 | apps/notes | P0 | M | 3.5 checklists |
| KIT-0 | apps/kit | P0 | S | 2.5 corner rendering |
| CAL-1 | apps/calendar | P0 | M | 5.4 |
| CALC-1 | apps/calculator | P0 | S | 7.1 |
| REM-1 | apps/reminders | P0 | M | 4.3 quick add |
| NOTES-3 | apps/notes | P0 | M | 2.6, 3.5 |
| KIT-1 | apps/kit | P1 | S | 2.2 |
| KIT-2 | apps/kit | P1 | L | 2.3, 2.4 |
| KIT-3 | apps/kit | P1 | M | 2.5 |
| NOTES-4 | apps/notes | P1 | L | 3.5 styles |
| NOTES-5 | apps/notes | P1 | M | 3.3 |
| NOTES-6 | apps/notes | P1 | M | 3.4 |
| NOTES-7 | apps/notes | P1 | S | 2.2, 3.2 |
| REM-2 | apps/reminders | P1 | M | 4.3 |
| REM-3 | apps/reminders | P1 | M | 4.3 smart lists |
| REM-4 | apps/reminders | P1 | M | 4.4 |
| REM-5 | apps/reminders | P1 | M | 4.3 step 5 |
| CAL-2 | apps/calendar | P1 | L | 5.3 |
| CAL-3 | apps/calendar | P1 | M | 5.6 |
| CAL-4 | apps/calendar | P1 | M | 5.6 |
| CLK-1 | apps/clock | P1 | S | 2.2, 6.3, 6.5 |
| CLK-2 | apps/clock | P1 | L | 6.5 |
| CLK-3 | apps/clock | P1 | M | 6.2 |
| CLK-4 | apps/clock | P1 | S | 6.4 |
| CALC-2 | apps/calculator | P1 | M | 7.1-7.4 |
| SHELL-1 | shell | P1 | L | 4.6, 5.8, 6.3 |
| NOTES-8 | apps/notes | P2 | M | 3.5 checklists |
| NOTES-9 | apps/notes | P2 | M | 3.2, 3.5 |
| REM-6 | apps/reminders | P2 | M | 4.2, 4.3 |
| CAL-5 | apps/calendar | P2 | L | 5.4 |
| CAL-6 | apps/calendar | P2 | M | 5.1, 5.7 |
| CLK-5 | apps/clock | P2 | M | 6.3, 6.5 |
| CALC-3 | apps/calculator | P2 | S | 7.5, 7.6 |
