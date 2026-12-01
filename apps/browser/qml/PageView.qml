// PageView - the web engine used when QtWebEngine is not in play: mock mode (deterministic local
// "web", no network, see MockSite.js) and builds without QtWebEngine (a clear placeholder).
// It implements the same contract as WebPane.qml, so BrowserTab does not care which one it hosts:
//
//   in : isPrivate, bottomInset, profiles
//   out: url, title, dragging, loading, progress, canGoBack, canGoForward, scrollY, contentHeight, viewportHeight,
//        article (ReaderExtractor result of the loaded page, or null before a load finished)
//   fn : load(url), reload(), stop(), goBack(), goForward()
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
    property var profiles: null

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
    function reload() { if (_url !== "") _start(_url) }
    function stop() {
        ticker.stop()
        _loading = false
        _progress = 0
    }
    function goBack() { if (canGoBack) { _idx--; _start(_stack[_idx]) } }
    function goForward() { if (canGoForward) { _idx++; _start(_stack[_idx]) } }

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
        anchors.fill: parent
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
                    objectName: "mockHeading"
                    width: parent.width
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    maximumLineCount: 4
                    text: pageColumn.p ? pageColumn.p.heading : ""
                    font: KitTheme.title1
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
                    model: pageColumn.p ? pageColumn.p.paras : []
                    delegate: KitText {
                        required property string modelData
                        width: parent.width
                        wrapMode: Text.Wrap
                        elide: Text.ElideNone
                        maximumLineCount: 20
                        lineHeight: 1.3
                        text: modelData
                        font: KitTheme.body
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
