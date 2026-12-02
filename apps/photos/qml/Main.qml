import QtQuick
import Tessera.Kit
import TesseraApp.Photos

// Root of the app: see PhotosContent.qml.
AppWindow {
    id: win
    title: "Photos"
    // Over the black viewer (chrome hidden) and the editor the status bar content turns light.
    statusBarStyle: UiHost.viewer && UiHost.viewer.isOpen && (!UiHost.viewer.chrome || UiHost.viewer.editing)
                    ? "light" : "auto"
    PhotosContent {
        anchors.fill: parent
    }
}
