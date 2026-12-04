// LibraryList - one section of the library sheet: bookmarks, reading list, history or downloads.
// Search field, inset grouped rows, swipe actions and a context menu on long press. History rows
// carry a site plate and the visit time; History and Downloads have "Clear" at the bottom left.
import QtQuick
import Tessera.Kit
import "MockSite.js" as Mock

Item {
    id: page

    property string kind: "bookmarks"        // bookmarks | reading | history | downloads
    property var store: null
    property string query: ""
    readonly property int count: _entries
    readonly property string title: kind === "bookmarks" ? "Bookmarks" : kind === "reading" ? "Reading List" : kind === "history" ? "History" : "Downloads"
    readonly property bool hasBottomBar: kind === "history" || kind === "downloads"
    signal openUrl(string url, bool inNewTab)
    signal openPrivate(string url)
    signal info(string text)
    signal showDownloads()
    signal installRequested(string name, string path)      // a downloaded AppImage was tapped
    signal clearWebsiteData()

    // Local tokens (spec 5.8, est.).
    readonly property real bottomBarHeight: 44
    readonly property var _palette: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.pink, KitTheme.teal, KitTheme.indigo, KitTheme.purple]

    property int _entries: 0
    ListModel { id: rows }

    function refill() {
        rows.clear()
        _entries = 0
        if (!store)
            return
        const q = query.trim().toLowerCase()
        const match = (e) => q === "" || (e.title || "").toLowerCase().indexOf(q) >= 0 || (e.url || "").toLowerCase().indexOf(q) >= 0
        const add = (title, subtitle, url, section, read, path, size, time, timeText) => {
            rows.append({ title: title, subtitle: subtitle, url: url, section: section, read: read, path: path,
                          size: size, time: time, timeText: timeText, special: "" })
            ++_entries
        }
        if (kind === "bookmarks") {
            for (const e of store.bookmarks)
                if (match(e))
                    add(e.title, UrlUtil.shortUrl(e.url), e.url, "", false, "", 0, 0, "")
            if (q === "")
                rows.append({ title: "Downloads", subtitle: "", url: "", section: "", read: false, path: "",
                              size: 0, time: 0, timeText: "", special: "downloads" })
        } else if (kind === "reading") {
            const items = store.readingList.filter(match)
            for (const e of items.filter(x => !x.read))
                add(e.title, UrlUtil.shortUrl(e.url), e.url, "Unread", false, "", 0, 0, "")
            for (const e of items.filter(x => x.read))
                add(e.title, UrlUtil.shortUrl(e.url), e.url, "Read", true, "", 0, 0, "")
        } else if (kind === "history") {
            for (const e of store.historyEntries(query))
                add(e.title, UrlUtil.displayHost(e.url), e.url, e.section, false, "", 0, e.time, e.timeText)
        } else {
            for (const e of store.downloads)
                if (q === "" || e.name.toLowerCase().indexOf(q) >= 0)
                    add(e.name, BrowserEnv.humanSize(e.size), "", "", false, e.path, e.size, 0, "")
        }
    }
    onQueryChanged: refill()
    onStoreChanged: refill()
    Component.onCompleted: refill()
    Connections {
        target: page.store
        function onBookmarksChanged() { if (page.kind === "bookmarks") page.refill() }
        function onReadingListChanged() { if (page.kind === "reading") page.refill() }
        function onHistoryChanged() { if (page.kind === "history") page.refill() }
        function onDownloadsChanged() { if (page.kind === "downloads") page.refill() }
    }

    function act(name, m) {
        if (name === "delete") {
            if (kind === "bookmarks") store.removeBookmark(m.url)
            else if (kind === "reading") store.removeFromReadingList(m.url)
            else if (kind === "history") store.removeHistory(m.url, m.time)
            else store.removeDownload(m.path)
        } else if (name === "toggleRead") {
            store.setRead(m.url, !m.read)
        }
    }
    function actionsFor(m) {
        if (m.special !== "")
            return []
        const del = { name: "delete", text: "Delete", color: KitTheme.red }
        if (kind === "reading")
            return [del, { name: "toggleRead", text: m.read ? "Unread" : "Read", color: KitTheme.blue }]
        return [del]
    }
    function activate(m) {
        if (m.special === "downloads") {
            showDownloads()
            return
        }
        if (kind === "downloads") {
            if (AppImageApps.isAppImage(m.path))
                installRequested(m.title, m.path)
            else
                info("Saved in Downloads")
            return
        }
        if (kind === "reading")
            store.setRead(m.url, true)
        openUrl(m.url, false)
    }
    function menuFor(m) {
        if (kind === "downloads")
            return [{ text: "Remove from List", icon: "trash", destructive: true }]
        return [{ text: "Open in New Tab", icon: "plus" },
                { text: "Open in Private Tab", icon: "lock" },
                { text: "Copy Link", icon: "copy" },
                { text: "Delete", icon: "trash", destructive: true }]
    }
    function plateColor(url) {
        const host = UrlUtil.displayHost(url)
        return host !== "" ? _palette[Mock.hash(host) % _palette.length] : KitTheme.gray
    }

    GroupedListView {
        id: list
        objectName: "libraryList_" + page.kind
        anchors.fill: parent
        anchors.bottomMargin: page.hasBottomBar ? page.bottomBarHeight + KitTheme.safeBottom : 0
        bottomPadding: page.hasBottomBar ? KitTheme.spacing.l : KitTheme.safeBottom + KitTheme.spacing.l
        model: rows
        sectionProperty: page.kind === "history" || page.kind === "reading" ? "section" : ""

        header: Item {
            width: list.width
            height: 52
            SearchField {
                objectName: "librarySearch"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                placeholder: "Search " + page.title
                text: page.query
                onTextEdited: (t) => page.query = t
            }
        }

        rowDelegate: Component {
            LibrarySwipe {
                id: swipe
                required property var model
                required property int index
                objectName: model.special !== "" ? "librarySpecial_" + model.special : "libraryRow" + index
                actions: page.actionsFor(model)
                onTriggered: (name) => page.act(name, model)

                ListRow {
                    id: row
                    title: swipe.model.title
                    subtitle: swipe.model.subtitle
                    value: page.kind === "history" ? swipe.model.timeText : ""
                    chevron: swipe.model.special !== ""
                    iconName: swipe.model.special === "downloads" ? "arrow-down"
                            : page.kind === "bookmarks" ? "star" : page.kind === "reading" ? "list" : page.kind === "history" ? "globe" : "arrow-down"
                    iconColor: swipe.model.special === "downloads" ? KitTheme.green
                             : page.kind === "bookmarks" ? KitTheme.orange : page.kind === "reading" ? KitTheme.blue
                             : page.kind === "history" ? page.plateColor(swipe.model.url) : KitTheme.green
                    onClicked: page.activate(swipe.model)
                    onLongPressed: (x, y) => {
                        if (swipe.model.special !== "")
                            return
                        page._menuRow = { url: swipe.model.url, title: swipe.model.title, path: swipe.model.path,
                                          read: swipe.model.read, time: swipe.model.time }
                        menu.popupFrom(row, x, y, page.menuFor(swipe.model))
                    }
                }
                // History: the site's initial on its colour, over the row's icon tile.
                Rectangle {
                    objectName: "historyPlate"
                    visible: page.kind === "history"
                    x: KitTheme.margin
                    anchors.verticalCenter: row.verticalCenter
                    width: KitTheme.iconTile
                    height: KitTheme.iconTile
                    radius: 7
                    color: page.plateColor(swipe.model.url)
                    KitText {
                        anchors.centerIn: parent
                        text: UrlUtil.displayHost(swipe.model.url).charAt(0).toUpperCase()
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        color: "white"
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------------- bottom bar
    Item {
        objectName: "libraryBottomBar"
        visible: page.hasBottomBar
        anchors.bottom: parent.bottom
        width: parent.width
        height: page.bottomBarHeight + KitTheme.safeBottom
        Rectangle {
            anchors.fill: parent
            color: KitTheme.chromeFill
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
        }
        NavButton {
            objectName: "libraryClear"
            x: KitTheme.spacing.s
            enabled: page.count > 0
            text: "Clear"
            onClicked: clearSheet.present()
        }
    }

    property var _menuRow: null
    ContextMenu {
        id: menu
        anchors.fill: parent
        onTriggered: (i) => {
            const m = page._menuRow
            if (!m)
                return
            if (page.kind === "downloads") {
                page.act("delete", m)
            } else if (i === 0) {
                page.openUrl(m.url, true)
            } else if (i === 1) {
                page.openPrivate(m.url)
            } else if (i === 2) {
                BrowserEnv.copyText(m.url)
                page.info("Link copied")
            } else {
                page.act("delete", m)
            }
        }
    }

    // History: clear a time range (spec 5.8). Downloads: forget the list.
    readonly property var clearRanges: ["hour", "today", "yesterday", "all"]
    ActionSheet {
        id: clearSheet
        objectName: "clearSheet"
        anchors.fill: parent
        title: page.kind === "history" ? "Clear History" : "Clear the downloads list?"
        message: page.kind === "history" ? "Clearing all history also empties the website cache."
                                         : "Downloaded files stay in your Downloads folder."
        actions: page.kind === "history"
            ? [{ text: "Last Hour" }, { text: "Today" }, { text: "Today and Yesterday" }, { text: "All History", destructive: true }]
            : [{ text: "Clear List", destructive: true }]
        onTriggered: (i) => {
            if (page.kind === "history") {
                page.store.clearRecentHistory(page.clearRanges[i])
                if (page.clearRanges[i] === "all")
                    page.clearWebsiteData()
                page.info("History cleared")
            } else {
                page.store.clearDownloads()
            }
            KitHaptics.notification(KitHaptics.Success)
        }
    }

    EmptyState {
        objectName: "libraryEmpty"
        anchors.fill: parent
        anchors.topMargin: 52 + 40 + (page.kind === "bookmarks" && page.query === "" ? 60 : 0)
        visible: page.count === 0
        iconName: page.kind === "bookmarks" ? "star" : page.kind === "reading" ? "list" : page.kind === "history" ? "clock" : "arrow-down"
        title: page.query !== "" ? "No results" : page.kind === "bookmarks" ? "No bookmarks" : page.kind === "reading" ? "Nothing to read later" : page.kind === "history" ? "No history" : "No downloads"
        message: page.query !== "" ? "Nothing matches “" + page.query + "”."
                 : page.kind === "bookmarks" ? "Add a page from the share menu and it shows up here."
                 : page.kind === "reading" ? "Save an article from the share menu to read it later."
                 : page.kind === "history" ? "Pages you visit appear here. Private tabs leave no trace."
                 : "Files you download are saved in your Downloads folder."
    }
}
