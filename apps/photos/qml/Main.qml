import QtQuick
import Tessera.Kit
import TesseraApp.Photos

// Root of the app: see PhotosContent.qml.
AppWindow {
    id: win
    title: "Photos"
    PhotosContent {
        anchors.fill: parent
    }
}
