# Files

File browser for the Tessera phone shell. Original app (name, art, copy); behaviour inspired by the
reference platform's document browser.

## What it does

* **Browse tab**: Locations (On This Phone, removable media under `/run/media/$USER` and
  `/media/$USER`, Trash), Favorites, Folders (Downloads, Documents, Pictures, Music, Videos when
  they exist) and a Tags placeholder section (disabled rows, "coming soon").
* **Recents tab**: files opened through the app, newest first; long press for Open / Show in
  Folder / Remove; Clear.
* **Folder page**: large title that collapses, swipe-back, inset grouped list **or** icon grid
  (image thumbnails), search field (recursive, case-insensitive, capped at 400 hits, shows where
  a result lives), sort (name, date, size, kind; ascending/descending; folders always first),
  hidden files toggle, **multi-select** with a bottom toolbar (Move, Copy, Duplicate, Delete),
  swipe actions (Delete, Move), **context menu** per item (Open, Select, Rename, Duplicate, Copy to,
  Move to, Add to / Remove from Favorites, Get Info, Delete), New Folder, delete confirmation sheet.
  View mode, sort and hidden-files choice are remembered (`state.json`).
* **Destination picker** (sheet) replaces drag and drop: walk the folder tree (or the locations
  list), "Move Here" / "Copy Here"; a folder cannot be moved or copied into itself.
* **Quick look**: images (pinch, drag, double tap), text (plain and markdown source, first 200 kB),
  PDF pages when built with QtPdf (otherwise PDFs go to `xdg-open`). Other files open directly
  through `xdg-open` with a small toast.
* **Trash**: deleting moves to the freedesktop trash (`QFile::moveToTrash`); when the file system
  has none the item is deleted outright. Inside the Trash folder "Delete" is permanent.

## Structure

```
CMakeLists.txt      tessera_add_app + optional Qt6::Pdf (defines FILES_HAVE_PDF)
assets/icon.svg     original icon
src/fileops.*       pure file operations (kinds, unique names, rename/duplicate/copy/move/trash, info, formatting)
src/foldermodel.*   FolderModel: QAbstractListModel of one directory (+ recursive search), sort, selection, watcher
src/filesbackend.*  FilesBackend singleton: places, recents, favourites, preferences, operations with
                    bookkeeping (renames/moves/deletes rewrite recents and favourites), readText, xdg-open, PDF
qml/Main.qml        AppWindow -> FilesApp (two NavigationStacks + TabBar that slides away in folders)
qml/BrowsePage, RecentsPage, FolderPage, PreviewPage
qml/NameSheet, DestinationSheet, InfoSheet, ViewSheet, Toast, FileOpener, FileGlyph, SelectionCheck,
    BarButton, NameField (text field), RowSwipe (local SwipeActions copy)
tests/              tst_filesbackend.cpp (QtTest), tst_files.qml (Qt Quick Test)
screens/            light and dark screenshots made with apps/tools/app-shot.sh
```

## Data

* Real mode: browses the real home directory. State (recents, favourites, view prefs) in
  `$XDG_DATA_HOME/<app>/state.json` (`QStandardPaths::AppDataLocation`).
* `TESSERA_MOCK=1` (also screenshot mode): a deterministic tree in a temporary directory
  (documents, downloads, pictures with generated images, music, videos, an "SD Card" under the media
  root, a mock trash). Fixed modification times, nothing persisted, `xdg-open` is never started
  (`FilesBackend.lastOpened` records the call). The tree is removed on exit.

## Tests

* `app.files.tst_filesbackend` (13 cases): kinds and names, unique names, folder creation,
  rename, duplicate/copy/move (name clashes, into-itself refusal, same-folder move), delete and
  trash, info and date/size formatting, `FolderModel` listing/sorting/hidden/folders-only,
  recursive search, selection and path change, directory watching, backend bookkeeping across
  restart (recents, favourites, remap on rename/move/delete, error aggregation), text reading,
  open recording, mock tree.
* `app.files.tst_files` (QML, 16 cases): browse locations and open the phone root, folder push
  and back, recursive search and empty state, selection mode with delete confirmation, rename
  and clash error, new folder, move through the destination picker, text and image preview,
  unknown file types go to the opener, icon view and sort, context-menu content and Get Info,
  recents tab and favourites, tab switching with the tab bar sliding away in folders.
* `app.files.shot` smoke screenshot (fails on any QML warning).

## Known gaps / TODO

* No global search on the Browse tab (search is per folder, recursive below it).
* Tags are a placeholder.
* PDF preview needs QtPdf; it is not installed in the development environment, so that code path
  is compiled out and untested here (PDFs open with `xdg-open`).
* Destination picker has no "New Folder" button; no drag and drop (by design: picker instead).
* Real device: removable media is looked up in `/run/media/$USER`, `/media/$USER`, `/run/media`;
  no mount/eject handling. Trash has no "Put Back" and no restore.
* Text files over 200 kB are truncated in the preview. No editing.
* "Open With…" uses `xdg-open` only (no share sheet yet). Deleting from storage without a trash asks for a second, explicit "Delete Permanently" confirmation; nothing is ever deleted silently.
* Haptics follow the Kit patterns; untested on a device.
