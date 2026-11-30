# Kit requests from the Contacts app

Contacts carries local copies of the pieces below (`apps/contacts/qml/`) and will switch to the
Kit versions once they land.

## 1. `GroupedListView`: section header goes stale (bug)

**What:** after a far jump (`positionViewAtIndex`) and moving back, the section headers show the
wrong letters (e.g. "P" above the C group). The section delegate in `GroupedListView.qml` declares
`required property string section`; ListView reuses its section items and does not update a required
property on reuse, while the injected `section` context property is updated.

**Fix:** in `section.delegate`, drop `required property string section` and read the context
property (`readonly property string sectionText: section`, use it for the label and the height).
Local copy: `apps/contacts/qml/ContactList.qml`.

## 2. `SwipeActions`: TypeError when a row is destroyed (bug)

**What:** `SwipeActions.qml:74` (`height: parent.height` of the action button delegate) logs
`TypeError: Cannot read property 'height' of null` whenever a row is destroyed (list teardown,
delegate recycling, page pop). Qt tests fail on any QML warning.

**Fix:** `height: parent ? parent.height : 0`. Local copy: `apps/contacts/qml/SwipeRow.qml`.

## 3. `KitIcon` ignores Flickable / Item `clip` (bug)

**What:** `KitIcon` (curve-rendered `Shape`) is not clipped by an ancestor with `clip: true`, so
icons in a scrolling list paint over whatever sits above the list (visible in `Sheet`: icons from
the form scrolled over the sheet header). Text and rectangles clip correctly.

**Workaround in the app:** `layer.enabled: true` on the clipped list. Proposed Kit fix: use the
`GeometryRenderer` (default) renderer for `KitIcon`, or document that clipped lists need a layer.

## 4. `SearchField` as a list header

`SearchField` works as a `ListView.header` (the list header scrolls away with the rows, like the
reference). Needed: a Kit way to keep a `Page`'s large-title collapse correct when the flickable has
a header (works today because `originY` is shifted, but only after the header has been laid out, so
the app re-applies the start offset once). A `Page.scrollToTop()` that waits for the header, or a
`GroupedListView.header` property that does this itself, would remove the workaround
(`ListPage.resetScroll`).

## 5. Section index scrubber

`apps/contacts/qml/Scrubber.qml` (alphabet strip, letter bubble, haptic tick per letter) is generic:
`sections: [...]`, `onScrubbed(letter)`. Proposal: promote to `Kit/SectionIndex.qml` and let
`GroupedListView` own it (`indexVisible`, `sectionIndex: [...]`), including the "jump to the next
existing letter" rule and a `positionViewAtSection(name)` helper.

## 6. Text input rows (form controls)

The edit form uses local `FormField` (single-line row with optional remove button and label
button, clear button, scroll-into-view when the keyboard opens) and `NoteField` (multi-line row).
Proposal: Kit `TextRow` / `TextAreaRow` with the same look, `placeholder`, `label`, `onEdited`,
and the keyboard-aware scrolling (`Kit` gap "keyboard-aware inset helper").

## 7. Date picker

Birthdays are edited with a month stepper, a day stepper and a year field. A Kit `DatePicker`
(inline wheel or calendar, optional year) would replace `EditSheet`'s birthday section.

## 8. File picker

Import lists `.vcf` files in Downloads / Documents / home. A shell-provided file chooser (sheet
that browses the home folder and returns a path) would let Contacts, Notes, Files, ... share
one; the app only needs `pickFile(filters) -> path` and `pickFolder()` / "save as".

## 9. URL handlers for quick actions

Contacts opens `tel:`, `sms:` and `mailto:` with `QDesktopServices::openUrl`. Shell request: make
sure the Phone / Messages / Mail apps are registered as handlers (`x-scheme-handler/tel`, `sms`,
`mailto` in their `.desktop` files and `mimeapps.list`), or document another launch route (e.g. a
shell D-Bus "open this URI" call) so the apps can rely on it.
