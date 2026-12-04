import QtQuick
import Tessera.Kit

// Opens a path the way the app does everywhere: folders push a folder page, images, text, PDFs and
// AppImages push the preview, everything else goes to xdg-open.
QtObject {
    id: opener

    property var stack: null
    property real bottomInset: 0            // handed to pushed folders (room for the tab bar)
    signal externalOpened(string path)

    // fromItem (optional): the thumbnail the preview zooms out of.
    function open(path, fromItem) {
        if (!stack || path === "")
            return
        const kind = FilesBackend.kindOf(path)
        if (kind === "folder") {
            stack.push(Qt.resolvedUrl("FolderPage.qml"), { "path": path, "bottomInset": bottomInset })
            return
        }
        FilesBackend.addRecent(path)
        // PDFs always preview: rendered pages when a renderer exists, else a card with "Open With…".
        // AppImages get the card too: "Install App" lives there.
        if (kind === "image" || kind === "text" || kind === "pdf" || AppImageApps.isAppImage(path)) {
            const props = { "path": path, "kind": kind }
            if (fromItem && kind === "image") {
                const r = fromItem.mapToItem(stack, 0, 0, fromItem.width, fromItem.height)
                props.originRect = Qt.rect(r.x, r.y, r.width, r.height)
            }
            stack.push(Qt.resolvedUrl("PreviewPage.qml"), props)
        } else {
            FilesBackend.openExternally(path)
            externalOpened(path)
        }
    }

    function showInFolder(path) {
        if (stack)
            stack.push(Qt.resolvedUrl("FolderPage.qml"), { "path": FilesBackend.parentOf(path), "bottomInset": bottomInset })
    }
}
