// WebPane - one tab's web content on QtWebEngine (only built when Qt6 WebEngineQuick is found).
// Same contract as PageView.qml; see there.
//
// The page is not resized while the address bar collapses: its bottom edge is `bottomInset`
// above the window edge (the collapsed bar), so scrolling never triggers a relayout.
import QtQuick
import QtWebEngine
import Tessera.Kit

Item {
    id: root

    property bool isPrivate: false
    property real bottomInset: 0
    property var profiles: null              // WebProfiles.qml instance

    readonly property string url: view.url.toString()
    readonly property string title: view.title
    readonly property bool loading: view.loading
    readonly property real progress: view.loadProgress / 100
    readonly property bool canGoBack: view.canGoBack
    readonly property bool canGoForward: view.canGoForward
    readonly property real scrollY: view.scrollPosition.y
    readonly property real contentHeight: view.contentsSize.height
    readonly property real viewportHeight: view.height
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
    readonly property bool _newPermissionApi: typeof view.permissionRequested === "function"

    function load(u) { view.url = u }
    function reload() { view.reload() }
    function stop() { view.stop() }
    function goBack() { view.goBack() }
    function goForward() { view.goForward() }

    WebEngineView {
        id: view
        anchors.fill: parent
        anchors.bottomMargin: root.bottomInset
        profile: root.profiles ? (root.isPrivate ? root.profiles.incognito : root.profiles.normal) : null

        settings.javascriptCanOpenWindows: false
        settings.fullScreenSupportEnabled: false
        settings.pluginsEnabled: false

        onLoadingChanged: (info) => {
            if (info.status === WebEngineView.LoadStartedStatus) {
                root.article = null
            } else if (info.status === WebEngineView.LoadSucceededStatus) {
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
        target: view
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
            const kind = root._kindOfFeature(feature)
            if (kind === "") {
                view.grantFeaturePermission(origin, feature, false)
                return
            }
            root.permissionRequested({
                host: UrlUtil.displayHost(origin.toString()) || origin.toString(), kind: kind,
                grant: function () { view.grantFeaturePermission(origin, feature, true) },
                deny: function () { view.grantFeaturePermission(origin, feature, false) }
            })
        }
    }

    // Pull to refresh. WebEngineView owns the touch input, so this handler only observes the drag
    // (it never takes the grab) and fires when the page is at its top and the finger travelled far enough.
    Item {
        id: pull
        property real distance: 0
        property bool armed: false
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.min(distance, 90) / 2 - 14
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
