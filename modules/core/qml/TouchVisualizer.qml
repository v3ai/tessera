// TouchVisualizer — draws the active touch/mouse point: Settings > Developer > Show Touches
// (developer.showTouches), TESSERA_SHOW_TOUCHES=1 or tessera-shot --show-touches. Passive: never
// steals input.
import QtQuick

Item {
    id: root
    visible: Session.showTouches || LiveSettings.showTouches

    PointHandler {
        id: point
        enabled: root.visible
        acceptedDevices: PointerDevice.AllDevices
    }

    Rectangle {
        visible: point.active
        x: point.point.position.x - width / 2
        y: point.point.position.y - height / 2
        width: 44
        height: 44
        radius: 22
        color: Qt.rgba(1, 1, 1, 0.35)
        border.color: Qt.rgba(0, 0, 0, 0.35)
        border.width: 2
    }
}
