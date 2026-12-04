// PageView - the web engine used when QtWebEngine is not in play: mock mode (deterministic local
// "web", no network, see MockSite.js) and builds without QtWebEngine (a clear placeholder).
// It implements the same contract as WebPane.qml, so BrowserTab does not care which one it hosts:
//
//   in : isPrivate, topInset (status bar: the page starts below it), bottomInset, profiles, zoomFactor (text size, 1 = 100 %), desktopMode
//   out: url, title, dragging, loading, progress, canGoBack, canGoForward, scrollY, contentHeight, viewportHeight,
//        article (ReaderExtractor result of the loaded page, or null before a load finished),
//        findMatches, findCurrent (1-based, 0 = none), backList / forwardList ([{url, title}], nearest first)
//   fn : load(url), reload(), stop(), goBack(), goForward(), goBackOrForward(offset),
//        findText(text, backward), stopFind()
//   sig: loadFinished(url, title), downloadFinished(name, path, size), newTabRequested(url),
//        permissionRequested({host, kind, grant(), deny()}),
//        certificateError({host, url, description, overridable, accept(), reject()})
//
// Mock hosts starting with "untrusted." fail their certificate; paths containing "near-me" ask
// for the location once loaded.
import QtQuick
import Tessera.Kit
import "MockSite.js" as Mock

Item {
    id: root

    property bool isPrivate: false
    property real bottomInset: 0
    property real topInset: 0
    property var profiles: null
    property real zoomFactor: 1
    property bool desktopMode: false
    onDesktopModeChanged: if (_url !== "") reload()        // a new user agent needs a new load

    readonly property bool placeholder: !BrowserEnv.mock && !BrowserEnv.engineAvailable
    readonly property string url: _url
    readonly property string title: _title
    readonly property bool loading: _loading
    readonly property real progress: _progress
    readonly property bool canGoBack: _idx > 0
    readonly property bool canGoForward: _idx >= 0 && _idx < _stack.length - 1
    readonly property real scrollY: flick.contentY
    readonly property real contentHeight: flick.contentHeight
    readonly property real viewportHeight: flick.height
    readonly property alias flickable: flick
    readonly property bool dragging: flick.dragging

    signal loadFinished(string url, string title)
    signal downloadFinished(string name, string path, real size)
    signal newTabRequested(string url)
    signal permissionRequested(var request)
    signal certificateError(var error)
    // Mock location prompt result: "" (not asked), "allow", "deny".
    readonly property string locationState: _location
    readonly property var article: _article
    property var _article: null

    property string _url: ""
    property string _title: ""
    property bool _loading: false
    property real _progress: 0
    property var _stack: []
    property int _idx: -1
    property string _pending: ""
    property var _page: null
    property bool _pulled: false
    property string _location: ""
    property var _trusted: ({})

    function load(u) { _go(u, true) }
    // The browser lives on without a window (see WebPane.rest): the mock only remembers how it
    // was put to rest, until it is shown again.
    property string rested: ""
    function rest(keep) { rested = keep ? "frozen" : "discarded" }
    onVisibleChanged: {
        if (!visible)
            return
        const dropped = rested === "discarded"
        rested = ""
        if (dropped)
            reload()                          // as the engine does for a discarded page
    }
    function reload() { if (_url !== "") _start(_url) }
    function stop() {
        ticker.stop()
        _loading = false
        _progress = 0
    }
    function goBack() { if (canGoBack) { _idx--; _start(_stack[_idx]) } }
    function goForward() { if (canGoForward) { _idx++; _start(_stack[_idx]) } }
    function goBackOrForward(offset) {
        const i = _idx + offset
        if (offset === 0 || i < 0 || i >= _stack.length)
            return
        _idx = i
        _start(_stack[i])
    }
    // History lists for the long-press menus: nearest entry first, at most 10.
    readonly property var backList: _list(-1)
    readonly property var forwardList: _list(1)
    property var _titles: ({})
    function _list(dir) {
        const out = []
        void _titles
        for (let i = _idx + dir; i >= 0 && i < _stack.length && out.length < 10; i += dir)
            out.push({ url: _stack[i], title: _titles[_stack[i]] || Mock.hostOf(_stack[i]), offset: i - _idx })
        return out
    }

    // ---- find on page: matches in the heading and paragraphs, case-insensitive.
    readonly property int findMatches: _find.length
    readonly property int findCurrent: _findIndex + 1
    property string _findText: ""
    property var _find: []
    property int _findIndex: -1
    function findText(text, backward) {
        const q = (text || "").toLowerCase()
        if (q !== _findText) {
            _findText = q
            const hits = []
            if (q !== "" && _page) {
                const blocks = [_page.heading].concat(_page.paras)
                for (let b = 0; b < blocks.length; ++b) {
                    const s = blocks[b].toLowerCase()
                    for (let at = s.indexOf(q); at >= 0; at = s.indexOf(q, at + q.length))
                        hits.push({ block: b, at: at })
                }
            }
            _find = hits
            _findIndex = hits.length > 0 ? 0 : -1
        } else if (_find.length > 0) {
            _findIndex = (_findIndex + (backward ? _find.length - 1 : 1)) % _find.length
        }
        _revealMatch()
    }
    function stopFind() {
        _findText = ""
        _find = []
        _findIndex = -1
    }
    function _revealMatch() {
        if (_findIndex < 0)
            return
        const block = _find[_findIndex].block
        const item = block === 0 ? headingText : paraRepeater.itemAt(block - 1)
        if (!item)
            return
        const y = item.mapToItem(flick.contentItem, 0, 0).y
        if (y < flick.contentY + 40 || y > flick.contentY + flick.height * 0.6)
            flick.contentY = Math.max(0, Math.min(y - flick.height * 0.3, flick.contentHeight - flick.height))
    }
    // Text of block b with the matches marked (StyledText): every match bold in the accent, the
    // current one on orange.
    function _marked(raw, b) {
        if (_find.length === 0)
            return Mock.escapeHtml(raw)
        const n = _findText.length
        let out = ""
        let last = 0
        for (let k = 0; k < _find.length; ++k) {
            const h = _find[k]
            if (h.block !== b)
                continue
            out += Mock.escapeHtml(raw.substring(last, h.at))
            const word = Mock.escapeHtml(raw.substring(h.at, h.at + n))
            out += k === _findIndex ? "<b><font color=\"" + KitTheme.orange + "\">" + word + "</font></b>"
                                     : "<b><font color=\"" + KitTheme.accent + "\">" + word + "</font></b>"
            last = h.at + n
        }
        return out + Mock.escapeHtml(raw.substring(last))
    }

    function _go(u, push) {
        if (push) {
            const s = _stack.slice(0, _idx + 1)
            s.push(u)
            _stack = s
            _idx = s.length - 1
        }
        _start(u)
    }
    function _start(u) {
        const host = Mock.hostOf(u)
        if (host.indexOf("untrusted.") === 0 && !_trusted[host]) {
            ticker.stop()
            _url = u
            _loading = false
            _progress = 0
            root.certificateError({
                host: host, url: u, overridable: true,
                description: host + " presented a certificate that was issued for a different website.",
                accept: function () { root._trusted[host] = true; root._start(u) },
                reject: function () {}
            })
            return
        }
        _location = ""
        _article = null
        stopFind()
        _pending = u
        _url = u
        _committed = false
        _progress = 0.05
        _loading = true
        ticker.restart()
    }
    function _commit() {
        _page = Mock.build(_pending)
        _title = _page.title
        const t = _titles
        t[_pending] = _page.title
        _titles = t
        _titlesChanged()
        flick.contentY = 0
    }

    function _askLocation(u) {
        root.permissionRequested({
            host: Mock.hostOf(u), kind: "location",
            grant: function () { if (root._url === u) root._location = "allow" },
            deny: function () { if (root._url === u) root._location = "deny" }
        })
    }

    // Simulated network: a deterministic ramp, page committed at 60 %, done after ~450 ms.
    property bool _committed: false
    Timer {
        id: ticker
        interval: 30
        repeat: true
        onTriggered: {
            root._progress = Math.min(1, root._progress + 0.07)
            if (!root._committed && root._progress >= 0.6) {
                root._committed = true
                root._commit()
            }
            if (root._progress >= 1) {
                ticker.stop()
                root._loading = false
                root._pulled = false
                // Reader detection reads the HTML this page "was served as" (spec 5.7, mock engine).
                root._article = root._page ? ReaderExtractor.extract(Mock.toHtml(root._page), root._url) : null
                root.loadFinished(root._url, root._title)
                if (Mock.pathOf(root._url).indexOf("near-me") >= 0)
                    root._askLocation(root._url)
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: KitTheme.background
    }

    Flickable {
        id: flick
        objectName: "pageFlick"
        anchors.fill: parent
        anchors.topMargin: root.topInset
        visible: !root.placeholder && root._page !== null
        contentWidth: width
        contentHeight: pageColumn.height + root.bottomInset
        boundsBehavior: Flickable.DragAndOvershootBounds
        clip: true

        Column {
            id: pageColumn
            width: flick.width
            property var p: root._page
            property color accent: p ? [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.pink, KitTheme.teal, KitTheme.indigo][p.accent] : KitTheme.blue

            // Site banner
            Rectangle {
                width: parent.width
                height: 132
                color: Qt.tint(KitTheme.background, Qt.rgba(pageColumn.accent.r, pageColumn.accent.g, pageColumn.accent.b, KitTheme.dark ? 0.35 : 0.18))
                Column {
                    x: KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 2 * KitTheme.margin
                    spacing: 4
                    KitText {
                        objectName: "mockSite"
                        text: pageColumn.p ? pageColumn.p.site : ""
                        font: KitTheme.title2
                        color: pageColumn.accent
                    }
                    KitText {
                        text: pageColumn.p ? pageColumn.p.tagline : ""
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                    }
                }
            }

            Column {
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                spacing: KitTheme.spacing.m
                topPadding: KitTheme.spacing.xl
                bottomPadding: KitTheme.spacing.xxl

                KitText {
                    id: headingText
                    objectName: "mockHeading"
                    width: parent.width
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    maximumLineCount: 4
                    textFormat: root._find.length > 0 ? Text.StyledText : Text.PlainText
                    text: pageColumn.p ? (root._find.length > 0 ? root._marked(pageColumn.p.heading, 0) : pageColumn.p.heading) : ""
                    font.family: KitTheme.title1.family
                    font.weight: KitTheme.title1.weight
                    font.pixelSize: KitTheme.title1.pixelSize * root.zoomFactor
                }
                KitText {
                    objectName: "mockDesktop"
                    visible: root.desktopMode
                    width: parent.width
                    text: "Desktop layout"
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                }
                KitText {
                    objectName: "mockLocation"
                    visible: root._location !== ""
                    width: parent.width
                    text: root._location === "allow" ? "Showing places near you" : "Location not shared: showing the whole map"
                    font: KitTheme.subheadline
                    color: KitTheme.secondaryLabel
                }
                KitText {
                    visible: text !== ""
                    width: parent.width
                    text: pageColumn.p ? pageColumn.p.byline : ""
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                }

                // Search results
                Repeater {
                    model: pageColumn.p ? pageColumn.p.results : []
                    delegate: Item {
                        required property var modelData
                        required property int index
                        objectName: "mockResult" + index
                        width: parent.width
                        height: resCol.height + KitTheme.spacing.l
                        Column {
                            id: resCol
                            width: parent.width
                            spacing: 2
                            KitText { text: Mock.hostOf(modelData.url); font: KitTheme.caption1; color: KitTheme.secondaryLabel }
                            KitText { text: modelData.title; font: KitTheme.headline; color: KitTheme.blue; width: parent.width }
                            KitText {
                                text: modelData.snippet
                                font: KitTheme.subheadline
                                color: KitTheme.secondaryLabel
                                width: parent.width
                                wrapMode: Text.Wrap
                                elide: Text.ElideNone
                                maximumLineCount: 3
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.load(modelData.url)
                            onPressAndHold: root.newTabRequested(modelData.url)
                        }
                    }
                }

                // Article body
                Repeater {
                    id: paraRepeater
                    model: pageColumn.p ? pageColumn.p.paras : []
                    delegate: KitText {
                        required property string modelData
                        required property int index
                        objectName: "mockPara" + index
                        width: parent.width
                        wrapMode: Text.Wrap
                        elide: Text.ElideNone
                        maximumLineCount: 20
                        lineHeight: 1.3
                        textFormat: root._find.length > 0 ? Text.StyledText : Text.PlainText
                        text: root._find.length > 0 ? root._marked(modelData, index + 1) : modelData
                        font.family: KitTheme.body.family
                        font.pixelSize: KitTheme.body.pixelSize * root.zoomFactor
                    }
                }

                KitButton {
                    objectName: "mockDownload"
                    visible: pageColumn.p && pageColumn.p.kind === "article"
                    text: "Download this article (txt)"
                    iconName: "arrow-down"
                    style: "tinted"
                    onClicked: {
                        const name = (pageColumn.p.title.toLowerCase().replace(/[^a-z0-9]+/g, "-") || "page") + ".txt"
                        const path = BrowserEnv.writeMockDownload(name)
                        if (path !== "")
                            root.downloadFinished(name, path, 58)
                    }
                }

                KitText {
                    visible: pageColumn.p && pageColumn.p.links.length > 0
                    text: "KEEP READING"
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                    topPadding: KitTheme.spacing.m
                }
                Repeater {
                    model: pageColumn.p ? pageColumn.p.links : []
                    delegate: Item {
                        required property var modelData
                        required property int index
                        objectName: "mockLink" + index
                        width: parent.width
                        height: 44
                        KitText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.text
                            color: KitTheme.blue
                            font: KitTheme.body
                            width: parent.width
                        }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.load(modelData.url)
                            onPressAndHold: root.newTabRequested(modelData.url)
                        }
                    }
                }
            }
        }
    }

    PullToRefresh {
        flickable: flick
        refreshing: root._pulled && root.loading
        onRefresh: { root._pulled = true; root.reload() }
    }

    // Build without QtWebEngine, outside mock mode: say so plainly.
    EmptyState {
        objectName: "engineMissing"
        anchors.fill: parent
        anchors.bottomMargin: root.bottomInset
        visible: root.placeholder
        iconName: "globe"
        title: "Web engine unavailable"
        message: "This build of Browser was made without QtWebEngine, so web pages cannot be shown. Install the Qt WebEngine package and rebuild."
    }
}
