// WebPane - one tab's web content on QtWebEngine (only built when Qt6 WebEngineQuick is found).
// Same contract as PageView.qml; see there.
//
// The page is not resized while the address bar collapses: its bottom edge is `bottomInset`
// above the window edge (the collapsed bar), so scrolling never triggers a relayout.
// Its top edge is `topInset` below the window edge: the status bar is the shell's (its touches
// pull down Notification / Control Center), so a page's own top bar (a site's search field)
// must not sit under it. The strip there has the app background, as the status bar style expects.
//
// The WebEngineView is created only once this tab's profile exists, with the profile passed as an
// initial property, and its profile never changes afterwards. A view declared statically with
// `profile: profiles ? ... : null` crashed QtWebEngine 6.14 in QQuickWebEngineView::setProfile:
// its `settings.*` group initialised the default profile, then the binding handed it null.
// A load() made before the view exists is kept and replayed.
import QtQuick
import QtWebEngine
import Tessera.Kit

Item {
    id: root

    property bool isPrivate: false
    property real bottomInset: 0
    property real topInset: 0
    property var profiles: null              // WebProfiles.qml instance
    property real zoomFactor: 1                 // per-host text size (spec 5.9 / 5.10)
    property bool desktopMode: false            // per-host "Request Desktop Website"

    // The profile this tab uses: null until WebProfiles has made it.
    readonly property var profile: profiles && profiles.ready ? (isPrivate ? profiles.incognito : profiles.normal) : null
    // The engine view; null until `profile` exists (see top).
    property Item view: null
    property string _pendingUrl: ""
    onProfileChanged: Qt.callLater(_ensureView)     // isPrivate and profiles arrive one after the other
    Component.onCompleted: Qt.callLater(_ensureView)
    function _ensureView() {
        if (view || !profile)
            return
        view = viewComponent.createObject(root, { profile: profile })
        BrowserEnv.trace("view-created")
        if (_pendingUrl !== "") {
            const u = _pendingUrl
            _pendingUrl = ""
            load(u)
        }
    }

    // The profile's user agent is shared by its tabs: switch it right before this view loads.
    function _applyAgent() {
        if (profiles && view && view.profile && profiles.mobileAgent !== undefined && profiles.mobileAgent !== "")
            view.profile.httpUserAgent = desktopMode ? profiles.desktopAgent : profiles.mobileAgent
    }
    onDesktopModeChanged: { _applyAgent(); if (view && view.url.toString() !== "") view.reload() }

    // ---- find on page
    property int findMatches: 0
    property int findCurrent: 0
    function findText(text, backward) {
        if (view)
            view.findText(text, backward ? WebEngineView.FindBackward : 0)
    }
    function stopFind() {
        if (view)
            view.findText("")
        findMatches = 0
        findCurrent = 0
    }
    // ---- back / forward lists ([{url, title, offset}], nearest first, at most 10)
    readonly property var backList: _history(-1)
    readonly property var forwardList: _history(1)
    function _history(dir) {
        const out = []
        if (!view)
            return out
        void view.url                            // re-read after every navigation
        const h = view.history
        const m = h ? (dir < 0 ? h.backItems : h.forwardItems) : null
        if (!m)
            return out
        const n = m.rowCount()
        for (let k = 0; k < n && out.length < 10; ++k) {
            const row = dir < 0 ? n - 1 - k : k
            const ix = m.index(row, 0)
            out.push({ url: String(m.data(ix, 257 /* UrlRole */)), title: String(m.data(ix, 258 /* TitleRole */)),
                       offset: dir * (k + 1) })
        }
        return out
    }
    function goBackOrForward(offset) { if (view) view.goBackOrForward(offset) }

    readonly property string url: view ? view.url.toString() : _pendingUrl
    readonly property string title: view ? view.title : ""
    readonly property bool loading: view ? view.loading : _pendingUrl !== ""
    readonly property real progress: view ? view.loadProgress / 100 : 0
    readonly property bool canGoBack: view ? view.canGoBack : false
    readonly property bool canGoForward: view ? view.canGoForward : false
    readonly property real scrollY: view ? view.scrollPosition.y : 0
    readonly property real contentHeight: view ? view.contentsSize.height : 0
    readonly property real viewportHeight: view ? view.height : height - bottomInset - topInset
    readonly property bool dragging: pullHandler.active
    property var article: null                 // ReaderExtractor result, after each finished load

    signal loadFinished(string url, string title)
    signal newTabRequested(string url)
    signal permissionRequested(var request)
    signal certificateError(var error)
    signal externalUrlRequested(string url)

    // Qt >= 6.8 reports permissions through permissionRequested(WebEnginePermission); older
    // versions through featurePermissionRequested(origin, feature). Both are connected below with
    // ignoreUnknownSignals; the old one is ignored when the new one exists.
    readonly property bool _newPermissionApi: view !== null && typeof view.permissionRequested === "function"

    function load(u) {
        if (!view) {
            _pendingUrl = u
            return
        }
        _applyAgent()
        view.url = u
    }
    function reload() {
        if (!view)
            return
        _applyAgent()
        view.reload()
    }
    function stop() {
        if (view)
            view.stop()
        else
            _pendingUrl = ""
    }
    function goBack() { if (view) view.goBack() }
    // The window is gone but the process stays (BrowserRoot.enterBackground): freeze this page
    // (`keep`) or drop its renderer. Either way the view comes back by itself when it is shown.
    function rest(keep) {
        if (!view)
            return
        if (view.lifecycleState === undefined)
            return
        const want = keep ? WebEngineView.LifecycleState.Frozen : WebEngineView.LifecycleState.Discarded
        if (view.lifecycleState !== want && view.lifecycleState !== WebEngineView.LifecycleState.Discarded)
            view.lifecycleState = want
    }
    Timer {
        id: dumpTimer
        interval: 2500                           // chrome:// pages fill themselves in after the load
        onTriggered: if (root.view) root.view.runJavaScript(
            "(function(){var t='';var w=function(n){if(n.shadowRoot)w(n.shadowRoot);for(var c=n.firstChild;c;c=c.nextSibling)"
            + "{if(c.nodeType===3)t+=c.nodeValue;else if(c.nodeType===1&&c.tagName!=='STYLE'&&c.tagName!=='SCRIPT'){w(c);"
            + "if(/^(DIV|LI|TR|H[1-6]|P|BR)$/.test(c.tagName))t+='\\n'}}};w(document.body);"
            + "return t.replace(/[ \\t]+/g,' ').replace(/\\n\\s*/g,'\\n').slice(0,6000)})()",
            WebEngineScript.ApplicationWorld, function (text) { BrowserEnv.trace("text\n" + text) })
    }
    // Trace mode: the page's own paint times (first paint, first contentful paint), on our clock.
    function _tracePaint(v) {
        v.runJavaScript("(function(){var p=performance.getEntriesByType('paint'),o={origin:performance.timeOrigin};"
                        + "for(var i=0;i<p.length;i++)o[p[i].name]=p[i].startTime;return JSON.stringify(o)})()",
                        WebEngineScript.ApplicationWorld, function (json) {
            const o = JSON.parse(json || "{}")
            if (o["first-contentful-paint"] === undefined) {
                Qt.callLater(root._tracePaint, v)
                return
            }
            BrowserEnv.traceAt("first-paint", o.origin + o["first-paint"])
            BrowserEnv.traceAt("first-contentful-paint", o.origin + o["first-contentful-paint"])
            BrowserEnv.traceScenario(v)
        })
    }
    function goForward() { if (view) view.goForward() }

    Component {
        id: viewComponent
        // `profile` arrives as an initial property (createObject), before the view completes.
        WebEngineView {
            id: view
            objectName: "webEngineView"
            z: -1                                // under the pull-to-refresh indicator
            anchors.fill: parent
            anchors.topMargin: root.topInset
            anchors.bottomMargin: root.bottomInset
            zoomFactor: root.zoomFactor

            // Not as `settings.x: ...` group properties: those are applied while the view is built
            // and initialise the default profile before ours is in place.
            Component.onCompleted: {
                settings.javascriptCanOpenWindows = false
                settings.fullScreenSupportEnabled = false
                settings.pluginsEnabled = false
            }

            onFindTextFinished: (result) => {
                root.findMatches = result.numberOfMatches
                root.findCurrent = result.activeMatch
            }
            onLoadingChanged: (info) => {
                if (info.status === WebEngineView.LoadStartedStatus) {
                    root.article = null
                    BrowserEnv.trace("load-started")
                } else if (info.status === WebEngineView.LoadSucceededStatus) {
                    if (BrowserEnv.tracing) {
                        BrowserEnv.trace("load-finished")
                        root._tracePaint(view)
                        // TESSERA_BROWSER_TRACE=2: also the page's text, e.g. of chrome://gpu, to
                        // read the engine's own GPU report on a phone without a keyboard.
                        if (BrowserEnv.traceLevel >= 2)
                            dumpTimer.restart()
                    }
                    root.loadFinished(view.url.toString(), view.title)
                    // Reader detection: read the markup in an isolated world (page scripts cannot see
                    // or change this call) and extract natively.
                    const u = view.url.toString()
                    view.runJavaScript("document.documentElement.outerHTML", WebEngineScript.ApplicationWorld, function (html) {
                        if (view.url.toString() === u && typeof html === "string")
                            root.article = ReaderExtractor.extract(html, u)
                    })
                }
            }
            onNewWindowRequested: (request) => root.newTabRequested(request.requestedUrl.toString())
            onCertificateError: (error) => {
                // Keep the request open while the interstitial asks (defer), then accept or reject it.
                error.defer()
                root.certificateError({
                    host: UrlUtil.displayHost(error.url.toString()) || error.url.toString(),
                    url: error.url.toString(),
                    description: error.description,
                    overridable: error.overridable,
                    accept: function () { error.acceptCertificate() },
                    reject: function () { error.rejectCertificate() }
                })
            }
            onNavigationRequested: (request) => {
                const u = request.url.toString()
                if (!BrowserEnv.isExternalScheme(u))
                    return
                if (typeof request.reject === "function")
                    request.reject()
                else
                    request.action = WebEngineNavigationRequest.IgnoreRequest
                root.externalUrlRequested(u)
            }
            onFullScreenRequested: (request) => request.reject()
        }
    }

    function _kindOfFeature(feature) {
        switch (feature) {
        case WebEngineView.Geolocation: return "location"
        case WebEngineView.MediaAudioCapture: return "microphone"
        case WebEngineView.MediaVideoCapture: return "camera"
        case WebEngineView.MediaAudioVideoCapture: return "camera-microphone"
        case WebEngineView.Notifications: return "notifications"
        }
        return ""
    }
    function _kindOfPermission(p) {
        // WebEnginePermission.PermissionType (Qt 6.8); compared by name so this file still loads
        // on older versions, where the enum does not exist.
        const t = p.permissionType
        const P = typeof WebEnginePermission !== "undefined" ? WebEnginePermission : null
        if (!P)
            return ""
        if (t === P.Geolocation) return "location"
        if (t === P.MediaAudioCapture) return "microphone"
        if (t === P.MediaVideoCapture) return "camera"
        if (t === P.MediaAudioVideoCapture) return "camera-microphone"
        if (t === P.Notifications) return "notifications"
        return ""
    }
    Connections {
        target: root.view
        ignoreUnknownSignals: true
        function onPermissionRequested(permission) {
            const kind = root._kindOfPermission(permission)
            if (kind === "") {
                permission.deny()
                return
            }
            root.permissionRequested({
                host: UrlUtil.displayHost(permission.origin.toString()) || permission.origin.toString(), kind: kind,
                grant: function () { permission.grant() },
                deny: function () { permission.deny() }
            })
        }
        function onFeaturePermissionRequested(origin, feature) {
            if (root._newPermissionApi)
                return
            const v = root.view
            const kind = root._kindOfFeature(feature)
            if (kind === "") {
                v.grantFeaturePermission(origin, feature, false)
                return
            }
            root.permissionRequested({
                host: UrlUtil.displayHost(origin.toString()) || origin.toString(), kind: kind,
                grant: function () { v.grantFeaturePermission(origin, feature, true) },
                deny: function () { v.grantFeaturePermission(origin, feature, false) }
            })
        }
    }

    // Behind the status bar: the page starts below it (see top).
    Rectangle {
        objectName: "statusBarStrip"
        width: parent.width
        height: root.topInset
        color: KitTheme.background
        visible: height > 0
    }

    // Pull to refresh. WebEngineView owns the touch input, so this handler only observes the drag
    // (it never takes the grab) and fires when the page is at its top and the finger travelled far enough.
    Item {
        id: pull
        property real distance: 0
        property bool armed: false
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.topInset + Math.min(distance, 90) / 2 - 14
        width: 28
        height: 28
        opacity: distance > 8 ? Math.min(1, distance / 90) : 0
        Spinner { anchors.centerIn: parent; size: 22; running: pull.opacity > 0 }
    }
    DragHandler {
        id: pullHandler
        target: null
        xAxis.enabled: false
        grabPermissions: PointerHandler.ApprovesTakeOverByAnything
        onActiveChanged: {
            if (active) {
                pull.armed = root.scrollY <= 0
                return
            }
            if (pull.armed && pull.distance >= 90) {
                KitHaptics.impact(KitHaptics.Light)
                root.reload()
            }
            pull.armed = false
            pull.distance = 0
        }
        onTranslationChanged: if (active && pull.armed) pull.distance = Math.max(0, translation.y)
    }
}
