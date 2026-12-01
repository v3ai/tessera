# Core requests: Files app

Requests from `apps/files` to the Kit owner. Everything below has a local workaround in the app.

## 1. Kit: `TextField` component

*What*: a single-line text input styled for grouped rows, with placeholder, clear button, accepted
signal, `selectAll()`, `forceActiveFocus()`.
*Why*: Files needs one for Rename / New Folder; the app carries `qml/NameField.qml` (TextInput + clear
button). Search is covered by `SearchField`, but any form needs this.
*Proposed API*: `TextField { text; placeholder; echoMode; onAccepted; onTextEdited(t); function selectAll() }`.

## 2. Kit: `SwipeActions` teardown warnings

*What*: `SwipeActions.qml` line ~74 (`height: parent.height` of the action buttons) and the holder's
`width: parent.width` log `TypeError: Cannot read property 'height' of null` whenever a row is destroyed
(model reset, sort change, search). Model-backed lists destroy rows constantly, and every app test fails
on QML warnings.
*Fix*: `height: parent ? parent.height : 0`, `width: parent ? parent.width : 0`.
*Workaround*: `apps/files/qml/RowSwipe.qml` is a copy with the guards plus `swipeEnabled` (lets the
list turn swiping off during multi-select without disabling clicks). Switch back once the Kit has both.

## 3. Kit: `ListSection` footer binding loop

*What*: changing `footer` at run time on a `ListSection` (empty to non-empty) logs
`Binding loop detected for property "height"` at `ListSection.qml:107` (the footer `KitText`
reads its own `visible`-dependent height). Static footers are fine.
*Workaround*: Files avoids dynamic footers.

## 4. Kit: `GroupedListView` additions

* `ListRow` has no leading slot; multi-select wants a selection circle on the left of the icon tile
  (currently trailing). Proposal: `leadingContent` default-less alias before the icon tile.
* Section footers in `GroupedListView` (README already lists as a gap).
* `GroupedListView` exposes `header`/`footer` through `ListView`; document that a header sits inside the
  large-title top margin (used for a search field).
* Binding on `model.xxx` of a destroyed delegate logs "Unable to assign [undefined]" (e.g.
  `chevron: model.isDir && ...`): consider clearing delegates before the model resets or documenting
  `=== true` guards.

## 5. Kit: icons

Missing glyphs the app wants: `grid` (icon view toggle), `document`, `music`, `film`, `archive`,
`folder-plus`, `eject`, `tag`. Files currently reuses `copy`, `bell`, `calendar`, `tray` as stand-ins
inside coloured tiles.

## 6. Kit: `NavButton` text and icon together / `Page.trailing` helpers

A trailing group (`All`, `Done`) is a hand-written `Row` of `NavButton`s. A `NavButtonGroup` or
`Page.trailingButtons: [{text, icon, onClicked}]` would remove the boilerplate.

## 7. Root `CMakeLists.txt`: QtPdf

PDF quick look needs `Qt6::Pdf`. Files declares it as an optional component in its own
`CMakeLists.txt` (`find_package(Qt6 OPTIONAL_COMPONENTS Pdf)`) and compiles the PDF path out when it is
missing. The pmOS package should depend on `qt6-qtpdf` (`qt6-qtdeclarative` + `qt6-qtpdf`) so that the
branch is built. Not available on the development machine, so that path is untested.

## 8. Shell: removable media

The app lists directories under `/run/media/$USER`, `/media/$USER` and `/run/media`. If the shell or
udisks should own mounting (auto-mount, eject, "Open in Files" on insert), a small contract is needed:
a launch argument (`org.tessera.Files --open <dir>` or a `file://` URL argument) and an eject D-Bus call.
Files does not parse launch arguments yet.

## 9. Shell: share target

"Share" in Files is `xdg-open`. A system share sheet (list of targets from `.desktop` MimeType) would let
Files hand files to Messages / Mail. Needs a launch API from apps to the shell.

## 10. Packaging: `poppler-utils` runtime dependency (F3 of docs/specs/apps-system.md)

*What*: add `poppler-utils` (it provides `pdftoppm`) to the Files app's runtime `depends` in the
APKBUILD. *Why*: QtPdf is not packaged on Alpine, so on the phone PDFs are previewed by rendering the
first 20 pages with `pdftoppm` into `~/.cache/<app>/pdf/<hash>/page-N.png`. Without the binary the
preview shows the file card with "Open With…" instead (never a silent no-op). The renderer path can be
overridden with `TESSERA_FILES_PDFTOPPM`.

## 11. Kit: inline title collides with a long back title

*What*: in `Page`, the inline title is centred with a fixed 100 pt side inset and the back button text
is not elided, so "‹ Documents" overlaps "Invoice March.pdf". Spec (apps-system 2.1): elide the back
title to 12 characters and fall back to the chevron alone when it would collide with the inline title.
*Workaround*: none in the app yet (the preview top bar is being reworked anyway).

