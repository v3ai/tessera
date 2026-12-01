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


## 12. Packaging: an archiver for Compress / expand (F6)

*What*: add `libarchive-tools` (it provides `bsdtar`) to the Files app's runtime `depends`. *Why*:
Compress and tapping an archive run `bsdtar -a -cf` / `bsdtar -xf` in a `QProcess`; without it the
app falls back to `7z`, then `zip`/`unzip`, and otherwise shows "There is no program to make
archives on this phone." The tool can be pinned with the `FilesBackend.archiver` property.

## 13. Kit: ContextMenu group separators and check/arrow accessories

*What*: `ContextMenu` rows `{ separator: true }` (an 8 pt grey gap between groups) and a trailing
accessory distinct from the icon (`accessory: "check" | "arrow-up" | "arrow-down"`). *Why*: the
Files more menu (apps-system 4.3) groups Select / New Folder | Icons / List | Name / Kind / Date /
Size | Show All Extensions / Show Hidden Files, and marks the current view with a check and the
sort key with an arrow. *Workaround*: one flat list; the check / arrow use the row icon slot, and
rows without a state have no icon.

## 14. Kit: NavigationStack push without the slide (zoom transitions)

*What*: `push(source, props, { animated: false })` (and the same for `pop`), or a `transition:
"none"` page property. *Why*: the preview (4.8) zooms out of the tapped thumbnail and back into it;
with the slide running underneath, the page counter-translates its content by `-page.x` and hides
its nav bar until the zoom has finished, and the stack's edge shadow still sweeps across. *Workaround*:
in `PreviewPage.qml` (`zooming`, `_closing`).

## 15. Kit: Page bar visibility

*What*: `Page.barHidden` (fades the nav bar, gives up its hit area). *Why*: tapping the preview hides
all chrome. *Workaround*: the preview looks up its child with `objectName: "navBar"` and binds its
opacity / visible.

## 16. Kit: SearchField tokens and the floating search tab (F9)

*What*: tokens inside `SearchField` (rounded 6 pt chips, removed with backspace) and the floating
tab bar's trailing search circle that focuses a bottom field (2.6). *Why*: the Files Search tab
(4.7). *Workaround*: a third plain tab with the field at the top and the token as a chip under it
with a tap-to-remove.

## 17. Android: org.tessera.Android1 on the session bus (APK install)

*What*: the Files app installs `.apk` files through `org.tessera.Android1` at
`/org/tessera/Android1` on the session bus: it reads the `State` property, listens to
`StateChanged(s)` and `org.freedesktop.DBus.Properties.PropertiesChanged`, and calls
`InstallApk(s path) -> (b ok, s message)` (10 minute timeout). It treats `stopped` and `starting`
as installable (the service is expected to start the session itself) and shows a one-line reason
for `""`/`unsupported` ("Android apps unavailable"), `not-installed`, `installing` and `error`.
*Why*: "Install Android App" on the preview card and in the Open With sheet. *Needs*: the service
(modules/android) to own the name on the session bus and to emit `StateChanged` on every change;
`message` on success should name the app ("Trail Maps is installed.") because Files shows it
verbatim. *Mock*: `AndroidApps` has an in-process stand-in (`TESSERA_MOCK=1`,
`TESSERA_FAKE_ANDROID_STATE`).

## 18. Kit: icons from the freedesktop icon theme for app rows

*What*: an `Icon { name }` / `image://tessera/icon/<name>` path usable from apps (Kit has no theme
icon lookup). *Why*: the Open With sheet lists installed desktop apps with their `Icon=` key.
*Workaround*: `DesktopApps` resolves absolute icon paths and `hicolor` PNG/SVG files itself
(`iconUrl`); anything else gets a coloured letter tile (`AppIconTile.qml`).
