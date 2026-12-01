// LibraryList - one page of the library sheet: bookmarks, reading list, history or downloads.
// Large title, search, inset grouped rows, swipe actions and a context menu on long press.
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Page {
    id: page

    property string kind: "bookmarks"        // bookmarks | reading | history | downloads
    property var store: null
    property string query: ""
    readonly property int count: rows.count
    signal openUrl(string url, bool inNewTab)
    signal info(string text)
    signal dismissRequested()

    title: kind === "bookmarks" ? "Bookmarks" : kind === "reading" ? "Reading List" : kind === "history" ? "History" : "Downloads"

    leading: NavButton {
        objectName: "libraryClear"
        visible: (page.kind === "history" || page.kind === "downloads") && rows.count > 0
        text: "Clear"
        destructive: true
        onClicked: clearSheet.present()
    }
    trailing: NavButton {
        objectName: "libraryDone"
        text: "Done"
        bold: true
        onClicked: page.dismissRequested()
    }

    ListModel { id: rows }

    function refill() {
        rows.clear()
        if (!store)
            return
        const q = query.trim().toLowerCase()
        const match = (e) => q === "" || (e.title || "").toLowerCase().indexOf(q) >= 0 || (e.url || "").toLowerCase().indexOf(q) >= 0
        const add = (title, subtitle, url, section, read, path, size) =>
            rows.append({ title: title, subtitle: subtitle, url: url, section: section, read: read, path: path, size: size })
        if (kind === "bookmarks") {
            for (const e of store.bookmarks)
                if (match(e))
                    add(e.title, UrlUtil.shortUrl(e.url), e.url, "", false, "", 0)
        } else if (kind === "reading") {
            const items = store.readingList.filter(match)
            for (const e of items.filter(x => !x.read))
                add(e.title, UrlUtil.shortUrl(e.url), e.url, "Unread", false, "", 0)
            for (const e of items.filter(x => x.read))
                add(e.title, UrlUtil.shortUrl(e.url), e.url, "Read", true, "", 0)
        } else if (kind === "history") {
            for (const e of store.historyEntries(query))
                add(e.title, e.subtitle, e.url, e.section, false, "", 0)
        } else {
            for (const e of store.downloads)
                if (q === "" || e.name.toLowerCase().indexOf(q) >= 0)
                    add(e.name, BrowserEnv.humanSize(e.size), "", "", false, e.path, e.size)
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
            else if (kind === "history") store.removeHistory(m.url)
            else store.removeDownload(m.path)
        } else if (name === "toggleRead") {
            store.setRead(m.url, !m.read)
        }
    }
    function actionsFor(m) {
        const del = { name: "delete", text: "Delete", color: KitTheme.red }
        if (kind === "reading")
            return [del, { name: "toggleRead", text: m.read ? "Unread" : "Read", color: KitTheme.blue }]
        return [del]
    }
    function activate(m) {
        if (kind === "downloads") {
            info("Saved in Downloads")
            return
        }
        if (kind === "reading")
            store.setRead(m.url, true)
        openUrl(m.url, false)
    }

    GroupedListView {
        id: list
        objectName: "libraryList_" + page.kind
        anchors.fill: parent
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
                objectName: "libraryRow" + index
                actions: page.actionsFor(model)
                onTriggered: (name) => page.act(name, model)

                ListRow {
                    id: row
                    title: swipe.model.title
                    subtitle: swipe.model.subtitle
                    iconName: page.kind === "bookmarks" ? "star" : page.kind === "reading" ? "list" : page.kind === "history" ? "clock" : "arrow-down"
                    iconColor: page.kind === "bookmarks" ? KitTheme.orange : page.kind === "reading" ? KitTheme.blue : page.kind === "history" ? KitTheme.gray : KitTheme.green
                    onClicked: page.activate(swipe.model)
                    onLongPressed: (x, y) => {
                        page._menuRow = { url: swipe.model.url, title: swipe.model.title, path: swipe.model.path, read: swipe.model.read }
                        menu.popupFrom(row, x, y, page.kind === "downloads"
                            ? [{ text: "Remove from List", icon: "trash", destructive: true }]
                            : [{ text: "Open in New Tab", icon: "plus" }, { text: "Copy Link", icon: "copy" }, { text: "Delete", icon: "trash", destructive: true }])
                    }
                }
            }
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
                BrowserEnv.copyText(m.url)
                page.info("Link copied")
            } else {
                page.act("delete", m)
            }
        }
    }

    ActionSheet {
        id: clearSheet
        objectName: "clearSheet"
        anchors.fill: parent
        title: page.kind === "history" ? "Clear browsing history?" : "Clear the downloads list?"
        message: page.kind === "history" ? "This removes every page from History." : "Downloaded files stay in your Downloads folder."
        actions: [{ text: page.kind === "history" ? "Clear History" : "Clear List", destructive: true }]
        onTriggered: (i) => {
            if (page.kind === "history") page.store.clearHistory()
            else page.store.clearDownloads()
        }
    }

    EmptyState {
        objectName: "libraryEmpty"
        anchors.fill: parent
        anchors.topMargin: page.headerHeight + 40
        visible: rows.count === 0
        iconName: page.kind === "bookmarks" ? "star" : page.kind === "reading" ? "list" : page.kind === "history" ? "clock" : "arrow-down"
        title: page.query !== "" ? "No results" : page.kind === "bookmarks" ? "No bookmarks" : page.kind === "reading" ? "Nothing to read later" : page.kind === "history" ? "No history" : "No downloads"
        message: page.query !== "" ? "Nothing matches “" + page.query + "”."
                 : page.kind === "bookmarks" ? "Add a page from the share menu and it shows up here."
                 : page.kind === "reading" ? "Save an article from the share menu to read it later."
                 : page.kind === "history" ? "Pages you visit appear here. Private tabs leave no trace."
                 : "Files you download are saved in your Downloads folder."
    }
}
