// BrowserTab - one tab: the web engine (WebPane on QtWebEngine, PageView in mock mode or without
// the engine) plus the start page shown until the first navigation. The root keeps one per tab and
// shows the current one; the others stay alive (and keep loading) behind it.
import QtQuick
import Tessera.Kit

Item {
    id: tab

    property bool isPrivate: false
    property string initialUrl: ""
    // Restored tabs (spec 5.5) show their saved URL and title but load only when first selected.
    property bool deferred: false
    property string restoredTitle: ""
    property bool current: false
    property bool _pending: false
    function activate() {
        if (!_pending)
            return
        _pending = false
        load(initialUrl)
    }
    onCurrentChanged: if (current) activate()
    // The window went away but the process stays: `keep` freezes the page as it is (no timers,
    // no sound, back at once when shown), otherwise it is dropped and loads again when shown.
    function rest(keep) {
        if (!engine || !engine.rest || !_started)
            return
        engine.rest(keep)
        // A dropped page loads again when it is shown: until then, its picture (if it is the
        // page the picture was taken of).
        if (!keep && !isPrivate && BrowserEnv.snapshotSource !== "" && url === BrowserEnv.snapshotUrl) {
            _pictureUrl = url
            _picture = true
        }
    }
    property string _pictureUrl: initialUrl

    // The picture of this page from the last run, over the engine until the page is there again
    // (cold start only: BrowserEnv.snapshotUrl is the page that was on screen at the last close).
    property bool _picture: deferred && !isPrivate && initialUrl !== "" && BrowserEnv.snapshotSource !== ""
                            && initialUrl === BrowserEnv.snapshotUrl
    readonly property bool pictureShown: _picture
    Timer {
        // A page that never finishes (no network) must not hide behind its picture for ever.
        interval: 8000
        running: tab._picture && tab._started && tab.visible
        onTriggered: tab._picture = false
    }
    function _activateIfCurrent() { if (current) activate() }
    property var profiles: null
    property var store: null
    property real topInset: 0                 // status bar height: pages start below it
    property real bottomInset: 0             // collapsed address bar + home indicator
    property real zoomFactor: 1               // per-host text size (1 = 100 %)
    property bool desktopMode: false          // per-host desktop user agent

    readonly property Item engine: loader.item
    readonly property bool started: _started
    readonly property string url: _pending ? initialUrl : (engine ? engine.url : "")
    readonly property bool showsStart: !_started && UrlUtil.isStart(url)
    readonly property string pageTitle: _pending ? (restoredTitle !== "" ? restoredTitle : UrlUtil.displayHost(url))
                                      : (engine && engine.title !== "" ? engine.title : UrlUtil.displayHost(url))
    readonly property string displayTitle: showsStart ? (isPrivate ? "Private Browsing" : "Start Page") : (pageTitle !== "" ? pageTitle : url)
    readonly property string host: showsStart ? "" : UrlUtil.displayHost(url)
    readonly property bool loading: engine ? engine.loading : false
    readonly property real progress: engine ? engine.progress : 0
    readonly property bool canGoBack: engine ? engine.canGoBack : false
    readonly property bool canGoForward: engine ? engine.canGoForward : false
    readonly property real scrollY: showsStart ? startPage.scrollY : (readerShown ? reader.scrollY : (engine ? engine.scrollY : 0))
    readonly property real contentHeight: showsStart ? startPage.contentHeight : (readerShown ? reader.contentHeight : (engine ? engine.contentHeight : 0))
    readonly property real viewportHeight: height
    // A finger is on the content (drives the bar's settle on release).
    readonly property bool dragging: showsStart ? startPage.dragging : (readerShown ? reader.flickable.dragging : (engine ? !!engine.dragging : false))

    // ---- reader (spec 5.7)
    readonly property var article: !showsStart && engine && engine.article && engine.article.readable ? engine.article : null
    readonly property bool readerAvailable: article !== null
    property bool readerActive: false
    readonly property bool readerShown: readerActive && readerAvailable
    readonly property alias readerView: reader
    property string readerTheme: "light"
    property bool readerSerif: false
    property int readerSize: 4
    function setReader(on) {
        readerActive = !!on && readerAvailable
    }

    signal loadFinished(string url, string title)
    signal downloadFinished(string name, string path, real size)
    signal newTabRequested(string url)
    // {host, kind, grant(), deny()} - BrowserRoot asks (or answers from the per-host memory).
    signal permissionRequested(var request)
    signal externalUrlRequested(string url)
    readonly property bool certificateBlocked: certWarning.shown

    property bool _started: false

    function load(u) {
        if (!u)
            return
        if (BrowserEnv.isExternalScheme(u)) {
            externalUrlRequested(u)
            return
        }
        _started = true
        if (u !== _pictureUrl)
            _picture = false
        readerActive = false
        certWarning.error = null
        if (engine)
            engine.load(u)
    }
    function reload() { if (engine) engine.reload() }
    function stop() { if (engine) engine.stop() }
    function goBack() {
        if (engine && engine.canGoBack)
            engine.goBack()
    }
    function goForward() {
        if (engine && engine.canGoForward)
            engine.goForward()
    }
    function goBackOrForward(offset) { if (engine) engine.goBackOrForward(offset) }
    readonly property var backList: engine && engine.backList ? engine.backList : []
    readonly property var forwardList: engine && engine.forwardList ? engine.forwardList : []
    function findText(text, backward) { if (engine && !showsStart) engine.findText(text, backward) }
    function stopFind() { if (engine) engine.stopFind() }

    signal readerDetected()                    // a load finished on a readable page
    onReaderAvailableChanged: {
        if (readerAvailable)
            readerDetected()
        else
            readerActive = false
    }
    // 0 = page, 1 = reader. The page sinks 20 pt and fades while the reader rises 20 pt into place
    // (cross-fade only with Reduce Motion).
    KitSpring {
        id: readerMix
        preset: KitMotion.smooth
        value: 0
    }
    onReaderShownChanged: readerMix.animateTo(readerShown ? 1 : 0)
    readonly property real readerShift: KitMotion.reduced ? 0 : 20

    Loader {
        id: loader
        width: parent.width
        height: parent.height
        y: tab.readerShift * readerMix.value
        opacity: 1 - readerMix.value
        visible: opacity > 0.01
        source: BrowserEnv.mock || !BrowserEnv.engineAvailable ? "PageView.qml" : "WebPane.qml"
        onLoaded: {
            item.isPrivate = tab.isPrivate
            item.profiles = tab.profiles
            if (tab.initialUrl === "")
                return
            if (tab.deferred) {
                tab._pending = true
                Qt.callLater(tab._activateIfCurrent)        // the root sets the current index after us
            } else {
                tab.load(tab.initialUrl)
            }
        }
    }
    Binding { target: loader.item; property: "bottomInset"; value: tab.bottomInset; when: loader.item !== null }
    Binding { target: loader.item; property: "topInset"; value: tab.topInset; when: loader.item !== null }
    Binding { target: loader.item; property: "profiles"; value: tab.profiles; when: loader.item !== null }
    Binding { target: loader.item; property: "zoomFactor"; value: tab.zoomFactor; when: loader.item !== null }
    Binding { target: loader.item; property: "desktopMode"; value: tab.desktopMode; when: loader.item !== null }
    Connections {
        target: loader.item
        ignoreUnknownSignals: true      // downloadFinished exists only on the mock PageView; the engine path reports through WebProfiles
        function onLoadFinished(url, title) {
            tab._picture = false
            tab.loadFinished(url, title)
        }
        function onDownloadFinished(name, path, size) { tab.downloadFinished(name, path, size) }
        function onNewTabRequested(url) { tab.newTabRequested(url) }
        function onPermissionRequested(request) { tab.permissionRequested(request) }
        function onExternalUrlRequested(url) { tab.externalUrlRequested(url) }
        function onCertificateError(error) { certWarning.error = error }
    }

    Image {
        objectName: "lastPagePicture"
        anchors.fill: parent
        visible: tab._picture
        source: tab._picture ? BrowserEnv.snapshotSource : ""
        cache: false
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: Image.AlignTop
    }

    StartPage {
        id: startPage
        objectName: "startPage"
        anchors.fill: parent
        visible: tab.showsStart
        store: tab.store
        isPrivate: tab.isPrivate
        bottomInset: tab.bottomInset
        topInset: tab.topInset
        onOpenUrl: (u) => tab.load(u)
    }

    ReaderView {
        id: reader
        objectName: "readerView"
        width: parent.width
        height: parent.height
        y: tab.readerShift * (1 - readerMix.value)
        opacity: readerMix.value
        visible: opacity > 0.01
        enabled: tab.readerShown
        article: tab.article
        theme: tab.readerTheme
        serif: tab.readerSerif
        sizeIndex: tab.readerSize
        bottomInset: tab.bottomInset
        onLinkActivated: (u) => tab.load(u)
    }

    CertificateWarning {
        id: certWarning
        objectName: "certificateWarning"
        anchors.fill: parent
        bottomInset: tab.bottomInset
        onGoBackRequested: {
            if (tab.engine && tab.engine.canGoBack)
                tab.engine.goBack()
            else if (tab.engine) {
                tab._started = false            // nothing to go back to: the start page
                tab.engine.load("tessera://start")
            }
        }
    }
}
