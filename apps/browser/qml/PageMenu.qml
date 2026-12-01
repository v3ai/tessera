// PageMenu - the share / page actions sheet of the current page.
import QtQuick
import Tessera.Kit

Sheet {
    id: sheet

    property var store: null
    property string pageUrl: ""
    property string pageTitle: ""
    readonly property bool bookmarked: store ? store.bookmarks.length >= 0 && store.isBookmarked(pageUrl) : false
    readonly property bool inReadingList: store ? store.readingList.length >= 0 && store.isInReadingList(pageUrl) : false
    signal info(string text)
    property bool readerAvailable: false
    property bool readerShown: false
    signal readerRequested()
    signal readerAppearanceRequested()
    signal newTabRequested(string url)
    signal sendRequested()

    title: UrlUtil.displayHost(pageUrl) !== "" ? UrlUtil.displayHost(pageUrl) : "Share"
    detents: ["medium", "large"]
    mediumFraction: 0.62
    leading: NavButton { text: "Close"; onClicked: sheet.dismiss() }

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            ListRow {
                objectName: "menuCopy"
                title: "Copy Link"
                iconName: "copy"
                iconColor: KitTheme.gray
                onClicked: { BrowserEnv.copyText(sheet.pageUrl); sheet.dismiss(); sheet.info("Link copied") }
            }
            ListRow {
                objectName: "menuSend"
                title: "Send to Device"
                subtitle: "Nearby share"
                iconName: "share"
                iconColor: KitTheme.blue
                onClicked: { sheet.dismiss(); sheet.sendRequested() }
            }
            ListRow {
                objectName: "menuNewTab"
                title: "Open in New Tab"
                iconName: "plus"
                iconColor: KitTheme.indigo
                onClicked: { sheet.dismiss(); sheet.newTabRequested(sheet.pageUrl) }
            }
        }
        ListSection {
            ListRow {
                objectName: "menuBookmark"
                title: sheet.bookmarked ? "Remove Bookmark" : "Add Bookmark"
                iconName: "star"
                iconColor: KitTheme.orange
                onClicked: {
                    const on = sheet.store.toggleBookmark(sheet.pageUrl, sheet.pageTitle)
                    sheet.dismiss()
                    sheet.info(on ? "Bookmark added" : "Bookmark removed")
                }
            }
            ListRow {
                objectName: "menuReading"
                title: sheet.inReadingList ? "Remove from Reading List" : "Add to Reading List"
                iconName: "list"
                iconColor: KitTheme.teal
                onClicked: {
                    if (sheet.inReadingList) {
                        sheet.store.removeFromReadingList(sheet.pageUrl)
                        sheet.info("Removed from Reading List")
                    } else {
                        sheet.store.addToReadingList(sheet.pageUrl, sheet.pageTitle)
                        sheet.info("Added to Reading List")
                    }
                    sheet.dismiss()
                }
            }
            ListRow {
                objectName: "menuReader"
                visible: sheet.readerAvailable
                title: sheet.readerShown ? "Hide Reader" : "Show Reader"
                iconName: "list"
                iconColor: KitTheme.green
                onClicked: { sheet.dismiss(); sheet.readerRequested() }
            }
            ListRow {
                objectName: "menuReaderAppearance"
                visible: sheet.readerShown
                title: "Reader Appearance"
                iconName: "pencil"
                iconColor: KitTheme.gray
                chevron: true
                onClicked: { sheet.dismiss(); sheet.readerAppearanceRequested() }
            }
        }
    }
}
