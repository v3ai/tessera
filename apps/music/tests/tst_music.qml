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
        compare(findAll(page(c), "albumTile").length, 6)       // recently added
        verify(!find(page(c), "emptyLibrary").visible)
        verify(!c.mini.visible)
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
        tryVerify(() => c.nowPlaying.sheet.position < 300, 3000)
        compare(find(c.nowPlaying, "npTitle").text, Player.current.title)
        compare(find(c.nowPlaying, "npArtist").text, Player.current.artist)
    }

    function test_nowPlayingTransportAndScrubber() {
        const c = make()
        startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.sheet.position < 300, 3000)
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
        // scrub to the middle
        const area = find(np, "scrubArea")
        mouseClick(area, area.width / 2, 10)
        verify(Math.abs(Player.position - Player.duration / 2) < Player.duration * 0.03)
        compare(find(np, "elapsed").text, Library.formatDuration(Player.position))
        // volume
        const vol = find(np, "volumeSlider")
        mouseClick(vol, vol.width * 0.25, vol.height / 2)
        verify(Player.volume < 0.5)
    }

    function test_nowPlayingShuffleRepeatAndQueue() {
        const c = make()
        const album = startAlbum(c)
        c.nowPlaying.open()
        tryVerify(() => c.nowPlaying.sheet.position < 300, 3000)
        const np = c.nowPlaying
        mouseClick(find(np, "shuffleToggle"))
        verify(Player.shuffle)
        mouseClick(find(np, "shuffleToggle"))
        verify(!Player.shuffle)
        mouseClick(find(np, "repeatToggle"))
        compare(Player.repeat, 1)
        mouseClick(find(np, "repeatToggle"))
        compare(Player.repeat, 2)
        mouseClick(find(np, "repeatToggle"))
        compare(Player.repeat, 0)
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
        tryVerify(() => c.nowPlaying.sheet.position < 300, 3000)
        c.tab = 1
        Chrome.showAlbum(Player.current.albumId)
        compare(c.tab, 0)
        const album = pushed(c, 4)
        compare(album.objectName, "albumPage")
        compare(album.albumId, Player.current.albumId)
        tryVerify(() => !c.nowPlaying.presented, 2000)
    }
}
