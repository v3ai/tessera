import QtQuick
import Tessera.Kit

// Root of the app: the camera is full screen, black chrome in light and dark alike.
AppWindow {
    title: "Camera"
    color: "black"

    CameraScreen {
        anchors.fill: parent
    }
}
