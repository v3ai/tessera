// LibrarySheet - bookmarks, reading list, history and downloads in one full-height sheet with a
// tab bar at the bottom. Each section is a Page with a large title that collapses on scroll.
import QtQuick
import Tessera.Kit

Sheet {
    id: sheet

    property var store: null
    property int section: 0
    readonly property var kinds: ["bookmarks", "reading", "history", "downloads"]
    signal openUrl(string url, bool inNewTab)
    signal info(string text)

    detents: ["large"]
    backgroundColor: KitTheme.groupedBackground

    function show(index) {
        section = index
        present("large")
    }

    Item {
        anchors.fill: parent

        Item {
            id: pages
            anchors.fill: parent
            anchors.bottomMargin: tabs.height
            clip: true
            Repeater {
                model: sheet.kinds
                delegate: LibraryList {
                    required property string modelData
                    required property int index
                    objectName: "library_" + modelData
                    anchors.fill: parent
                    kind: modelData
                    store: sheet.store
                    visible: index === sheet.section
                    onOpenUrl: (u, n) => { sheet.dismiss(); sheet.openUrl(u, n) }
                    onInfo: (t) => sheet.info(t)
                    onDismissRequested: sheet.dismiss()
                }
            }
        }

        TabBar {
            id: tabs
            objectName: "libraryTabs"
            anchors.bottom: parent.bottom
            width: parent.width
            model: [
                { title: "Bookmarks", icon: "star" },
                { title: "Reading", icon: "list" },
                { title: "History", icon: "clock" },
                { title: "Downloads", icon: "arrow-down" }
            ]
            currentIndex: sheet.section
            onSelected: (i) => sheet.section = i
        }
    }
}
