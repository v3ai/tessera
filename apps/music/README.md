# Music

Plays the music in `~/Music`. Library (Artists, Albums, Songs, Playlists) and Search tabs, a mini player capsule above
the tab bar that grows into an always-dark, artwork-coloured Now Playing card, and an MPRIS2 service so the lock screen
and Control Center can show and control playback.

## What it does

* **Library**: scans `~/Music` (`QStandardPaths::MusicLocation`) recursively for mp3, flac, ogg/opus, m4a/aac, wav, wma,
  reads the tags itself (no TagLib), pulls embedded cover pictures out into a cache, and keeps an index so the next
  start is instant (the scan then runs again in the background and picks up changes by size + mtime).
  Missing tags fall back to the path: `Artist/Album/03 - Title.ext`.
* **Pages**: Library root (four plain rows, 48 pt, accent glyph without a tile, 20 pt title; Recently Added grid of
  up to 12 albums; `Edit` top right opens a sheet: row choice is not built yet, it offers a rescan; **pull the list down
  to rescan** (Kit `PullToRefresh`, spinner while scanning)), Artists (indexed list) -> Artist (Play/Shuffle, albums,
  songs), Albums (2-column grid) -> Album (cover, Play/Shuffle, numbered tracks), Songs (indexed list), Playlists ->
  Playlist, Search (artists, albums, songs).
* **Gestures**: large titles that collapse, edge swipe back, swipe actions on songs (Play Next, Queue; Remove in
  playlists), long press menu (Play Next, Add to Queue, Add to Playlist, Go to Album/Artist, Remove from Playlist),
  playlist create / rename / delete (swipe or long press).
* **Player**: queue with shuffle (current track stays first) and repeat (off / all / one), previous restarts after 3 s,
  volume, seek.
* **Mini player** (`miniPlayer`): 52 pt capsule, 12 pt side insets, 8 pt above the tab bar, opaque chrome fill with a
  hairline and soft shadow; 36 pt art (`miniArt`), title / artist, play-pause (cross-fade + scale swap) and next. Tap
  opens Now Playing with a (0.50, 1.0) spring; dragging it up pulls the card out 1:1 (the card's top edge is the finger)
  and the release (projected past 35 % of the travel or > 500 pt/s up) opens it with (0.50, 0.80) and the velocity.
* **Now Playing** (`NowPlayingCard.qml`, objectName `nowPlaying`; `presented`, `open()`, `close()`): a full-window card
  driven by one progress spring. The mini artwork morphs into the big one, the rest fades in over p 0.3..1, the mini
  player fades over p 0..0.2, the app behind scales to 0.94 and dims 30 %. Drag down anywhere except the sliders
  (buttons hand the drag over) to close: > 120 pt or > 500 pt/s closes with (0.50, 0.80) and the finger velocity,
  otherwise it springs back with (0.40, 0.90). The grabber closes it too. Always dark: two colours from the artwork
  (`ArtPalette`, C++; seed-derived for generated covers) with lightness 0.18..0.32 and saturation <= 0.55, a gradient
  plus two soft blobs (drifting only on GL while playing and without reduce motion), 0.6 s colour cross-fade, white text.
  Big art shrinks to 0.82 while paused (0.45, 0.72); on a track change it is replaced in place (250 ms cross-fade,
  0.98 -> 1.0). Knob-less 7 -> 12 pt scrubber and volume (`MediaSlider.qml`): relative drag, taps do nothing, haptic at
  the ends; the time labels (`elapsedLabel`, `remainingLabel`) follow the scrub and drop 4 pt while dragging. Transport
  at W/2 -100 / 0 / +100 with a 72 pt press highlight. Bottom row: Lyrics, Play on (only "This Phone" until the shell
  exposes outputs), Queue.
* **Queue** (`queueToggle`): the artwork morphs into a 64 pt header (`queueHeader`) with title / artist; "Playing Next"
  with "From <album>" (or Library), Shuffle and Repeat capsule toggles (repeat-one shows a `1` badge), Clear; rows with
  art, title, artist and a drag handle: tap plays, swipe left reveals Remove, drag the handle to reorder (the row lifts
  and follows the finger, the others slide, haptic per slot, autoscroll at the edges). A pull-down at the top of the
  list hands over to the card's dismiss drag.
* **Lyrics** (`lyricsToggle`): same header morph, exclusive with the queue; for now the `lyricsEmpty` placeholder.
* **MPRIS2**: `org.mpris.MediaPlayer2.tessera.music` at `/org/mpris/MediaPlayer2` (Root + Player interfaces,
  `PropertiesChanged`, `Seeked`, metadata with title/artist/album/length/artUrl/trackid). Not exported in mock mode.
* **Mock mode** (`TESSERA_MOCK=1`, also screenshot mode): a fake collection of 5 artists, 8 albums, 51 songs and 2
  playlists, no files, no audio output, no D-Bus; the position is advanced by a timer (frozen in screenshot mode).
* **Degrades**: no `~/Music` or an empty one gives an empty state with "Scan Again"; a file the backend cannot play shows
  an error and skips on (at most once around the queue); no audio device or session bus just means no sound / no MPRIS.

## Structure

```
src/tagreader.*      ID3v1/v2.2-2.4 (+ MPEG duration), FLAC, Ogg Vorbis/Opus, MP4 tag reader (TagInfo)
src/musiclibrary.*   Library singleton: scan, cache (index.json), albums/artists, search, playlists (playlists.json)
src/musicplayer.*    Player singleton: queue, shuffle/repeat, QMediaPlayer engine (mock timer engine in mock mode)
src/mpris.*          MprisService + the two QDBusAbstractAdaptors
src/chrome.h         Chrome singleton: bottom inset shared by all pages, navigation requests from the player card
src/artpalette.*     ArtPalette singleton: Now Playing background colours from cover art (cached) or the album seed
qml/Main.qml         AppWindow { MusicContent }
qml/MusicContent.qml tabs (two NavigationStacks), MusicTabBar, MiniPlayer, NowPlayingCard; scales/dims behind the card
qml/*Page.qml        pages; MediaRow / TrackRow / AlbumTile / AlbumGrid / CategoryRow rows and tiles
qml/NowPlayingCard.qml  the player card (+ MediaSlider, QueuePane, Equalizer)
qml/MiniPlayer.qml   the capsule above the tab bar (tap / 1:1 drag into the card)
qml/TrackMenu.qml    long-press menu + PlaylistPicker + NameSheet
qml/CoverArt.qml     picture or a gradient from the album seed; Glyphs.js app-local icons
```

Data lives in the app's `AppDataLocation` (under `$XDG_DATA_HOME`): `index.json`, `playlists.json`,
`art/<albumhash>.jpg|png`. Songs are identified by a hash of their path; a playlist keeps ids and silently skips
songs that are gone.

## Tests (`scripts/test.sh -L app.music`)

* `tst_tagreader` (C++): ID3v2.3 + v2.4 (UTF-8 and UTF-16, picture, MPEG duration, TLEN), ID3v1, FLAC (comments,
  STREAMINFO duration, picture), Ogg comments, MP4 atoms, path fallback, corrupt/truncated files, extensions.
* `tst_library` (C++): scan of a temp tree, grouping into albums / artists, covers extracted, cache reuse and rescan
  (add / remove files), search, playlists persisting across instances, empty / missing roots, mock determinism, formatting.
* `tst_palette` (C++): dominant and second hue of synthetic covers, lightness / saturation clamp for pale, dark and
  loud images, grey images, seed colours, file loading + cache + fallback.
* `tst_player` (C++): queue, auto-advance, stop at the end, previous, repeat modes, shuffle (every track once,
  deterministic seed, shuffle off restores order), queue editing, volume clamp, the MPRIS mapping and adaptor, and a real
  D-Bus round trip when a session bus exists (skipped otherwise; `dbus-run-session scripts/test.sh -L app.music`).
* `tst_music.qml`: touches through the real UI: Library -> Albums -> Album -> Play, mini player (geometry, tap, 1:1
  drag, flick), now playing (transport, art shrink, relative scrubber and volume drags, bottom row, always dark, dismiss
  by dragging the artwork, small drag springs back, a drag on the scrubber does not dismiss), queue (header morph,
  shuffle / repeat cycle, reorder by the handle, swipe to remove, jump), lyrics placeholder and exclusivity, edge swipe back, swipe actions, context menu,
  playlist create / add / remove / delete, Library root rows (48 pt, glyph) + Edit sheet rescan + pull to refresh
  (`Library.rescanRequests`), search (typing, results, no results, artist result), tab switching, go to album.
* `app.music.shot`: the app starts headless without any QML warning.

## Screenshots

`screens/` (made with `apps/tools/app-shot.sh music ... [--dark]`; `screens/make-screens.sh` regenerates the player
ones): library, albums, album, songs, playlists, search, mini player, now playing (+ paused, mid-drag down, mid-drag up
from the mini player), queue, lyrics placeholder, library-pull (pulled past the refresh threshold), each in light and dark (`*-dark.png`) where it matters. Now Playing
looks the same in both.

## TODO / known gaps

* Playlist reorder by dragging (the queue has a local implementation; a Kit list reorder would serve both).
* The mini player and the scaled content behind the card have no material blur / top radius (software renderer).
* No background playback once the shell kills the process; no gapless or crossfade; no ReplayGain.
* Tag reading: Ogg comments that span several pages are cut at 256 KiB / first pages; ID3 unsynchronisation, APE tags
  and WMA are not parsed (those files fall back to path-derived names); durations of Ogg/Opus/WAV come from the player.
* Cover pictures are masked with a MultiEffect on the GL renderer only (see core request 5); not verified on the device.
* Compilations without an album-artist tag split into one "album" per track artist.
* Synced lyrics (.lrc / tags), ratings, genres, the Home tab ("Recently Played") and sorting options are not built.
* Play on lists only this phone; volume drives the player, not the system output (needs a shell audio service).
* MPRIS `OpenUri` and `TrackList` are not implemented (`HasTrackList=false`).
