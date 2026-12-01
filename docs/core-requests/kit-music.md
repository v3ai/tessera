# Kit requests from Music

Music works around each of these locally (`apps/music/qml/`); switch over once the Kit has them.

## 1. TabBar: app glyphs and a tint

**What.** `TabBar` takes icon *names* from `KitIcons.js` only and always uses `KitTheme.accent`. Music wants a
music-note tab icon and its own tint.

**Proposed API.** `model: [{ title, icon, iconPath, badge }]` (`iconPath` = raw 24 x 24 path data, like
`KitIcon.path`) and `property color tint: KitTheme.accent`.

**Local workaround.** `MusicTabBar.qml`, a copy of `TabBar` using `Glyph` and a `tint`.

## 2. ListRow: `iconPath` for the colour tile

**What.** The coloured icon tile (`iconName` + `iconColor`) can only show Kit icons; unknown names fall back to "info".

**Proposed API.** `ListRow { iconPath: "M ..."; iconColor: ... }`, same rule as `KitIcon.path` (wins over `iconName`).

**Local workaround.** `CategoryRow.qml` (tile + title + value + chevron) for the Library page.

## 3. KitButton / NavButton: `iconPath`

**What.** Same as above for buttons ("Play", "Shuffle" need a play triangle and a shuffle glyph).

**Local workaround.** `PillButton.qml`, `GlyphButton.qml`.

## 4. More icons in KitIcons.js

Transport and media glyphs are generic enough to live in the Kit: `play`, `pause`, `next`, `prev`, `shuffle`, `repeat`,
`repeat-one`, `volume-low`, `volume-high`, `volume-off`, `queue`, `note`, `disc`, `mic`, `playlist`. The paths are in
`apps/music/qml/Glyphs.js` (original drawings, free to copy).

## 5. Rounded image / cover component

**What.** Rounding a picture needs a mask. `QtQuick.Effects.MultiEffect` works on the GL renderer; the software renderer
(tests, screenshots) shows an unmasked picture.

**Proposed API.** `KitImage { source; radius; fillMode }` that handles both renderers (e.g. a `ShapePath` with a
`fillItem`/texture fill on the software path, MultiEffect on GL).

**Local workaround.** `CoverArt.qml` loads the picture through a `MultiEffect` mask only when there is a picture; the
placeholder gradient is plain rectangles.

## 6. Soft shadow

**What.** No shadow primitive, so cards and cover art fake one with stacked translucent rectangles.

**Proposed API.** `KitShadow { radius; offsetY; opacity }` (cheap, renderer independent).

## 7. List reorder

**What.** The now-playing queue and playlists should be re-orderable by dragging a handle (the shell's music player
does it). The Kit has no drag-to-reorder for `ListView` / `GroupedListView`.

**Proposed API.** `GroupedListView { reorderable: true; onMoved(from, to) }` with a lifted-row drag and spring settle.
Until then Music only supports remove (swipe) and "Play Next" / "Add to Queue".

## 8. Shell (info only, no change requested)

* Music exports `org.mpris.MediaPlayer2.tessera.music` on the session bus. The shell's media service picks any
  `org.mpris.MediaPlayer2.*` name, so nothing is needed; if the lock screen should prefer a specific player, the
  `DesktopEntry` property is `org.tessera.Music`.
* A background-playback permission: when the shell parks the app (swiped away or suspended) playback stops with the
  process. If the shell wants music to continue, it needs to keep the process alive for apps that hold an MPRIS name
  in the `Playing` state.
