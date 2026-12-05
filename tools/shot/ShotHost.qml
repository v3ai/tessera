// Host window for tessera-shot. Not part of any module.
import QtQuick
import QtQuick.Window
import Tessera.Core

Window {
    id: win
    visible: true
    color: "black"
    title: "tessera-shot"
    flags: Qt.FramelessWindowHint

    // "wallpaper" | "none" | a colour; "shell" when rendering the whole shell
    property string backdropMode: "wallpaper"
    readonly property Item backdropArea: backdropArea
    readonly property Item contentArea: contentArea

    Rectangle {
        anchors.fill: parent
        color: win.backdropMode === "wallpaper" || win.backdropMode === "none" || win.backdropMode === "shell"
               ? "black" : win.backdropMode
    }
    Item {
        id: backdropArea
        objectName: "backdropArea"
        anchors.fill: parent
    }
    Item {
        id: contentArea
        objectName: "contentArea"
        anchors.fill: parent
    }
    TouchVisualizer {
        anchors.fill: parent
        z: 1000
        visible: Session.showTouches && win.backdropMode !== "shell"
    }

    // Draw the profile's camera cutout (Session.device.cutout) in black over everything, so
    // status-bar collisions with a notch, waterdrop or punch-hole show up in screenshots.
    property bool showCutout: false
    Item {
        id: cutoutOverlay
        objectName: "cutoutOverlay"
        z: 2000
        visible: win.showCutout && width > 0 && height > 0
        readonly property var c: Session.device.cutout || ({})
        readonly property bool hole: c.shape === "punchhole"
        x: c.x || 0
        y: c.y || 0
        width: c.width || 0
        height: c.height || 0
        clip: !hole
        // Notch and waterdrop hang from the top edge: only their lower corners are round.
        Rectangle {
            readonly property real r: cutoutOverlay.hole ? Math.min(cutoutOverlay.width, cutoutOverlay.height) / 2
                                                          : Math.min(cutoutOverlay.width / 2, cutoutOverlay.height, 16)
            y: cutoutOverlay.hole ? 0 : -r
            width: cutoutOverlay.width
            height: cutoutOverlay.height + (cutoutOverlay.hole ? 0 : r)
            radius: r
            color: "black"
        }
    }

    function place(item, parentItem, fill) {
        item.parent = parentItem
        if (fill)
            item.anchors.fill = parentItem
        else
            item.anchors.centerIn = parentItem
    }

    Component.onCompleted: {
        if (backdropMode !== "shell") {
            Backdrops.underlay = backdropArea
            Backdrops.wallpaper = backdropArea
        }
    }
}
