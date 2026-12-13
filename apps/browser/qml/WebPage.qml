// WebPage - the engine view of one WebPane, which handles its signals (only built when Qt6
// WebEngineQuick is found).
//
// Declared in WebProfiles, not in the pane: its QML context must outlive the tab's. A closed tab
// loses its context at once and is deleted a moment later, and QtWebEngine (6.10, and still its
// development branch) hands a runJavaScript() result to qmlEngine(view) without checking it: a
// result that arrives in between took the browser down when a tab was closed right after its page
// had loaded.
import QtQuick
import QtWebEngine

WebEngineView {
    required property Item pane              // the WebPane this page is in

    objectName: "webEngineView"
    z: -1                                    // under the pull-to-refresh indicator
    anchors.fill: parent
    anchors.topMargin: pane.topInset
    anchors.bottomMargin: pane.bottomInset
    zoomFactor: pane.zoomFactor

    onNewWindowRequested: (request) => pane.newTabRequested(request.requestedUrl.toString())
    onFullScreenRequested: (request) => request.reject()
}
