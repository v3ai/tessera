# Music

Plays the music in `~/Music`. Library (Artists, Albums, Songs, Playlists) and Search tabs, a mini player above the
tab bar that expands into a now-playing sheet, and an MPRIS2 service so the lock screen and Control Center can
show and control playback.

## What it does

* **Library**: scans `~/Music` (`QStandardPaths::MusicLocation`) recursively for mp3, flac, ogg/opus, m4a/aac, wav, wma,
  reads the tags itself (no TagLib), pulls embedded cover pictures out into a cache, and keeps an index so the next
  start is instant (the scan then runs again in the background and picks up changes by size + mtime).
  Missing tags fall back to the path: `Artist/Album/03 - Title.ext`.
* **Pages**: Library root (four rows + Recently Added grid), Artists (indexed list) -> Artist (Play/Shuffle, albums,
  songs), Albums (2-column grid) -> Album (cover, Play/Shuffle, numbered tracks), Songs (indexed list), Playlists ->
  Playlist, Search (artists, albums, songs).
* **Gestures**: large titles that collapse, edge swipe back, swipe actions on songs (Play Next, Queue; Remove in
  playlists), long press menu (Play Next, Add to Queue, Add to Playlist, Go to Album/Artist, Remove from Playlist),
  playlist create / rename / delete (swipe or long press).
* **Player**: queue with shuffle (current track stays first) and repeat (off / all / one), previous restarts after 3 s,
  volume, seek. The sheet shows big art that shrinks while paused, a scrubber that thickens under the finger, transport,
  volume, shuffle / queue / repeat. The queue view lists "Playing Next" (tap to jump, swipe to remove, Clear).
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
src/chrome.h         Chrome singleton: bottom inset shared by all pages, navigation requests from the player sheet
qml/Main.qml         AppWindow { MusicContent }
qml/MusicContent.qml tabs (two NavigationStacks), MusicTabBar, MiniPlayer, NowPlaying
qml/*Page.qml        pages; MediaRow / TrackRow / AlbumTile / AlbumGrid / CategoryRow rows and tiles
qml/NowPlaying.qml   the player sheet (+ Scrubber, GlyphButton, Equalizer)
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
* `tst_player` (C++): queue, auto-advance, stop at the end, previous, repeat modes, shuffle (every track once,
  deterministic seed, shuffle off restores order), queue editing, volume clamp, the MPRIS mapping and adaptor, and a real
  D-Bus round trip when a session bus exists (skipped otherwise; `dbus-run-session scripts/test.sh -L app.music`).
* `tst_music.qml`: touches through the real UI: Library -> Albums -> Album -> Play, mini player, now playing
  (transport, scrubber, volume, art shrink, shuffle / repeat / queue), edge swipe back, swipe actions, context menu,
  playlist create / add / remove / delete, search (typing, results, no results, artist result), tab switching, go to album.
* `app.music.shot`: the app starts headless without any QML warning.

## Screenshots

`screens/` (made with `apps/tools/app-shot.sh music ... [--dark]`): library, albums, album, songs, playlists, search,
mini player, now playing, queue, each in light and dark (`*-dark.png`).

## TODO / known gaps

* Queue and playlist reorder by dragging (needs a Kit list reorder, see `docs/core-requests/kit-music.md`).
* No background playback once the shell kills the process; no gapless or crossfade; no ReplayGain.
* Tag reading: Ogg comments that span several pages are cut at 256 KiB / first pages; ID3 unsynchronisation, APE tags
  and WMA are not parsed (those files fall back to path-derived names); durations of Ogg/Opus/WAV come from the player.
* Cover pictures are masked with a MultiEffect on the GL renderer only (see core request 5); not verified on the device.
* Compilations without an album-artist tag split into one "album" per track artist.
* Lyrics, ratings, genres, "Recently Played" and sorting options are not built.
* MPRIS `OpenUri` and `TrackList` are not implemented (`HasTrackList=false`).
