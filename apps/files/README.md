# Files

File browser for the Tessera phone shell. Original app (name, art, copy); behaviour inspired by the
reference platform's document browser.

## What it does

* **Tabs**: Recents, Browse and Search, each with its own navigation stack. The tab bar stays in
  pushed folders and steps aside under the full-screen preview and in selection mode.
* **Browse tab**: Locations (On This Phone, removable media under `/run/media/$USER` and
  `/media/$USER`, Recently Deleted), Favorites, Folders (Downloads, Documents, Pictures, Music,
  Videos when they exist) (no Tags section until tags exist).
* **Recents tab**: files opened through the app plus files changed in the last 30 days in the
  standard folders (never folders), newest first, in an icon grid (or a list) grouped Today,
  Yesterday, Previous 7 Days, Previous 30 Days and then by month. Long press: Open / Show in
  Enclosing Folder / Remove from Recents; more menu: Icons, List, Clear Recents.
* **Search tab**: one field over every location (names starting with the query first, then
  substrings, then folder-path matches; max 400), subtitles show where a file lives
  ("Documents > Projects"); Recent Searches (max 6, kept in `state.json`) and Suggested kinds
  (Documents, Images, PDFs, Audio, Videos, Archives) that become a token narrowing the results.
* **Folder page**: icons by default (or a list), footer "N items, X GB available", extensions
  hidden unless Show All Extensions is on. More menu in this order: Select, New Folder, Icons/List,
  Name/Kind/Date/Size (the current key carries an up/down arrow; choosing it again flips the
  order), Show All Extensions, Show Hidden Files. Per-folder search, multi-select with a bottom
  toolbar, swipe actions, a context menu (Preview/Open, Rename, Duplicate, Compress, Copy, Move,
  Favorites, Get Info, Select, Delete).
* **Inline rename**: the base name is selected; a refused name ("A file with this name already
  exists.", "Names can’t contain “/”.") shakes the field and shows the reason underneath. New
  Folder creates "untitled folder" ("untitled folder 2", ...) and opens it for renaming.
* **Archives**: Compress makes `Name.zip` (`Archive.zip` for several items), tapping an archive
  expands it into a folder next to it; both run `bsdtar`, `7z` or `zip`/`unzip` in a `QProcess`
  with a spinner on the item. Unique names use the space-number form ("Photos 2").
* **Delete**: a single item goes to the trash at once with an Undo toast; several items, items in
  the trash and file systems without a trash ask first.
* **Destination picker** (sheet): walk the folder tree, "Move Here" / "Copy Here", New Folder.
* **Preview**: images zoom out of their thumbnail, swipe left/right to the other images of the
  folder in its sort order (rubber band at the ends), drag down to shrink and dismiss back into the
  cell, tap to hide the chrome on a black background, pinch / double tap to zoom; more menu (Get
  Info, Open With…, Delete) and a bottom toolbar (Open With…, Info, Delete). Text (first 200 kB),
  PDF pages (QtPdf or `pdftoppm`), a card with "Open With…" for anything else.
* **Open With** (sheet): the installed Linux desktop apps for the file's MIME type (`DesktopApps`:
  `.desktop` files in `$XDG_DATA_HOME`/`$XDG_DATA_DIRS`, `mimeapps.list` defaults / added /
  removed associations, the default first with "Default", then apps for the exact type, then for
  parent types, by name; Hidden, Terminal and missing-TryExec entries and Files itself are left
  out). Tapping one runs its `Exec` line (field codes expanded, started detached); "Other App…"
  hands the file to `xdg-open`.
* **Android packages**: tapping an `.apk` opens the card with "Install Android App" (also the first
  row of the Open With sheet). It calls `org.tessera.Android1.InstallApk` (`AndroidApps`), shows a
  spinner while it runs, then the result under the button and in a toast ("Installed" on success,
  red message and a retry on failure). Without the service, or when Android is not set up, the
  button is disabled with the reason ("Android apps unavailable").
* **Recently Deleted**: freedesktop trash with `.trashinfo` (the mock writes them too); "N days"
  left as subtitle, footer about the 30-day limit, Recover (recreates a missing folder, unique
  name on a clash), Delete Now, Recover All / Delete All, and a purge of items older than 30 days at
  launch on a worker thread (only items whose date can be read).

## Structure

```
CMakeLists.txt      tessera_add_app + optional Qt6::Pdf (defines FILES_HAVE_PDF)
assets/icon.svg     original icon
src/fileops.*       pure file operations (kinds, unique names, rename/duplicate/copy/move/trash, info, formatting)
src/foldermodel.*   FolderModel: QAbstractListModel of one directory (+ recursive search), sort, selection, watcher
src/filesbackend.*  FilesBackend singleton: places, recents, favourites, preferences, operations with
                    bookkeeping (renames/moves/deletes rewrite recents and favourites), readText, xdg-open, PDF
qml/Main.qml        AppWindow -> FilesApp (two NavigationStacks + TabBar that slides away in folders)
src/filesextra.cpp  FilesBackend: folder footer, display names, recents groups, inline-rename checks,
                    untitled folders, archives (QProcess), trash recover/purge/undo
qml/BrowsePage, RecentsPage, SearchPage, FolderPage, PreviewPage
src/desktopapps.*   DesktopApps (singleton): apps for a MIME type from .desktop files, Exec expansion, launch
src/androidapps.*   AndroidApps (singleton): org.tessera.Android1 client (State, InstallApk), mock stand-in
qml/NameSheet, DestinationSheet, InfoSheet, OpenWithSheet (+ AppIconTile), Toast (optional Undo action), InlineRename, FileOpener,
    FileGlyph, FileTile, SelectionCheck, BarButton, NameField (text field), RowSwipe (local SwipeActions copy)
tests/              tst_filesbackend.cpp, tst_desktopapps.cpp, tst_androidapps.cpp (QtTest), tst_files.qml
screens/            light and dark screenshots made with apps/tools/app-shot.sh
```

## Data

* Real mode: browses the real home directory. State (recents, favourites, view prefs) in
  `$XDG_DATA_HOME/<app>/state.json` (`QStandardPaths::AppDataLocation`).
* `TESSERA_MOCK=1` (also screenshot mode): a deterministic tree in a temporary directory
  (documents, downloads, pictures with generated images, music, videos, an "SD Card" under the media
  root, a mock trash). Fixed modification times, nothing persisted, `xdg-open` is never started
  (`FilesBackend.lastOpened` records the call). The tree is removed on exit. Mock mode also has a
  fixed set of desktop apps (Document Viewer, Text Editor, Image Viewer, Media Player, Archive
  Manager, Print) that are never started (`DesktopApps.lastLaunch` records the call), an APK in
  Downloads ("Trail Maps.apk") and an in-process Android service (state "running", or
  `$TESSERA_FAKE_ANDROID_STATE`; names containing "broken" fail to install).

## Tests

* `app.files.tst_filesbackend` (QtTest): kinds and names, unique names, folder creation, rename,
  duplicate/copy/move, delete and trash, info and formatting, `FolderModel` listing/sorting/search/
  selection/watching, backend bookkeeping across restart, PDF through a fake renderer, display
  names and day groups, untitled folders and rename checks, modified-file recents (remove/clear),
  trash recover into a recreated folder / purge / undo / recover all / empty, and a zip round trip
  (compress, expand to "Photos 2", a broken archive leaves nothing behind; skipped without an
  archiver).
* `app.files.tst_files` (Qt Quick Test): browse, folder push and back, search, selection with
  delete confirmation, rename sheet, New Folder with inline rename, inline rename clash and slash
  errors, delete with Undo, footer and Show All Extensions, Recently Deleted days left and Recover,
  destination picker, text/image/PDF previews, preview swipe / chrome toggle / drag-down dismiss,
  icon view and sort, context menu and Get Info, grouped recents, Search tab (query, recent
  searches, kind token), tab switching.
* `app.files.tst_desktopapps` (QtTest): fixture data/config dirs; default first and ordering,
  parent types, removed associations, Hidden / Terminal / TryExec / Type=Link / own entry, localised
  names, Exec field codes and quoting, dry-run launch, the mock apps.
* `app.files.tst_androidapps` (QtTest): a fake `org.tessera.Android1` on a private `dbus-daemon`:
  absent service, appearing later, `StateChanged` and `PropertiesChanged`, install success /
  failure / one at a time, the service vanishing mid-install, the mock stand-in.
* `tst_files.qml` also covers the Open With sheet (apps per type, launching the chosen app, Cancel)
  and APKs (progress then result, install from the sheet, failure shown, no Android service).
* `app.files.shot` smoke screenshot (fails on any QML warning).

## Screens

`documents-icons`, `recents`, `trash`, `image-preview`, `search-tab`, `search-tab-results`,
`open-with`, `apk-card` (each with `-dark`), `open-with-apk`, `apk-installing`, `apk-installed`,
`apk-unavailable`, `image-preview-chrome-hidden`, `more-menu`, and the older browse / list / sheet
shots.

## Known gaps / TODO

* The Search tab runs on the UI thread (capped at 50 000 entries walked, 400 results); results do
  not stream in yet and there is no spinner. The kind token is a chip under the field, not inside
  it (Kit SearchField has no tokens), so backspace does not remove it.
* The search field sits at the top of the Search tab, not at the bottom (needs the Kit floating tab
  bar with a search tab).
* Preview: swiping pages between images only (not text); the zoom from a list row starts from its
  small tile. The stack still slides the page in underneath (the content is pinned, but the nav bar
  fades in afterwards); a push without transition in Kit would remove that.
* The more menus have no group separators (Kit ContextMenu has none).
* Tags are not shown (not implemented).
* PDF preview needs QtPdf; it is not installed in the development environment, so that code path
  is compiled out and untested here (PDFs open with `xdg-open`).
* No drag and drop (by design: the destination picker instead).
* Real device: removable media is looked up in `/run/media/$USER`, `/media/$USER`, `/run/media`;
  no mount/eject handling.
* Text files over 200 kB are truncated in the preview. No editing.
* "Open With…" lists desktop apps but app icons come only from absolute paths, `hicolor` and
  `pixmaps` (no full icon theme lookup in Kit: core-request 18); others get a letter tile. There is
  no share sheet yet. Installing an APK depends on the shell's Android service (core-request 17).
  Deleting from storage without a trash asks for a second, explicit "Delete Permanently" confirmation; nothing is ever deleted silently.
* Haptics follow the Kit patterns; untested on a device.
