import QtQuick
import Tessera.Kit
import TesseraApp.Music

// One song: swipe left for "Play Next" / "Queue", long press for the context menu.
//   TrackRow { track: model.track; onActivated: ...; onMenuRequested: (x, y) => menu.popupFrom(this, x, y) }
SwipeActions {
    id: root
    property var track: ({})
    property bool showArt: true
    property bool showNumber: false           // track number instead of art (album pages)
    property bool showAlbum: false            // subtitle: "Artist - Album" instead of "Artist"
    property bool swipeable: true
    property bool removable: false           // adds a trailing "Remove" swipe action (playlists)
    signal activated()
    signal removeRequested()
    signal menuRequested(real x, real y)

    readonly property bool isCurrent: Player.active && Player.current.id === track.id

    actions: !swipeable ? [] : removable ? [
        { name: "next", text: "Play Next", color: KitTheme.blue },
        { name: "queue", text: "Queue", color: KitTheme.orange },
        { name: "remove", text: "Remove", color: KitTheme.red }
    ] : [
        { name: "next", text: "Play Next", color: KitTheme.blue },
        { name: "queue", text: "Queue", color: KitTheme.orange }
    ]
    onTriggered: (name) => {
        if (name === "remove") {
            removeRequested()
            return
        }
        if (name === "next")
            Player.enqueueNext(track)
        else
            Player.enqueueLast(track)
        KitHaptics.notification(KitHaptics.Success)
        close()
    }

    MediaRow {
        objectName: "trackRow"
        isFirst: root.isFirst
        isLast: root.isLast
        cornerRadius: root.cornerRadius
        title: root.track.title ?? ""
        subtitle: root.showAlbum ? (root.track.artist ?? "") + " · " + (root.track.album ?? "") : (root.showNumber ? "" : (root.track.artist ?? ""))
        value: Library.formatDuration(root.track.duration ?? 0)
        art: root.track.art ?? ""
        seed: root.track.seed ?? ""
        showArt: root.showArt && !root.showNumber
        artSize: 44
        leadingText: root.showNumber ? String(root.track.track > 0 ? root.track.track : "") : ""
        active: root.isCurrent
        implicitHeight: root.showNumber ? 48 : (root.showArt ? 60 : 52)
        onClicked: root.activated()
        onLongPressed: (x, y) => root.menuRequested(x, y)
    }
}
