import QtQuick
import Tessera.Kit
import TesseraApp.Music

// The long-press menu for a song (and the playlist picker behind "Add to Playlist").
// Declare one per page, filling it:   TrackMenu { id: menu; anchors.fill: parent }
//   onLongPressed: menu.openFor(track, this, x, y)
//   menu.openFor(track, item, x, y, { playlistId: id, playlistIndex: i })  // adds "Remove from Playlist"
Item {
    id: root
    property var track: ({})
    property string playlistId
    property int playlistIndex: -1
    property bool navigate: true
    property var _actions: []
    readonly property alias menu: menu
    readonly property alias picker: picker

    function openFor(t, item, x, y, opts) {
        track = t
        playlistId = opts && opts.playlistId ? opts.playlistId : ""
        playlistIndex = opts && opts.playlistIndex !== undefined ? opts.playlistIndex : -1
        const rows = [
            { text: "Play Next", icon: "add-next", key: "next" },
            { text: "Add to Queue", icon: "queue", key: "queue" },
            { text: "Add to Playlist…", icon: "playlist", key: "playlist" }
        ]
        if (navigate) {
            rows.push({ text: "Go to Album", icon: "disc", key: "album" })
            rows.push({ text: "Go to Artist", icon: "mic", key: "artist" })
        }
        if (playlistId !== "")
            rows.push({ text: "Remove from Playlist", icon: "trash", destructive: true, key: "remove" })
        _actions = rows.map(r => r.key)
        menu.popupFrom(item, x, y, rows)
    }

    ContextMenu {
        id: menu
        objectName: "trackMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const key = root._actions[i]
            if (key === "next")
                Player.enqueueNext(root.track)
            else if (key === "queue")
                Player.enqueueLast(root.track)
            else if (key === "playlist")
                picker.pick([root.track.id])
            else if (key === "album")
                Chrome.showAlbum(root.track.albumId)
            else if (key === "artist")
                Chrome.showArtist(root.track.albumArtist)
            else if (key === "remove")
                Library.removeFromPlaylist(root.playlistId, root.playlistIndex)
        }
    }
    PlaylistPicker {
        id: picker
        objectName: "playlistPicker"
        anchors.fill: parent
    }
}
