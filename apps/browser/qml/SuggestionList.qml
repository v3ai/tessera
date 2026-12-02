// SuggestionList - what appears above the address bar while typing: the typed text as "go to" or
// "search", then matching bookmarks and history. With nothing typed it offers favorites and recent pages.
// Rows grow upward from the field (best match nearest the thumb); `rows` is in that order: index 0
// sits at the bottom, and each section's header comes after its rows so it is drawn above them.
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Item {
    id: root

    property var store: null
    property string query: ""
    property bool isPrivate: false
    property bool fromTop: false      // top layout: rows hang below the field in reading order
    readonly property var rows: _rows()
    signal chosen(string url)          // a URL to open
    signal searched(string text)       // free text: resolve to a search or an address

    function _rows() {
        const out = []
        const q = query.trim()
        void (store ? store.historyCount : 0)      // re-evaluate when the history changes
        if (q !== "") {
            const go = UrlUtil.looksLikeUrl(q)
            out.push({ kind: go ? "go" : "search", title: go ? q : q, subtitle: go ? "Open this address" : "Search the web", url: q })
            if (store && !isPrivate) {      // private tabs never read history or bookmarks
                const s = store.suggest(q, 6)
                if (s.length > 0)
                    out.push({ kind: "header", title: "Bookmarks and History", subtitle: "", url: "" })
                for (const e of s)
                    out.push({ kind: e.kind, title: e.title, subtitle: e.subtitle, url: e.url })
            }
        } else if (store && !isPrivate) {
            const fav = store.bookmarks.slice(0, 4)
            if (fav.length > 0)
                out.push({ kind: "header", title: "Favorites", subtitle: "", url: "" })
            for (const e of fav)
                out.push({ kind: "bookmark", title: e.title, subtitle: UrlUtil.shortUrl(e.url), url: e.url })
            {
                const seen = {}
                const rec = store.historyEntries().filter((e) => {      // one row per page
                    if (seen[e.url])
                        return false
                    seen[e.url] = true
                    return true
                }).slice(0, 4)
                if (rec.length > 0)
                    out.push({ kind: "header", title: "Recently Visited", subtitle: "", url: "" })
                for (const e of rec)
                    out.push({ kind: "history", title: e.title, subtitle: e.subtitle, url: e.url })
            }
        }
        return fromTop ? out : _nearestFirst(out)
    }
    // [header A, a1, a2, header B, b1] -> [a1, a2, header A, b1, header B] (rows before their header).
    function _nearestFirst(list) {
        const out = []
        let header = null
        for (const r of list) {
            if (r.kind === "header") {
                if (header)
                    out.push(header)
                header = r
            } else {
                out.push(r)
            }
        }
        if (header)
            out.push(header)
        return out
    }

    Rectangle {
        anchors.fill: parent
        color: root.isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.groupedBackground
    }
    readonly property color ink: isPrivate ? "#FFFFFF" : KitTheme.label
    readonly property color inkSecondary: isPrivate ? Qt.rgba(1, 1, 1, 0.7) : KitTheme.secondaryLabel

    ListView {
        id: list
        objectName: "suggestionList"
        anchors.fill: parent
        model: root.rows
        verticalLayoutDirection: root.fromTop ? ListView.TopToBottom : ListView.BottomToTop
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        keyNavigationEnabled: false
        topMargin: KitTheme.spacing.s
        bottomMargin: KitTheme.spacing.s
        onContentYChanged: if (dragging) Qt.inputMethod.hide()

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            objectName: "suggestion" + index
            width: list.width
            height: modelData.kind === "header" ? 34 : 56

            KitText {
                visible: row.modelData.kind === "header"
                x: KitTheme.margin
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6
                text: row.modelData.title.toUpperCase()
                font: KitTheme.footnote
                color: root.inkSecondary
            }

            Item {
                visible: row.modelData.kind !== "header"
                anchors.fill: parent
                Rectangle {
                    anchors.fill: parent
                    color: KitTheme.pressedFill
                    visible: area.pressed
                }
                Rectangle {
                    width: 32
                    height: 32
                    radius: 16
                    x: KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.isPrivate ? Qt.rgba(1, 1, 1, 0.14) : KitTheme.tertiaryFill
                    KitIcon {
                        anchors.centerIn: parent
                        size: 16
                        strokeWidth: 2.2
                        color: row.modelData.kind === "bookmark" ? KitTheme.orange : root.inkSecondary
                        name: row.modelData.kind === "bookmark" ? "star"
                              : row.modelData.kind === "history" ? "clock"
                              : row.modelData.kind === "go" ? "globe" : "search"
                    }
                }
                Column {
                    x: KitTheme.margin + 32 + KitTheme.spacing.m
                    width: parent.width - x - KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    KitText {
                        width: parent.width
                        text: row.modelData.kind === "search" ? "“" + row.modelData.title + "”" : row.modelData.title
                        font: KitTheme.body
                        color: root.ink
                    }
                    KitText {
                        width: parent.width
                        text: row.modelData.subtitle
                        font: KitTheme.footnote
                        color: root.inkSecondary
                    }
                }
                Rectangle {
                    x: KitTheme.margin + 32 + KitTheme.spacing.m
                    anchors.bottom: parent.bottom
                    width: parent.width - x
                    height: KitTheme.hairline
                    color: KitTheme.separator
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    onClicked: {
                        if (row.modelData.kind === "go" || row.modelData.kind === "search")
                            root.searched(row.modelData.url)
                        else
                            root.chosen(row.modelData.url)
                    }
                }
            }
        }
    }
}
