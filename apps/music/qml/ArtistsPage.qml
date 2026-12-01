import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

Page {
    id: page
    objectName: "artistsPage"
    title: "Artists"

    ListModel { id: sections }
    function refill() { Sections.fill(sections, Library.artists) }
    Component.onCompleted: refill()
    Connections {
        target: Library
        function onChanged() { page.refill() }
    }

    GroupedListView {
        objectName: "artistsList"
        anchors.fill: parent
        model: sections
        sectionProperty: "initial"
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l
        rowDelegate: Component {
            MediaRow {
                required property var model
                required property int index
                readonly property var artist: Library.artists[index] ?? ({})
                objectName: "artistRow"
                title: artist.name ?? ""
                subtitle: Sections.plural(artist.albumCount ?? 0, "album", "albums")
                art: artist.art ?? ""
                seed: artist.seed ?? ""
                round: true
                chevron: true
                onClicked: if (page.stack) page.stack.push(Qt.resolvedUrl("ArtistPage.qml"), { artistId: artist.id })
            }
        }
    }
}
