import QtQuick
import Tessera.Kit

// Music: the compositor sizes this window; everything else lives in MusicContent.
AppWindow {
    title: "Music"

    MusicContent {
        objectName: "content"
        anchors.fill: parent
    }
}
