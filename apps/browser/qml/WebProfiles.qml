// WebProfiles - the two QtWebEngine profiles shared by every tab (only built with QtWebEngine):
// "normal" keeps cookies and cache on disk, "incognito" is off the record. Downloads of both go to
// ~/Downloads (BrowserEnv.downloadsDir) under a name that never overwrites an existing file.
//
// Each profile is created exactly once, fully configured, before any tab sees it:
//  * QtWebEngine >= 6.9: through WebEngineProfilePrototype, which builds the profile with its
//    storage name already in place (a declared WebEngineProfile starts off the record and is
//    switched to disk afterwards, which 6.9+ warns about and which crashed tabs on the phone).
//  * older versions: a WebEngineProfile with storageName set before offTheRecord.
// Both are made at run time (Qt.createQmlObject) so this file loads on every QtWebEngine version.
// `normal` / `incognito` stay null until then; WebPane waits for them (`ready`).
import QtQuick
import QtWebEngine

QtObject {
    id: root

    signal downloadStarted(string name, bool isPrivate)
    signal downloadFinished(string name, string path, real size, bool isPrivate)
    signal downloadFailed(string name, bool isPrivate)

    property WebEngineProfile normal: null
    property WebEngineProfile incognito: null
    readonly property bool ready: normal !== null && incognito !== null
    // "prototype" (6.9+) or "legacy": how the profiles were made (for logs and tests).
    property string method: ""

    // User agents for "Request Desktop Website" (spec 5.10): the engine default and the phone one.
    property string desktopAgent: ""
    property string mobileAgent: ""

    // The engine view of a tab. Made here so that it lives in this context (see WebPage.qml); `pane`
    // owns it. `profile` is an initial property: it is there before the view completes.
    readonly property Component _page: Component { WebPage {} }
    function createPage(pane, profile) {
        return _page.createObject(pane, { pane: pane, profile: profile })
    }

    // Names chosen for in-flight downloads (the file only appears once writing starts).
    property var _reserved: ({})
    // Strong references: the prototypes own their profiles, and a profile returned to JavaScript
    // must stay referenced so the collector never takes it while views use it.
    property var _keep: []

    function _pickName(wanted) {
        let name = BrowserEnv.uniqueName(BrowserEnv.downloadsDir, wanted)
        const dot = name.lastIndexOf(".")
        const base = dot > 0 ? name.slice(0, dot) : name
        const ext = dot > 0 ? name.slice(dot) : ""
        for (let i = 1; root._reserved[name]; ++i)
            name = base + " (r" + i + ")" + ext
        root._reserved[name] = true
        return name
    }

    function _handle(download, isPrivate) {
        const name = root._pickName(download.suggestedFileName)
        download.downloadDirectory = BrowserEnv.downloadsDir
        download.downloadFileName = name
        download.stateChanged.connect(function () {
            if (download.state === WebEngineDownloadRequest.DownloadCompleted) {
                delete root._reserved[name]
                root.downloadFinished(name, BrowserEnv.downloadsDir + "/" + name, download.totalBytes, isPrivate)
            } else if (download.state === WebEngineDownloadRequest.DownloadInterrupted) {
                delete root._reserved[name]
                root.downloadFailed(name, isPrivate)
            }
        })
        download.accept()
        root.downloadStarted(name, isPrivate)
    }

    // "Clear History > All History" (spec 5.8): the HTTP cache of the normal profile. Cookies are
    // not reachable from QML (QWebEngineCookieStore); see docs/core-requests/kit-browser.md.
    function clearWebsiteData() {
        if (normal)
            normal.clearHttpCache()
    }

    // One profile; `storage` empty = off the record.
    function _make(storage) {
        const name = storage ? JSON.stringify(storage) : ""
        let proto = null
        try {
            proto = Qt.createQmlObject("import QtWebEngine\nWebEngineProfilePrototype { "
                                       + (name ? "storageName: " + name : "") + " }",
                                       root, "WebProfilesPrototype")
        } catch (e) {
            proto = null                       // QtWebEngine < 6.9: no prototype type
        }
        if (proto) {
            const p = proto.instance()
            if (p) {
                root._keep.push(proto, p)
                root.method = "prototype"
                return p
            }
            proto.destroy()
        }
        const p2 = Qt.createQmlObject("import QtWebEngine\nWebEngineProfile { "
                                      + (name ? "storageName: " + name + "; offTheRecord: false"
                                              : "offTheRecord: true") + " }",
                                      root, "WebProfilesLegacy")
        root._keep.push(p2)
        root.method = "legacy"
        return p2
    }

    Component.onCompleted: {
        const n = _make("tessera-browser")
        const i = _make("")
        // Phone layouts: the engine's desktop agent with a mobile platform token (spec 5.10).
        root.desktopAgent = n.httpUserAgent
        root.mobileAgent = BrowserEnv.mobileUserAgent(n.httpUserAgent)
        n.httpUserAgent = root.mobileAgent
        i.httpUserAgent = BrowserEnv.mobileUserAgent(i.httpUserAgent)
        n.downloadRequested.connect(function (download) { root._handle(download, false) })
        i.downloadRequested.connect(function (download) { root._handle(download, true) })
        // Publish last: a WebPane only builds its view once both are complete.
        root.incognito = i
        root.normal = n
    }
}
