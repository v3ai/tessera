import QtQuick
import Tessera.Kit

// Root of the app: the camera is full screen, black chrome in light and dark alike.
AppWindow {
    title: "Camera"
    color: "black"
    // Light status bar content over the black chrome, in both appearances.
    statusBarStyle: "light"

    CameraScreen {
        anchors.fill: parent
    }
}
