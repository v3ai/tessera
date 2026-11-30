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

    signal loadFinished(string url, string title)
    signal downloadFinished(string name, string path, real size)
    signal newTabRequested(string url)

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
            if (info.status === WebEngineView.LoadSucceededStatus)
                root.loadFinished(view.url.toString(), view.title)
        }
        onNewWindowRequested: (request) => root.newTabRequested(request.requestedUrl.toString())
        onCertificateError: (error) => error.rejectCertificate()
        onFeaturePermissionRequested: (origin, feature) => view.grantFeaturePermission(origin, feature, false)
        onFullScreenRequested: (request) => request.reject()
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
