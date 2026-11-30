import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Presentation"
    property Item gallery: null

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Overlays"
            ListRow { objectName: "showSheet"; title: "Sheet (medium and large)"; chevron: true; onClicked: page.gallery.sheet.present("medium") }
            ListRow { objectName: "showActionSheet"; title: "Action sheet"; chevron: true; onClicked: page.gallery.actionSheet.present() }
            ListRow { objectName: "showAlert"; title: "Alert"; chevron: true; onClicked: page.gallery.alert.present() }
            ListRow {
                id: menuRow
                objectName: "menuRow"
                title: "Context menu"
                subtitle: "Press and hold this row"
                onLongPressed: (x, y) => page.gallery.menu.popupFrom(menuRow, x, y)
            }
        }
        ListSection {
            header: "Result"
            ListRow { objectName: "lastAction"; title: "Last choice"; value: page.gallery && page.gallery.lastAction !== "" ? page.gallery.lastAction : "none" }
        }
    }
}
