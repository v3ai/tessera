import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Music

// Behaviour of the whole app on the mock collection: navigation, playback from the pages, the mini
// player and the now-playing sheet, queue, search, playlists. Warnings fail the test.
TestCase {
    id: tc
    name: "Music"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component { id: contentComp; MusicContent { width: 393; height: 807 } }

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function findAll(item, name, out) {
        out = out || []
        if (item.objectName === name)
            out.push(item)
        for (let i = 0; i < item.children.length; ++i)
            findAll(item.children[i], name, out)
        return out
    }
    function findMenu(item) {
        if (item.openFor !== undefined && item.picker !== undefined)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findMenu(item.children[i])
            if (r)
                return r
        }
        return null
    }
    function typeText(str) {
        for (const ch of str)
            keyClick(ch)
    }
    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 12)
        mouseRelease(item, x1, y1)
    }

    function init() {
        Player.stop()
        Player.shuffle = false
        Player.repeat = 0
        Player.volume = 0.8
        Library.load()
    }
    function make() {
        const c = createTemporaryObject(contentComp, tc)
        verify(c)
        wait(200)
        return c
    }
    function page(c) { return c.libraryStack.currentPage }
    function pushed(c, depth) {
        tryCompare(c.libraryStack, "depth", depth, 4000)
        tryCompare(c.libraryStack, "progress", 1, 4000)
        wait(100)
        return c.libraryStack.currentPage
    }
    function openLibrarySection(c, row, depth) {
        mouseClick(find(page(c), row))
        return pushed(c, depth === undefined ? 2 : depth)
    }
    function openFirstAlbum(c) {
        openLibrarySection(c, "albumsRow")
        mouseClick(findAll(page(c), "albumTile")[0])
        return pushed(c, 3)
    }

    // ---------------------------------------------------------------- library

    function test_libraryPageShowsTheCollection() {
        const c = make()
        compare(page(c).objectName, "libraryPage")
        compare(find(page(c), "artistsRow").value, String(Library.artists.length))
        compare(find(page(c), "albumsRow").value, String(Library.albums.length))
        compare(find(page(c), "songsRow").value, String(Library.trackCount))
        compare(find(page(c), "playlistsRow").value, String(Library.playlists.length))
        verify(Library.trackCount > 30)
        compare(findAll(page(c), "albumTile").length, Math.min(12, Library.albums.length))  // recently added
        verify(!find(page(c), "emptyLibrary").visible)
        verify(!c.mini.visible)
    }

    // Rows: accent glyph (no tile), 48 pt; Edit instead of a rescan glyph; pull down rescans.
    function test_libraryRootRowsEditAndPullToRefresh() {
        const c = make()
        const p = page(c)
        const row = find(p, "albumsRow")
        compare(row.height, 48)
        verify(find(row, "rowGlyph"))
        verify(!find(p, "rescanButton"))
        // Edit says what it will do and offers a rescan
        const before = Library.rescanRequests
        mouseClick(find(p, "editButton"))
        const sheet = find(c, "editSheet") || find(p, "editSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(400)
        const a0 = find(sheet, "action0")
        mouseClick(a0)
        compare(Library.rescanRequests, before + 1)
        tryVerify(() => !sheet.presented, 2000)
        wait(300)
        // pull down past the threshold and let go
        const list = find(p, "libraryList")
        const start = list.mapToItem(tc, list.width / 2, 200)
        mousePress(tc, start.x, start.y)
        for (let i = 1; i <= 12; ++i)
            mouseMove(tc, start.x, start.y + 20 * i, 30)
        mouseRelease(tc, start.x, start.y + 240)
        tryCompare(Library, "rescanRequests", before + 2, 2000)
    }

    function test_albumsGridOpensAnAlbumWithItsTracks() {
        const c = make()
        openLibrarySection(c, "albumsRow")
        compare(page(c).objectName, "albumsPage")
        const tiles = findAll(page(c), "albumTile")
        verify(tiles.length >= 2)
        const first = tiles[0]
        const title = first.album.title
        mouseClick(first)
        const album = pushed(c, 3)
        compare(album.objectName, "albumPage")
        compare(find(album, "albumTitle").text, title)
        compare(findAll(album, "albumTrack").length, album.album.trackCount)
        c.libraryStack.pop()
        tryCompare(c.libraryStack, "depth", 2, 3000)
    }

    function test_edgeSwipeGoesBack() {
        const c = make()
        openLibrarySection(c, "songsRow")
        compare(c.libraryStack.depth, 2)
        drag(c, 4, 400, 300, 400)
        tryCompare(c.libraryStack, "depth", 1, 4000)
    }

    function test_artistsAreSectionedAndOpen() {
        const c = make()
        const p = openLibrarySection(c, "artistsRow")
        compare(p.objectName, "artistsPage")
        const rows = findAll(p, "artistRow")
        verify(rows.length >= 3)
        compare(rows[0].title, Library.artists[0].name)
        mouseClick(rows[0])
        const artist = pushed(c, 3)
        compare(artist.objectName, "artistPage")
        compare(artist.title, Library.artists[0].name)
        verify(findAll(artist, "artistAlbumRow").length >= 1)
    }

    // ---------------------------------------------------------------- playback from pages

    function test_transportControlsAreAccessible() {
        const c = make()
        const album = openFirstAlbum(c)
        const play = find(album, "playButton")
        compare(play.Accessible.role, Accessible.Button)
        verify(play.Accessible.name !== "")
        mouseClick(play)
        tryVerify(() => c.mini.visible && c.mini.opacity === 1, 2000)
        const next = find(c.mini, "miniNext")
        compare(next.Accessible.role, Accessible.Button)
        compare(next.Accessible.name, "Next")
    }

    function test_albumPlayButtonStartsPlaybackAndShowsMiniPlayer() {
        const c = make()
        const album = openFirstAlbum(c)
        mouseClick(find(album, "playButton"))
        verify(Player.playing)
        compare(Player.queue.length, album.album.trackCount)
        compare(Player.current.title, album.album.tracks[0].title)
        tryVerify(() => c.mini.visible && c.mini.opacity === 1, 2000)
        compare(find(c.mini, "miniTitle").text, Player.current.title)
        // bottom padding of lists follows the mini player
        compare(Chrome.bottomInset, c.tabBar.height + c.mini.fullHeight)
        // pause from the mini player
        mouseClick(find(c.mini, "miniPlayPause"))
        verify(!Player.playing)
        mouseClick(find(c.mini, "miniNext"))
        compare(Player.current.title, album.album.tracks[1].title)
        verify(Player.playing)
    }

    function test_tappingATrackPlaysTheAlbumFromThere() {
        const c = make()
        const album = openFirstAlbum(c)
        const rows = findAll(album, "albumTrack")
        mouseClick(rows[2])
        compare(Player.current.title, album.album.tracks[2].title)
        compare(Player.queueIndex, 2)
        verify(findAll(album, "albumTrack")[2].isCurrent)
        verify(!findAll(album, "albumTrack")[1].isCurrent)
    }

    function test_shuffleButtonTurnsShuffleOn() {
        const c = make()
        const album = openFirstAlbum(c)
        mouseClick(find(album, "shuffleButton"))
        verify(Player.shuffle)
        verify(Player.playing)
        compare(Player.queue.length, album.album.trackCount)
    }

    function test_songsListPlaysTheWholeLibrary() {
        const c = make()
        const p = openLibrarySection(c, "songsRow")
        const rows = findAll(p, "songRow")
        verify(rows.length > 5)
        const t = rows[3].track.title
        mouseClick(rows[3])
        compare(Player.current.title, t)
        compare(Player.queue.length, Library.trackCount)
    }

    function test_swipeActionsQueueSongs() {
        const c = make()
        const p = openLibrarySection(c, "songsRow")
        const rows = findAll(p, "songRow")
        mouseClick(rows[0])
        const before = Player.upNext.length
        rows[1].trigger("next")
        compare(Player.upNext.length, before + 1)
        compare(Player.upNext[0].id, rows[1].track.id)
        rows[2].trigger("queue")
        compare(Player.upNext.length, before + 2)
        compare(Player.upNext[Player.upNext.length - 1].id, rows[2].track.id)
    }

    // ---------------------------------------------------------------- now playing

    function startAlbum(c) {
        const album = openFirstAlbum(c)
        mouseClick(find(album, "playButton"))
        tryVerify(() => c.mini.visible, 2000)
        return album
    }

    function test_miniPlayerOpensNowPlaying() {
        const c = make()
        startAlbum(c)
        verify(!c.nowPlaying.presented)
        mouseClick(find(c.mini, "miniCard"), 100, 28)
        tryVerify(() => c.nowPlaying.presented, 2000)
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        compare(find(c.nowPlaying, "npTitle").text, Player.current.title)
        compare(find(c.nowPlaying, "npArtist").text, Player.current.artist)
    }

    function test_nowPlayingTransportAndScrubber() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        const first = Player.current.title
        // pause / resume
        mouseClick(find(np, "playPauseButton"))
        verify(!Player.playing)
        mouseClick(find(np, "playPauseButton"))
        verify(Player.playing)
        // next / previous
        mouseClick(find(np, "nextButton"))
        verify(Player.current.title !== first)
        mouseClick(find(np, "prevButton"))        // within 3 s: back to the first
        compare(Player.current.title, first)
        // art shrinks while paused
        mouseClick(find(np, "playPauseButton"))
        tryVerify(() => find(np, "bigArt").scale < 0.9, 3000)
        mouseClick(find(np, "playPauseButton"))
        tryVerify(() => find(np, "bigArt").scale > 0.97, 3000)
        // a tap on the scrubber does nothing (relative sliders)
        const scrub = find(np, "scrubber")
        const before = Player.position
        mouseClick(scrub, scrub.width * 0.9, scrub.height / 2)
        verify(Math.abs(Player.position - before) < Player.duration * 0.02)
        compare(find(np, "elapsedLabel").text, Library.formatDuration(Player.position))
        // volume: drag left by a quarter of the track lowers it by a quarter
        const vol = find(np, "volumeSlider")
        mousePress(vol, vol.width * 0.5, vol.height / 2)
        for (let i = 1; i <= 6; ++i)
            mouseMove(vol, vol.width * (0.5 - 0.25 * i / 6), vol.height / 2, 30)
        mouseRelease(vol, vol.width * 0.25, vol.height / 2)
        verify(Math.abs(Player.volume - 0.55) < 0.03)
    }

    function test_scrubberRelativeDrag() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        Player.pause()
        Player.seek(Player.duration * 0.2)
        const scrub = find(np, "scrubber")
        const w = scrub.track.width
        const start = Player.position / Player.duration
        // Press at 50 % of the track (not where the value is) and move 30 pt right.
        mousePress(scrub, w * 0.5, scrub.height / 2)
        for (let i = 1; i <= 6; ++i)
            mouseMove(scrub, w * 0.5 + 5 * i, scrub.height / 2, 40)
        verify(scrub.dragging)
        // The track thickens and the labels show the scrub position.
        tryVerify(() => scrub.track.height > 11, 2000)
        compare(find(np, "elapsedLabel").text, Library.formatDuration((start + 30 / w) * Player.duration))
        mouseRelease(scrub, w * 0.5 + 30, scrub.height / 2)
        const expected = (start + 30 / w) * Player.duration
        verify(Math.abs(Player.position - expected) < Player.duration * 0.005)
        verify(Math.abs(Player.position - Player.duration * 0.5) > Player.duration * 0.1)
        tryVerify(() => scrub.track.height < 7.5, 2000)
    }

    function test_bottomRowButtons() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        const row = find(np, "bottomRow")
        const lyr = find(np, "lyricsToggle"), out = find(np, "outputButton"), q = find(np, "queueToggle")
        verify(lyr && out && q)
        // Lyrics, Play on, Queue at W/2 - 100, W/2, W/2 + 100; bottom 21 + 8 pt above the card bottom.
        const cx = (it) => it.mapToItem(np, it.width / 2, 0).x
        verify(Math.abs(cx(lyr) - (393 / 2 - 100)) < 1)
        verify(Math.abs(cx(out) - 393 / 2) < 1)
        verify(Math.abs(cx(q) - (393 / 2 + 100)) < 1)
        const bottom = row.mapToItem(np, 0, row.height).y
        verify(Math.abs(bottom - (807 - KitTheme.safeBottom - 8)) < 1)
        // Shuffle / repeat are no longer in the bottom row.
        verify(find(row, "shuffleToggle") === null)
        verify(find(row, "repeatToggle") === null)
        // Play on shows this phone.
        mouseClick(out)
        tryVerify(() => find(np, "outputMenu").visible, 1000)
        mouseClick(find(np, "outputMenu"), 20, 20)
        tryVerify(() => !find(np, "outputMenu").visible, 2000)
    }

    function test_nowPlayingIsAlwaysDark() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        verify(np.primary.hslLightness <= 0.33)
        verify(np.secondary.hslLightness <= 0.33)
        compare(find(np, "npTitle").color, Qt.color("white"))
    }

    // ---------------------------------------------------------------- the card: drag and morph

    function test_dismissByDraggingArtwork() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        const art = find(np, "bigArt")
        const p = art.mapToItem(tc, art.width / 2, art.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(tc, p.x, p.y + 25 * i, 80)
        // follows the finger 1:1 (the card's top edge moved by the finger travel)
        verify(Math.abs(np.card.y - (10 + 200)) < 12)
        mouseRelease(tc, p.x, p.y + 200)
        tryCompare(np, "presented", false, 2000)
        tryVerify(() => !np.visible, 3000)
        tryVerify(() => c.mini.opacity > 0.99, 2000)
    }

    function test_dragBelowThresholdSpringsBack() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        const art = find(np, "bigArt")
        const p = art.mapToItem(tc, art.width / 2, art.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 6; ++i)
            mouseMove(tc, p.x, p.y + 10 * i, 80)
        wait(150)
        mouseRelease(tc, p.x, p.y + 60)
        verify(np.presented)
        tryVerify(() => np.progress > 0.99 && Math.abs(np.card.y - 10) < 1, 3000)
    }

    function test_dragOnScrubberDoesNotDismiss() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        const scrub = find(np, "scrubber")
        const p = scrub.mapToItem(tc, scrub.width / 2, scrub.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(tc, p.x, p.y + 25 * i, 80)
        mouseRelease(tc, p.x, p.y + 200)
        wait(300)
        verify(np.presented)
        verify(np.progress > 0.99)
    }

    function test_miniDragOpens1to1() {
        const c = make()
        startAlbum(c)
        const np = c.nowPlaying
        const card = find(c.mini, "miniCard")
        const p = card.mapToItem(tc, card.width / 2, card.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 6; ++i)
            mouseMove(tc, p.x, p.y - 25 * i, 80)
        // the card's top edge is under the finger
        verify(np.dragging)
        verify(Math.abs(np.card.y - (p.y - 150)) <= 2)
        // the artwork is part way between the mini art and the big art
        const art = find(np, "bigArt")
        verify(art.width > 36 && art.width < 330)
        // rest, then let go: 150 of ~650 pt is less than 35 % of the travel, so it goes back down
        wait(200)
        mouseRelease(tc, p.x, p.y - 150)
        tryVerify(() => !np.dragging, 1000)
        tryVerify(() => !np.visible, 3000)
        verify(!np.presented)
    }

    function test_flickOpens() {
        const c = make()
        startAlbum(c)
        const np = c.nowPlaying
        const card = find(c.mini, "miniCard")
        const p = card.mapToItem(tc, card.width / 2, card.height / 2)
        mousePress(tc, p.x, p.y)
        mouseMove(tc, p.x, p.y - 20, 16)
        mouseMove(tc, p.x, p.y - 50, 16)
        mouseMove(tc, p.x, p.y - 90, 16)
        mouseRelease(tc, p.x, p.y - 90, Qt.LeftButton, Qt.NoModifier, 10)
        tryCompare(np, "presented", true, 1000)
        tryVerify(() => np.progress > 0.99, 3000)
    }

    function test_miniPlayerGeometryAndTap() {
        const c = make()
        startAlbum(c)
        const card = find(c.mini, "miniCard")
        const tl = card.mapToItem(c, 0, 0)
        compare(tl.x, 12)
        compare(card.width, 393 - 24)
        compare(card.height, 52)
        compare(card.radius, 26)
        // 8 pt above the tab bar
        verify(Math.abs(tl.y + card.height + 8 - c.tabBar.mapToItem(c, 0, 0).y) < 0.5)
        const art = find(c.mini, "miniArt")
        compare(art.width, 36)
        compare(art.mapToItem(card, 0, 0).x, 8)
        // tap (not on a control) opens
        mouseClick(card, 120, 26)
        tryCompare(c.nowPlaying, "presented", true, 1000)
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        // the content behind is scaled and the mini player has faded
        verify(Math.abs(find(c, "musicContent").scale - 0.94) < 0.005)
        verify(c.mini.opacity < 0.01)
        // the grabber closes it
        mouseClick(find(c.nowPlaying, "grabber"))
        tryCompare(c.nowPlaying, "presented", false, 1000)
        tryVerify(() => !c.nowPlaying.visible, 3000)
    }

    // ---------------------------------------------------------------- queue and lyrics

    function openPane(c, toggle) {
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        mouseClick(find(c.nowPlaying, toggle))
        tryVerify(() => c.nowPlaying.paneProgress > 0.9995, 3000)
        return c.nowPlaying
    }

    function test_queueHeaderShowsCurrent() {
        const c = make()
        startAlbum(c)
        const np = openPane(c, "queueToggle")
        const header = find(np, "queueHeader")
        verify(header.visible && header.opacity > 0.95)
        compare(find(header, "headerTitle").text, Player.current.title)
        // the artwork moved into the 64 pt header
        const art = find(np, "bigArt")
        verify(Math.abs(art.width - 64) < 1)
        const a = art.mapToItem(np.card, 0, 0)
        verify(Math.abs(a.x - 28) < 1 && Math.abs(a.y - 40) < 1)
        compare(find(np, "queueSource").text, "From " + Player.current.album)
        // closing the queue reverses the morph
        mouseClick(find(np, "queueToggle"))
        tryVerify(() => np.paneProgress < 0.01, 3000)
        tryVerify(() => art.width > 300, 3000)
    }

    function test_repeatCycleInQueue() {
        const c = make()
        startAlbum(c)
        const np = openPane(c, "queueToggle")
        mouseClick(find(np, "shuffleToggle"))
        verify(Player.shuffle)
        mouseClick(find(np, "shuffleToggle"))
        verify(!Player.shuffle)
        const rep = find(np, "repeatToggle")
        mouseClick(rep)
        compare(Player.repeat, 1)
        verify(rep.active)
        mouseClick(rep)
        compare(Player.repeat, 2)
        compare(rep.badge, "1")
        mouseClick(rep)
        compare(Player.repeat, 0)
        verify(!rep.active)
    }

    function test_reorderMovesItem() {
        const c = make()
        startAlbum(c)
        const np = openPane(c, "queueToggle")
        const first = Player.upNext[0].title
        const second = Player.upNext[1].title
        const third = Player.upNext[2].title
        tryVerify(() => findAll(np, "queueHandle").length >= 3, 2000)
        const h = findAll(np, "queueHandle")[0]
        const p = h.mapToItem(tc, h.width / 2, h.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(tc, p.x, p.y + 14 * i, 80)
        mouseRelease(tc, p.x, p.y + 112)
        compare(Player.upNext[0].title, second)
        compare(Player.upNext[1].title, third)
        compare(Player.upNext[2].title, first)
        verify(np.presented)
    }

    function test_queueSwipeRemoves() {
        const c = make()
        startAlbum(c)
        const np = openPane(c, "queueToggle")
        const n = Player.upNext.length
        const second = Player.upNext[1].title
        tryVerify(() => findAll(np, "queueRow").length >= 2, 2000)
        // nothing red at rest
        const removes = findAll(np, "queueRemove")
        for (let i = 0; i < removes.length; ++i)
            verify(!removes[i].visible)
        const row = findAll(np, "queueRow")[0]
        const p = row.mapToItem(tc, row.width / 2, row.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 6; ++i)
            mouseMove(tc, p.x - 18 * i, p.y, 80)
        mouseRelease(tc, p.x - 108, p.y)
        const rm = findAll(np, "queueRemove")[0]
        tryVerify(() => rm.visible && Math.abs(rm.width - 88) < 1, 2000)
        mouseClick(rm)
        compare(Player.upNext.length, n - 1)
        compare(Player.upNext[0].title, second)
    }

    function test_lyricsPlaceholder() {
        const c = make()
        startAlbum(c)
        const np = openPane(c, "lyricsToggle")
        verify(np.showLyrics)
        tryVerify(() => find(np, "lyricsEmpty").visible && find(np, "lyricsPane").opacity > 0.95, 2000)
        verify(find(np, "lyricsToggle").active)
    }

    function test_lyricsAndQueueExclusive() {
        const c = make()
        startAlbum(c)
        const np = openPane(c, "lyricsToggle")
        mouseClick(find(np, "queueToggle"))
        verify(np.showQueue)
        verify(!np.showLyrics)
        tryVerify(() => find(np, "lyricsPane").opacity < 0.01 && find(np, "queuePane").opacity > 0.95, 3000)
        mouseClick(find(np, "lyricsToggle"))
        verify(np.showLyrics)
        verify(!np.showQueue)
        mouseClick(find(np, "lyricsToggle"))
        verify(!np.showLyrics)
        tryVerify(() => np.paneProgress < 0.01, 3000)
    }

    function test_nowPlayingShuffleRepeatAndQueue() {
        const c = make()
        const album = startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        const np = c.nowPlaying
        // queue
        verify(find(np, "queuePane").opacity < 0.1)
        mouseClick(find(np, "queueToggle"))
        tryVerify(() => find(np, "queuePane").opacity > 0.95, 2000)
        tryVerify(() => findAll(np, "queueRow").length >= 3, 2000)
        compare(Player.upNext.length, album.album.trackCount - 1)
        const row = findAll(np, "queueRow")[1]
        const target = row.title
        mouseClick(row)
        compare(Player.current.title, target)
        // art comes back
        mouseClick(find(np, "queueToggle"))
        tryVerify(() => find(np, "bigArt").opacity > 0.95, 2000)
    }

    function test_nowPlayingEndsAtTheLastTrackAndStops() {
        const c = make()
        startAlbum(c)
        const n = Player.queue.length
        for (let i = 0; i < n - 1; ++i)
            Player.next()
        verify(!Player.hasNext)
        Player.advance(Player.duration)
        verify(!Player.playing)
        compare(Player.position, 0)
        verify(c.mini.visible)              // still there, paused
    }

    // ---------------------------------------------------------------- context menu, playlists

    function test_longPressMenuAddsToQueue() {
        const c = make()
        const p = openLibrarySection(c, "songsRow")
        const row = findAll(p, "songRow")[4]
        const tm = findMenu(p)
        verify(tm)
        tm.openFor(row.track, row, 20, 20)
        tryVerify(() => tm.menu.presented, 2000)
        tm.menu.triggered(0)                  // Play Next
        compare(Player.current.id, row.track.id)    // nothing was playing: starts it
        tm.openFor(Library.tracks[7], row, 20, 20)
        tm.menu.triggered(1)                  // Add to Queue
        compare(Player.upNext[Player.upNext.length - 1].id, Library.tracks[7].id)
    }

    function test_createPlaylistAndAddSongs() {
        const c = make()
        const before = Library.playlists.length
        const p = openLibrarySection(c, "playlistsRow")
        compare(p.objectName, "playlistsPage")
        compare(findAll(p, "playlistRow").length, before)
        mouseClick(find(p, "newPlaylist"))
        const sheet = find(p, "nameSheet")
        tryVerify(() => sheet.presented, 2000)
        const confirm = find(sheet, "nameConfirm")
        verify(!confirm.enabled)               // empty name
        const field = find(sheet, "nameField")
        field.text = "Test Mix"
        verify(confirm.enabled)
        sheet.commit()
        compare(Library.playlists.length, before + 1)
        const id = Library.playlists[before].id
        compare(Library.playlists[before].name, "Test Mix")
        tryCompare(p, "visible", true)
        tryVerify(() => findAll(p, "playlistRow").length === before + 1, 2000)

        Library.addToPlaylist(id, Library.tracks[0].id)
        Library.addToPlaylist(id, Library.tracks[1].id)
        const rows = findAll(p, "playlistRow")
        mouseClick(rows[rows.length - 1])
        const pl = pushed(c, 3)
        compare(pl.objectName, "playlistPage")
        compare(findAll(pl, "playlistTrack").length, 2)
        mouseClick(find(pl, "shuffleButton"))
        verify(Player.playing)
        compare(Player.queue.length, 2)
        // swipe-remove the first song
        findAll(pl, "playlistTrack")[0].removeRequested()
        tryVerify(() => findAll(pl, "playlistTrack").length === 1, 2000)
        Library.deletePlaylist(id)
    }

    function test_playlistPickerAddsTheSong() {
        const c = make()
        const p = openLibrarySection(c, "songsRow")
        const tm = findMenu(p)
        verify(tm)
        const pl = Library.playlists[0]
        const count = pl.count
        const t = Library.tracks[3]
        tm.picker.pick([t.id])
        tryVerify(() => tm.picker.presented, 2000)
        wait(300)
        const rows = findAll(tm.picker, "pickPlaylist")
        compare(rows.length, Library.playlists.length)
        mouseClick(rows[0])
        compare(Library.playlistById(pl.id).count, count + 1)
        tryVerify(() => !tm.picker.presented, 2000)
    }

    // ---------------------------------------------------------------- search

    function test_searchFindsArtistsAlbumsAndSongs() {
        const c = make()
        c.tabBar.selected(1)
        c.tab = 1
        wait(100)
        const sp = c.searchStack.currentPage
        compare(sp.objectName, "searchPage")
        verify(find(sp, "searchHint").visible)
        const input = find(sp, "searchInput")
        input.forceActiveFocus()
        typeText("night")
        tryCompare(sp, "query", "night")
        verify(!find(sp, "searchHint").visible)
        tryVerify(() => findAll(sp, "resultAlbum").length === 1, 2000)       // the album Night Transit
        compare(findAll(sp, "resultAlbum")[0].title, "Night Transit")
        verify(findAll(sp, "resultSong").length >= 1)          // Midnight Ticket, tracks of Night Transit
        // tapping a song plays it
        const row = findAll(sp, "resultSong")[0]
        mouseClick(row)
        compare(Player.current.id, row.track.id)
        // nothing matches
        input.text = ""
        typeText("zzzzqq")
        tryCompare(sp, "query", "zzzzqq")
        verify(sp.none)
        verify(find(sp, "searchHint").visible)
        compare(find(sp, "searchHint").title, "No Results")
    }

    function test_artistResultOpensTheArtist() {
        const c = make()
        c.tab = 1
        const sp = c.searchStack.currentPage
        const input = find(sp, "searchInput")
        input.forceActiveFocus()
        typeText("mira")
        tryVerify(() => findAll(sp, "resultArtist").length === 1, 2000)
        mouseClick(findAll(sp, "resultArtist")[0])
        tryCompare(c.searchStack, "depth", 2, 3000)
        tryCompare(c.searchStack, "progress", 1, 3000)
        compare(c.searchStack.currentPage.objectName, "artistPage")
    }

    function test_tabsSwitchAndKeepTheirStacks() {
        const c = make()
        openLibrarySection(c, "songsRow")
        mouseClick(find(c.tabBar, "tab1"))
        compare(c.tab, 1)
        verify(c.searchStack.visible)
        verify(!c.libraryStack.visible)
        mouseClick(find(c.tabBar, "tab0"))
        compare(c.libraryStack.depth, 2)          // still where we left it
        mouseClick(find(c.tabBar, "tab0"))        // tapping the current tab pops to the root
        tryCompare(c.libraryStack, "depth", 1, 3000)
    }

    function test_goToAlbumFromThePlayer() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.progress > 0.9995, 3000)
        c.tab = 1
        Chrome.showAlbum(Player.current.albumId)
        compare(c.tab, 0)
        const album = pushed(c, 4)
        compare(album.objectName, "albumPage")
        compare(album.albumId, Player.current.albumId)
        tryVerify(() => !c.nowPlaying.presented, 2000)
    }
}
