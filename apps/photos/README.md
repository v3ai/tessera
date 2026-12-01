# Photos

Library of the pictures on the phone: years / months / all-photos timeline, full-screen viewer,
albums, favourites, Recently Deleted and a small non-destructive editor. Original name, art and
copy; the icon (`assets/icon.svg`) is original work.

```
apps/photos/
  assets/icon.svg
  qml/
    Main.qml            two tabs (Library, Albums), tab bar that slides away, viewer on top
    LibraryPage.qml     Years / Months / All with pinch + segmented control, select mode
    PhotoGrid.qml       square thumbnails of a PhotoModel (selection, cell rectangles for the viewer)
    PhotoViewer.qml     hero fly-out/in of the grid cell, pager, dismiss drag, bars, info sheet
    ZoomPhoto.qml       one page: pinch (anchored), double-tap, pan, rubber band
    PhotoEditor.qml     rotate, crop (draggable corners, aspect chips), auto enhance
    AlbumsPage.qml      album cards + Favorites / Camera / Recently Deleted
    CollectionPage.qml  one album or collection as a grid
    PhotoActions.qml    delete / purge confirmation, "Add to Album", "New Album", share placeholder, toast
    SelectionBar.qml    bottom toolbar while selecting
  src/
    library.*           Library (QML singleton): scan, state file, albums, favourites, trash, edits, URLs
    photomodel.*        PhotoModel: filtered timeline view, incremental updates
    photoimageprovider.* image://photos: threaded QImageReader scaled loading + byte-bounded cache
    photoedit.*         PhotoEdit spec + rotate / crop / auto-enhance on QImage
    mockdata.*          deterministic painted library for TESSERA_MOCK=1
    uihost.h            UiHost singleton: viewer handle, hidden cell, "tabs hidden"
  tests/                tst_library.cpp, tst_photos.qml
  screens/              screenshots (light and dark)
```

## Data

* **Sources**: `$XDG_PICTURES_DIR` (and its `Camera` folder), `~/Pictures`, `~/DCIM`
  (`TESSERA_PHOTOS_DIRS=/a:/b` overrides the list). Hidden folders are skipped. A
  `QFileSystemWatcher` rescans (debounced) when files appear.
* **Camera integration**: the Camera app saves into `$XDG_PICTURES_DIR/Camera` (fallback
  `~/Pictures/Camera`), file names like `IMG_YYYYMMDD_HHMMSS.jpg`. Photos takes the time from such a
  name, else from the file; anything under that folder or `/DCIM/` is in the "Camera" collection.
* **State**: `photos.json` in Qt's `AppDataLocation` (`$XDG_DATA_HOME/org.tessera.Photos/`): `favorites`
  (paths), `albums` (`id`, `name`, `paths`), `edits` (path -> spec such as `r1_c0.1,0.1,0.8,0.8_e`),
  `deleted` (`trash`, `orig`, `when`). Albums refer to photos by path, they never copy files.
* **Delete** moves the file to `<AppData>/RecentlyDeleted/`, remembering where it came from;
  *Recover* moves it back; entries older than 30 days are removed at start. Favourites and album
  membership wait under the original path.
* **Edits** never touch the file: the edit spec is part of the image URL
  (`image://photos/<t|f>/<spec>/<base64url path>`), so thumbnails, viewer and caches follow it.
* **Mock** (`TESSERA_MOCK=1` or screenshot mode): 220 painted photos from 2022 to Nov 2025, 4 albums,
  20 favourites, 4 deleted, "now" is 2025-11-28; nothing is written to disk. `TESSERA_MOCK=0` forces a
  real scan (screenshots of a real folder: run `build/bin/tessera-app-photos` with
  `TESSERA_APP_SHOT`, `TESSERA_MOCK=0`, `TESSERA_PHOTOS_DIRS`).
* No Camera / Pictures folder: the Library shows an empty state, the app stays usable.

## Behaviour notes

* Thumbnails: `Image { asynchronous; sourceSize 256 }` -> provider thread pool (3 threads, newest
  request first), `QImageReader::setScaledSize` (JPEG decodes at reduced size), 48 MB thumbnail cache.
* Pinch on the timeline changes level (Years -> Months -> All) and keeps the time you looked at;
  tapping a year / month card zooms into it. The list starts at the newest photos.
* Viewer: one spring (`open`) interpolates the hero between the cell rectangle and the fitted
  rectangle; dragging down follows the finger (scale + fade), releasing flies into the cell with a
  spring (or springs back); the cell hides while its photo is out. If the cell has scrolled away the
  photo shrinks and fades.
* Zoom: pinch is anchored under the fingers with a rubber band, double tap zooms 2.6x at the tap
  point, pan with the Flickable; the pager does not page while zoomed.

## Tests

* `tests/tst_library.cpp` (`app.photos.tst_library`, 12 cases): edit spec round trip, rotate / crop /
  enhance, scan (sorting, hidden folders, camera folder, rescan), persistence of favourites / albums /
  edits, trash / restore / purge with real files, 30 day expiry, `PhotoModel` filters and incremental
  row removal / insertion, image provider scaling and edits, mock determinism.
* `tests/tst_photos.qml` (`app.photos.tst_photos`, 16 cases): grid, zoom levels, viewer open / swipe /
  favourite / bars, double tap zoom, swipe-down dismiss and spring back, back button, delete from the
  viewer, select mode + favourite, albums page and collections, new album from the sheet, editor
  (rotate, enhance, aspect, revert) and crop handle drag, recovering a deleted photo.
* `app.photos.shot`: the app starts headless without a QML warning.

## TODO / known gaps

* Videos, Live-style bursts, panoramas, HEIF decoding (only what Qt image plugins read).
* EXIF: the date comes from the file name or file time (Qt exposes no EXIF date); location and
  camera model are not shown. EXIF orientation is applied.
* Share is a placeholder sheet (see `docs/core-requests/kit-photos.md`).
* Crop has corner handles, no edge handles; rotate is counter-clockwise quarter turns only (no
  straighten); auto enhance is a levels + saturation pass, not an adaptive filter.
* Context menus blur only with the GL renderer (Kit limitation).
* Albums cannot be reordered; photos cannot be removed from an album in the viewer (use the grid menu).
* No persistent thumbnail cache on disk yet (the in-memory cache and QML pixmap cache are used).
