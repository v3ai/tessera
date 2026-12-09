# Kit requests from Music

> **Removed in 0.7.6:** the built-in Music app (`apps/music`) was replaced by
> [v3ai/music](https://github.com/v3ai/music), preinstalled as `tessera-app-music`. The Music parts
> of this document are kept for history.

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

## 9. Sheet body drag and a morphing card (Kit)

**What.** Now Playing must be dismissable by dragging anywhere on it and must grow out of the mini player. The Kit
`Sheet` only drags by its header and cannot morph from another item, so Music now has its own `NowPlayingCard.qml`
(one progress spring drives the card position, the artwork morph, the fade-in and the scale/dim of the content
behind). Spec apps-media T31.

**Proposed API.** `Sheet { bodyDrag: true }` that hands a downward drag over when the content Flickable is at its
top, plus `presentFrom(item)` for an origin rectangle; or a generic `ExpandingCard { origin; progress }`.

## 10. Media motion tokens and slider (Kit)

**What.** Music uses local spring pairs: tap open/close `(0.50, 1.0)`, flick close `(0.50, 0.80)`, spring back
`(0.40, 0.90)`, paused art `(0.45, 0.72)`, and a knob-less relative media slider (`MediaSlider.qml`: 7 -> 12 pt,
relative drag, taps ignored). Camera and Photos use the same hero pairs.

**Proposed API.** `KitMotion.heroOpen / heroFlick` (spec T32) and `Slider { style: "media"; relative: true }`.

## 11. System output volume and outputs (services)

**What.** The volume slider drives the player volume and "Play on" only lists this phone. On the device the slider
should drive the system output volume and follow the hardware keys, and Play on should list PipeWire sinks /
headphones; headphones unplugged should pause. Spec T35: a D-Bus `org.tessera.Audio` with `Volume`, `SetVolume`,
`RouteChanged`, `FocusLost(resumable)`.

## 12. Chrome material for floating capsules (Kit)

**What.** The mini player capsule should be a blurred material on GL. On the software renderer `chromeFill` (94 %)
still lets list text read through, so Music paints `groupedRowBackground` tinted with `chromeFill` (opaque).

**Proposed API.** `KitMaterial { }` with an opaque software fallback.
