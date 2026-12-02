# Photos

Library of the pictures on the phone: years / months / all-photos timeline, full-screen viewer,
albums, favourites, Recently Deleted and a small non-destructive editor. Original name, art and
copy; the icon (`assets/icon.svg`) is original work.

```
apps/photos/
  assets/icon.svg
  qml/
    Main.qml            the window: PhotosContent
    PhotosContent.qml   two tabs (Library, Albums), opaque tab bar that slides away, viewer on top
    LibraryPage.qml     Years / Months / All (segmented control), column pinch, date span, select mode
    PhotoGrid.qml       square thumbnails of a PhotoModel: 3/5/9/13 column levels with anchored
                        zoom (setColumnsAnimated), selection (tap toggles; a sideways drag paints
                        the range in reading order, starting on a selected cell clears it, a
                        vertical drag scrolls, 60 pt edge zones autoscroll up to 1200 pt/s, one
                        haptic per row), cell rectangles for the viewer
    PhotoViewer.qml     hero fly-out/in of the grid cell, pager, dismiss drag, bars, info sheet
    ZoomPhoto.qml       one page: pinch (anchored), double-tap, pan, rubber band
    PhotoEditor.qml     always-dark editor: Adjust (13 tools + ruler), Filters, Crop (corners,
                        aspect chips, rotate, flip), hold for the original, discard / revert sheets
    RulerDial.qml       value ruler with a centre needle (1 unit per 2.4 pt, glide, haptics)
    EditPreview.qml     double-buffered preview image (no empty frame while a new edit renders)
    ValueArc.qml        value arc on a tool circle
    EditGlyphs.js       tool glyphs (original work)
    AlbumsPage.qml      My Albums (two rows of 170 pt tiles scrolling sideways, See All) +
                        Favorites / Camera / Recently Deleted
    AllAlbumsPage.qml   See All: every album in a vertical two-column grid
    AlbumTile.qml       album cover (radius 10), name, count
    CollectionPage.qml  one album or collection as a grid
    PhotoActions.qml    delete / purge confirmation, "Add to Album", "New Album", share placeholder, toast
    SelectionBar.qml    bottom toolbar while selecting
  src/
    library.*           Library (QML singleton): scan, state file, albums, favourites, trash, edits, URLs
    photomodel.*        PhotoModel: filtered timeline view, incremental updates
    photoimageprovider.* image://photos: threaded QImageReader scaled loading + byte-bounded cache
    photoedit.*         PhotoEdit spec + rotate / flip / straighten / crop / adjustments / filters
    mockdata.*          deterministic painted library for TESSERA_MOCK=1
    uihost.h            UiHost singleton: viewer handle, hidden cell, "tabs hidden"
  tests/                tst_library.cpp, tst_photos.qml
  screens/              screenshots (light and dark); make-screens.sh regenerates library(-3col,
                        -13col, -dark), select-drag, albums(-scrolled, -dark), recently-deleted, editor(-adjust, -adjust-dark)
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
* **Settings**: the grid column count in `$XDG_CONFIG_HOME/tessera/photos.conf` (`gridColumns`;
  `TESSERA_PHOTOS_SETTINGS` overrides the file; in memory only in mock mode).
* **Recently Deleted** cells show the days left (`29 days`, bottom-left over a shade).
* **Delete** moves the file to `<AppData>/RecentlyDeleted/`, remembering where it came from;
  *Recover* moves it back; entries older than 30 days are removed at start. Favourites and album
  membership wait under the original path.
* **Edits** never touch the file: the edit spec is part of the image URL
  (`image://photos/<t|f>/<spec>/<base64url path>`), so thumbnails, viewer and caches follow it.
  Tokens joined by `_`: `r<quarter turns>`, `c<x>,<y>,<w>,<h>`, `e` (old auto enhance),
  `s<degrees>` (straighten), `fh` (flip), `a<key><+/-value>` per adjustment (`au` Auto, `ex`
  Exposure, `hi`, `sh`, `co`, `br`, `bp` Black point, `sa`, `vi`, `wa` Warmth, `ti` Tint, `sp`
  Sharpness, `vg` Vignette) and `f<filter>,<intensity>` (`vivid warm cool dramatic faded mono ink
  sepia`), e.g. `r1_s-3.5_fh_aex+30_aco-10_fmono,80`. Unknown tokens are ignored on read.
* **Mock** (`TESSERA_MOCK=1` or screenshot mode): 220 painted photos from 2022 to Nov 2025, 4 albums,
  20 favourites, 4 deleted, "now" is 2025-11-28; nothing is written to disk. `TESSERA_MOCK=0` forces a
  real scan (screenshots of a real folder: run `build/bin/tessera-app-photos` with
  `TESSERA_APP_SHOT`, `TESSERA_MOCK=0`, `TESSERA_PHOTOS_DIRS`).
* No Camera / Pictures folder: the Library shows an empty state, the app stays usable.

## Behaviour notes

* Thumbnails: `Image { asynchronous; sourceSize UiHost.thumbSize }` (136 pt: the 3-column cell; the
  Image multiplies it by the device pixel ratio; grid, viewer hero and zoom placeholder share it) -> provider thread pool (3 threads, newest
  request first), `QImageReader::setScaledSize` (JPEG decodes at reduced size), 48 MB thumbnail cache.
* All Photos has four column levels, 3 / 5 (default) / 9 / 13 for a 393 pt width (cells of about
  130 / 78 / 43 / 30 pt; gaps 2 / 1 / 1 / 0.5 pt). A pinch scales the grid around the fingers
  (rubber band outside 0.5..2x) and on release moves at most one level, chosen from the projected
  scale (>= 1.25 fewer columns, <= 0.8 more); the photo under the fingers stays in the row under
  them and the new layout springs from the old size (`smooth`). The level is remembered. A pinch
  never changes Years / Months / All: the control and the cards do that (and keep the time you
  looked at). The list starts at the newest photos. Manual check (tests cannot pinch the real
  grid with two fingers in every case): pinch in/out on All, the photo under the fingers stays put.
* A capsule under the nav bar shows the date span of the rows on screen (`14 Oct – 28 Nov 2025`).
* The tab bar has an opaque backing (the Kit chrome is 94 % and expects a blur).
* Viewer: one spring (`open`) interpolates the hero between the cell rectangle and the fitted
  rectangle; dragging down follows the finger (scale + fade), releasing flies into the cell with a
  spring (or springs back); the cell hides while its photo is out. If the cell has scrolled away the
  photo shrinks and fades.
* Zoom: pinch is anchored under the fingers with a rubber band, double tap zooms 2.6x at the tap
  point, pan with the Flickable; the pager does not page while zoomed.

## Tests

* `tests/tst_library.cpp` (`app.photos.tst_library`): edit spec round trip (old and new tokens,
  canonical order, clamping, unknown tokens), colour ops on a synthetic image (exposure, saturation
  -100 is grey, warmth, vignette, mono, flip, straighten covers the corners), rotate / crop / enhance, scan (sorting, hidden folders, camera folder, rescan), persistence of favourites / albums /
  edits, trash / restore / purge with real files, 30 day expiry, `PhotoModel` filters and incremental
  row removal / insertion, image provider scaling and edits, mock determinism.
* `tests/tst_photos.qml` (`app.photos.tst_photos`): opaque tab bar (pixels of the bar over the grid),
  column pinch (never the level), anchored column changes + persistence, date span, See All,
  Recently Deleted days-left labels, editor always
  dark / tabs / filter / flip, adjust dial (-48 pt -> +20), cancel with changes asks, hold shows the
  original, grid, zoom levels, viewer open / swipe /
  favourite / bars, double tap zoom, swipe-down dismiss and spring back, back button, delete from the
  viewer, select mode + favourite, drag-select (range, deselect, tap, autoscroll, vertical scroll),
  albums page and collections, new album from the sheet, editor
  (rotate, enhance, aspect, revert) and crop handle drag, recovering a deleted photo.
* `app.photos.shot`: the app starts headless without a QML warning.

## TODO / known gaps

* Videos, Live-style bursts, panoramas, HEIF decoding (only what Qt image plugins read).
* EXIF: the date comes from the file name or file time (Qt exposes no EXIF date); location and
  camera model are not shown. EXIF orientation is applied.
* Share is a placeholder sheet (see `docs/core-requests/kit-photos.md`).
* Crop has corner handles, no edge handles, no image pan / pinch inside the box; no straighten
  dial yet (the `s` token is stored and rendered); Auto is the levels + saturation pass blended by
  its value, not a per-adjustment decomposition. The preview renders on the CPU (no GL shader path),
  so long dial drags lag on big photos.
* No cross-fade to the next column layout while pinching; the nav bar is still see-through (Kit).
* Context menus blur only with the GL renderer (Kit limitation).
* Albums cannot be reordered; photos cannot be removed from an album in the viewer (use the grid
  menu); See All has no Edit mode yet.
* No persistent thumbnail cache on disk yet (the in-memory cache and QML pixmap cache are used).
