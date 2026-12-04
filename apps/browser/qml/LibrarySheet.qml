// LibrarySheet - bookmarks, reading list and history in one full-height sheet (spec 5.8), switched
// with a segmented control at the top. Downloads is reached from a row at the end of Bookmarks (and
// from the page menu); it shows a back button to Bookmarks instead of the segmented control.
import QtQuick
import Tessera.Kit

Sheet {
    id: sheet

    property var store: null
    property int section: 0
    readonly property var kinds: ["bookmarks", "reading", "history", "downloads"]
    signal openUrl(string url, bool inNewTab)
    signal openPrivate(string url)
    signal info(string text)
    signal installRequested(string name, string path)
    signal clearWebsiteData()

    detents: ["large"]
    backgroundColor: KitTheme.groupedBackground

    function show(index) {
        section = index
        present("large")
    }

    // Local token: the top bar under the grabber.
    readonly property real topBarHeight: 52

    Item {
        anchors.fill: parent

        Item {
            id: topBar
            width: parent.width
            height: sheet.topBarHeight

            SegmentedControl {
                id: seg
                objectName: "librarySections"
                visible: sheet.section < 3
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(KitTheme.margin, (parent.width - width) / 2 - done.width / 2)
                width: Math.min(300, parent.width - done.width - 3 * KitTheme.margin)
                model: ["Bookmarks", "Reading List", "History"]
                currentIndex: Math.min(sheet.section, 2)
                onActivated: (i) => sheet.section = i
            }
            NavButton {
                objectName: "libraryBack"
                visible: sheet.section === 3
                anchors.verticalCenter: parent.verticalCenter
                x: KitTheme.spacing.s
                iconName: "chevron-left"
                text: "Bookmarks"
                onClicked: sheet.section = 0
            }
            KitText {
                visible: sheet.section === 3
                anchors.centerIn: parent
                text: "Downloads"
                font: KitTheme.headline
            }
            NavButton {
                id: done
                objectName: "libraryDone"
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width - width - KitTheme.spacing.s
                text: "Done"
                bold: true
                onClicked: sheet.dismiss()
            }
        }

        Item {
            id: pages
            anchors.fill: parent
            anchors.topMargin: topBar.height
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
                    onOpenPrivate: (u) => { sheet.dismiss(); sheet.openPrivate(u) }
                    onInfo: (t) => sheet.info(t)
                    onInstallRequested: (n, p) => sheet.installRequested(n, p)
                    onShowDownloads: sheet.section = 3
                    onClearWebsiteData: sheet.clearWebsiteData()
                }
            }
        }
    }
}
