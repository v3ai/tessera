// BrowserTab - one tab: the web engine (WebPane on QtWebEngine, PageView in mock mode or without
// the engine) plus the start page shown until the first navigation. The root keeps one per tab and
// shows the current one; the others stay alive (and keep loading) behind it.
import QtQuick
import Tessera.Kit

Item {
    id: tab

    property bool isPrivate: false
    property string initialUrl: ""
    property var profiles: null
    property var store: null
    property real bottomInset: 0              // collapsed address bar + home indicator

    readonly property Item engine: loader.item
    readonly property bool started: _started
    readonly property string url: engine ? engine.url : ""
    readonly property bool showsStart: !_started && UrlUtil.isStart(url)
    readonly property string pageTitle: engine && engine.title !== "" ? engine.title : UrlUtil.displayHost(url)
    readonly property string displayTitle: showsStart ? (isPrivate ? "Private Browsing" : "Start Page") : (pageTitle !== "" ? pageTitle : url)
    readonly property string host: showsStart ? "" : UrlUtil.displayHost(url)
    readonly property bool loading: engine ? engine.loading : false
    readonly property real progress: engine ? engine.progress : 0
    readonly property bool canGoBack: engine ? engine.canGoBack : false
    readonly property bool canGoForward: engine ? engine.canGoForward : false
    readonly property real scrollY: showsStart ? startPage.scrollY : (engine ? engine.scrollY : 0)
    readonly property real contentHeight: showsStart ? startPage.contentHeight : (engine ? engine.contentHeight : 0)
    readonly property real viewportHeight: height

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

    Loader {
        id: loader
        anchors.fill: parent
        source: BrowserEnv.mock || !BrowserEnv.engineAvailable ? "PageView.qml" : "WebPane.qml"
        onLoaded: {
            item.isPrivate = tab.isPrivate
            item.profiles = tab.profiles
            if (tab.initialUrl !== "")
                tab.load(tab.initialUrl)
        }
    }
    Binding { target: loader.item; property: "bottomInset"; value: tab.bottomInset; when: loader.item !== null }
    Binding { target: loader.item; property: "profiles"; value: tab.profiles; when: loader.item !== null }
    Connections {
        target: loader.item
        ignoreUnknownSignals: true      // downloadFinished exists only on the mock PageView; the engine path reports through WebProfiles
        function onLoadFinished(url, title) { tab.loadFinished(url, title) }
        function onDownloadFinished(name, path, size) { tab.downloadFinished(name, path, size) }
        function onNewTabRequested(url) { tab.newTabRequested(url) }
        function onPermissionRequested(request) { tab.permissionRequested(request) }
        function onExternalUrlRequested(url) { tab.externalUrlRequested(url) }
        function onCertificateError(error) { certWarning.error = error }
    }

    StartPage {
        id: startPage
        objectName: "startPage"
        anchors.fill: parent
        visible: tab.showsStart
        store: tab.store
        isPrivate: tab.isPrivate
        bottomInset: tab.bottomInset
        onOpenUrl: (u) => tab.load(u)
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
