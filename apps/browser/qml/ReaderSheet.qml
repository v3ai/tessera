// ReaderSheet - placeholder for reader view (distraction-free article text). The page content
// of a live web view is not reachable yet; see README "Known gaps".
import QtQuick
import Tessera.Kit

Sheet {
    id: sheet

    property string pageTitle: ""
    property string pageHost: ""
    signal addToReadingList()

    title: "Reader View"
    detents: ["medium", "large"]
    trailing: NavButton { text: "Done"; bold: true; onClicked: sheet.dismiss() }

    EmptyState {
        objectName: "readerPlaceholder"
        anchors.fill: parent
        anchors.bottomMargin: KitTheme.safeBottom
        iconName: "pencil"
        title: "Reader view is coming"
        message: (sheet.pageHost !== "" ? sheet.pageHost + " - " : "") + "A clean, distraction-free version of the article will appear here. For now you can save the page to read later."
        actionText: "Add to Reading List"
        onAction: { sheet.addToReadingList(); sheet.dismiss() }
    }
}
