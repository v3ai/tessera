import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

Page {
    id: page
    objectName: "songsPage"
    title: "Songs"

    ListModel { id: sections }
    function refill() { Sections.fill(sections, Library.tracks) }
    Component.onCompleted: refill()
    Connections {
        target: Library
        function onChanged() { page.refill() }
    }

    trailing: NavButton {
        objectName: "shuffleAll"
        text: "Shuffle"
        tint: KitTheme.pink
        enabled: Library.trackCount > 0
        onClicked: Player.shuffleTracks(Library.tracks)
    }

    GroupedListView {
        id: list
        objectName: "songsList"
        anchors.fill: parent
        model: sections
        sectionProperty: "initial"
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l
        rowDelegate: Component {
            TrackRow {
                required property var model
                required property int index
                objectName: "songRow"
                track: Library.tracks[index] ?? ({})
                showAlbum: true
                onActivated: Player.playTracks(Library.tracks, index)
                onMenuRequested: (x, y) => menu.openFor(track, this, x, y)
            }
        }
    }

    TrackMenu {
        id: menu
        anchors.fill: parent
    }
}
