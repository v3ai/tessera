// Idle measurement scene (nothing moves behind the blur; frames/s must be ~0). Same as Blur.qml: a Backdrop over striped, text-heavy content with a KitMaterial
// panel on top (what a context menu / alert looks like). Loaded through TESSERA_APP_SHOT_QML
// (not part of the Kit module); see make-screens.sh.
import QtQuick
import Tessera.Kit

AppWindow {
    id: win
    title: "Kit blur idle"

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
