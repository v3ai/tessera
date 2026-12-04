// Screenshot / measurement scene: a Backdrop over striped, text-heavy content with a KitMaterial
// panel on top (what a context menu / alert looks like). Loaded through TESSERA_APP_SHOT_QML
// (not part of the Kit module); see make-screens.sh.
import QtQuick
import Tessera.Kit

AppWindow {
    id: win
    title: "Kit blur"

    Item {
        id: content
        anchors.fill: parent
        Repeater {
            model: 24
            Rectangle {
                y: index * 34; width: parent.width; height: 34
                color: index % 3 === 0 ? "#ff9f0a" : index % 3 === 1 ? "#0a84ff" : "#30d158"
                KitText { anchors.centerIn: parent; text: "Stripe " + index + " lorem ipsum dolor"; color: "white" }
            }
        }
    }
    // something animating behind the blur (a progress bar sweeping): the live capture re-renders every frame
    Rectangle {
        id: sweep
        parent: content
        y: 60; width: 60; height: 12; radius: 6; color: "white"
        NumberAnimation on x { from: 0; to: 330; duration: 2000; loops: Animation.Infinite }
    }
    Backdrop {
        objectName: "backdrop"
        anchors.fill: parent
        source: content
    }
    KitMaterial {
        objectName: "panel"
        x: 30; y: 300; width: 333; height: 200
        radius: KitTheme.panelRadius
        source: content
    }
}
