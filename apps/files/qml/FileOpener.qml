import QtQuick

// Opens a path the way the app does everywhere: folders push a folder page, images, text and
// (when QtPdf is built in) PDFs push the preview, everything else goes to xdg-open.
QtObject {
    id: opener

    property var stack: null
    signal externalOpened(string path)

    function open(path) {
        if (!stack || path === "")
            return
        const kind = FilesBackend.kindOf(path)
        if (kind === "folder") {
            stack.push(Qt.resolvedUrl("FolderPage.qml"), { "path": path })
            return
        }
        FilesBackend.addRecent(path)
        if (kind === "image" || kind === "text" || (kind === "pdf" && FilesBackend.pdfSupported)) {
            stack.push(Qt.resolvedUrl("PreviewPage.qml"), { "path": path, "kind": kind })
        } else {
            FilesBackend.openExternally(path)
            externalOpened(path)
        }
    }

    function showInFolder(path) {
        if (stack)
            stack.push(Qt.resolvedUrl("FolderPage.qml"), { "path": FilesBackend.parentOf(path) })
    }
}
