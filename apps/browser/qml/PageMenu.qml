// PageMenu - the page actions sheet: share/copy/bookmark/reader for the current page. In the
// compact layout it is also the More menu (forward, new tabs, all tabs, bookmarks, history), and it
// ends with the bar layout choice.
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
    property bool compact: false
    property string barLayout: "compact"
    property int tabCount: 1
    property bool canGoForward: false
    readonly property bool hasPage: !UrlUtil.isStart(pageUrl)
    signal forwardRequested()
    signal newPrivateTabRequested()
    signal tabsRequested()
    signal libraryRequested(int section)
    signal layoutChosen(string layout)
    property bool readerAvailable: false
    property bool readerShown: false
    signal readerRequested()
    signal readerAppearanceRequested()
    signal newTabRequested(string url)
    signal sendRequested()
    // Find, text size and desktop site (spec 5.9).
    property int zoomPercent: 100
    property bool canZoomOut: true
    property bool canZoomIn: true
    property bool desktopMode: false
    signal findRequested()
    signal zoomStep(int dir)
    signal desktopToggled()

    title: UrlUtil.displayHost(pageUrl) !== "" ? UrlUtil.displayHost(pageUrl) : (compact ? "Browser" : "Share")
    detents: ["medium", "large"]
    mediumFraction: 0.62
    leading: NavButton { text: "Close"; onClicked: sheet.dismiss() }

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            objectName: "menuNavigation"
            visible: sheet.compact
            ListRow {
                objectName: "menuForward"
                title: "Forward"
                iconName: "chevron-right"
                iconColor: KitTheme.blue
                enabled: sheet.canGoForward
                opacity: enabled ? 1 : 0.4
                onClicked: { sheet.dismiss(); sheet.forwardRequested() }
            }
            ListRow {
                objectName: "menuTabs"
                title: "Show All Tabs"
                value: String(sheet.tabCount)
                iconName: "list"
                iconColor: KitTheme.indigo
                onClicked: { sheet.dismiss(); sheet.tabsRequested() }
            }
            ListRow {
                objectName: "menuNewEmptyTab"
                title: "New Tab"
                iconName: "plus"
                iconColor: KitTheme.blue
                onClicked: { sheet.dismiss(); sheet.newTabRequested("") }
            }
            ListRow {
                objectName: "menuNewPrivateTab"
                title: "New Private Tab"
                iconName: "lock"
                iconColor: KitTheme.gray
                onClicked: { sheet.dismiss(); sheet.newPrivateTabRequested() }
            }
            ListRow {
                objectName: "menuBookmarks"
                title: "Bookmarks"
                iconName: "star"
                iconColor: KitTheme.orange
                onClicked: { sheet.dismiss(); sheet.libraryRequested(0) }
            }
            ListRow {
                objectName: "menuHistory"
                title: "History"
                iconName: "clock"
                iconColor: KitTheme.gray
                onClicked: { sheet.dismiss(); sheet.libraryRequested(2) }
            }
        }
        ListSection {
            visible: sheet.hasPage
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
            visible: sheet.hasPage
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
                objectName: "menuFind"
                title: "Find on Page"
                iconName: "search"
                iconColor: KitTheme.gray
                onClicked: { sheet.dismiss(); sheet.findRequested() }
            }
            ListRow {
                objectName: "menuTextSize"
                title: "Text Size"
                iconName: "list"
                iconColor: KitTheme.blue
                selectable: false                    // the buttons inside take the taps
                Row {
                    spacing: KitTheme.spacing.xs
                    NavButton {
                        objectName: "textSmaller"
                        anchors.verticalCenter: parent.verticalCenter
                        text: "A−"
                        enabled: sheet.canZoomOut
                        onClicked: { KitHaptics.selection(); sheet.zoomStep(-1) }
                    }
                    KitText {
                        objectName: "textZoomLabel"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 52
                        horizontalAlignment: Text.AlignHCenter
                        text: sheet.zoomPercent + " %"
                        color: KitTheme.secondaryLabel
                        elide: Text.ElideNone
                    }
                    NavButton {
                        objectName: "textLarger"
                        anchors.verticalCenter: parent.verticalCenter
                        text: "A+"
                        bold: true
                        enabled: sheet.canZoomIn
                        onClicked: { KitHaptics.selection(); sheet.zoomStep(1) }
                    }
                }
            }
            ListRow {
                objectName: "menuDesktop"
                title: sheet.desktopMode ? "Request Mobile Website" : "Request Desktop Website"
                iconName: "globe"
                iconColor: KitTheme.indigo
                onClicked: { sheet.dismiss(); sheet.desktopToggled() }
            }
            ListRow {
                objectName: "menuDownloads"
                title: "Downloads"
                iconName: "arrow-down"
                iconColor: KitTheme.green
                chevron: true
                onClicked: { sheet.dismiss(); sheet.libraryRequested(3) }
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
        ListSection {
            objectName: "menuLayout"
            header: "Bar Layout"
            ListRow {
                objectName: "layoutCompact"
                title: "Compact"
                subtitle: "One floating row"
                checkmark: sheet.barLayout === "compact"
                onClicked: sheet.layoutChosen("compact")
            }
            ListRow {
                objectName: "layoutBottom"
                title: "Bottom"
                subtitle: "Address above a toolbar"
                checkmark: sheet.barLayout === "bottom"
                onClicked: sheet.layoutChosen("bottom")
            }
            ListRow {
                objectName: "layoutTop"
                title: "Top"
                subtitle: "Address at the top, toolbar at the bottom"
                checkmark: sheet.barLayout === "top"
                onClicked: sheet.layoutChosen("top")
            }
        }
    }
}
