// WebProfiles - the two QtWebEngine profiles shared by every tab (only built with QtWebEngine):
// "normal" keeps cookies and cache on disk, "incognito" is off the record. Downloads of both go to
// ~/Downloads (BrowserEnv.downloadsDir) under a name that never overwrites an existing file.
import QtQuick
import QtWebEngine

QtObject {
    id: root

    signal downloadStarted(string name, bool isPrivate)
    signal downloadFinished(string name, string path, real size, bool isPrivate)
    signal downloadFailed(string name, bool isPrivate)

    // Names chosen for in-flight downloads (the file only appears once writing starts).
    property var _reserved: ({})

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
        normal.clearHttpCache()
    }

    // User agents for "Request Desktop Website" (spec 5.10): the engine default and the phone one.
    property string desktopAgent: ""
    property string mobileAgent: ""

    readonly property WebEngineProfile normal: WebEngineProfile {
        storageName: "tessera-browser"
        offTheRecord: false
        // Phone layouts: the engine's desktop agent with a mobile platform token (spec 5.10).
        Component.onCompleted: {
            root.desktopAgent = httpUserAgent
            root.mobileAgent = BrowserEnv.mobileUserAgent(httpUserAgent)
            httpUserAgent = root.mobileAgent
        }
        onDownloadRequested: (download) => root._handle(download, false)
    }

    readonly property WebEngineProfile incognito: WebEngineProfile {
        offTheRecord: true
        Component.onCompleted: httpUserAgent = BrowserEnv.mobileUserAgent(httpUserAgent)
        onDownloadRequested: (download) => root._handle(download, true)
    }
}
