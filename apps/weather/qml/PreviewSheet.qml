// PreviewSheet - a search result's full location page in a large sheet (spec 6.9): "Cancel"
// leaves everything as it was, "Add" saves the place. Nothing is stored until Add.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky

Sheet {
    id: sheet

    property var store: null
    readonly property var place: store ? store.preview : ({})
    readonly property string placeId: place && place.id ? place.id : ""
    readonly property bool known: store && placeId !== "" ? store.indexOf(placeId) >= 0 : false
    signal added(int index)

    function open(result) {
        store.showPreview(result)
        present("large")
    }
    function cancel() {
        dismiss()
    }

    detents: ["large"]
    showHeader: true
    backgroundColor: view.skyTop
    onPresentedChanged: if (!presented && store) closeTimer.restart()
    // Forget the preview once the sheet has left the screen.
    Timer {
        id: closeTimer
        interval: KitMotion.slow
        onTriggered: if (!sheet.presented && sheet.store) sheet.store.clearPreview()
    }

    leading: NavButton {
        objectName: "previewCancel"
        text: "Cancel"
        tint: Sky.ink                          // white on the sky, like the page's own text
        onClicked: sheet.cancel()
    }
    trailing: NavButton {
        objectName: "previewAdd"
        text: sheet.known ? "Added" : "Add"
        bold: true
        enabled: !sheet.known
        tint: Sky.ink
        onClicked: {
            const i = sheet.store.addLocation(sheet.place)
            KitHaptics.notification(KitHaptics.Success)
            sheet.dismiss()
            sheet.added(i)
        }
    }

    LocationView {
        id: view
        objectName: "previewView"
        anchors.fill: parent
        store: sheet.store
        locId: sheet.placeId
        place: sheet.placeId !== "" ? sheet.place : null
        active: sheet.presented
    }
}
