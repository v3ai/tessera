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
