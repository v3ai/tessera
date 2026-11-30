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

    function _handle(download, isPrivate) {
        const name = BrowserEnv.uniqueName(BrowserEnv.downloadsDir, download.suggestedFileName)
        download.downloadDirectory = BrowserEnv.downloadsDir
        download.downloadFileName = name
        download.stateChanged.connect(function () {
            if (download.state === WebEngineDownloadRequest.DownloadCompleted)
                root.downloadFinished(name, BrowserEnv.downloadsDir + "/" + name, download.totalBytes, isPrivate)
            else if (download.state === WebEngineDownloadRequest.DownloadInterrupted)
                root.downloadFailed(name, isPrivate)
        })
        download.accept()
        root.downloadStarted(name, isPrivate)
    }

    readonly property WebEngineProfile normal: WebEngineProfile {
        storageName: "tessera-browser"
        offTheRecord: false
        onDownloadRequested: (download) => root._handle(download, false)
    }

    readonly property WebEngineProfile incognito: WebEngineProfile {
        offTheRecord: true
        onDownloadRequested: (download) => root._handle(download, true)
    }
}
