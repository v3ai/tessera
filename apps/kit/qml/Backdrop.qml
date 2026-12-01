// Backdrop - blurred copy of `source` with a tint on top (used behind menus and sheets).
// Software renderer: no blur, the fallback tint alone. Reduce Transparency: an opaque elevated
// background, no blur (foundations spec 5.2, 9).
//   Backdrop { anchors.fill: parent; source: appContent }   // appContent is a SIBLING, never an ancestor
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property Item source: null
    property color tint: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.35 : 0.22)
    property color fallbackTint: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.55 : 0.40)
    property real blurAmount: 1.0
    // Opaque replacement used with Reduce Transparency.
    property color solid: KitTheme.bg("secondary", true)
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software && source !== null && !KitTheme.reduceTransparency

    Loader {
        anchors.fill: parent
        active: root.effects && root.visible
        sourceComponent: Item {
            ShaderEffectSource {
                id: capture
                anchors.fill: parent
                sourceItem: root.source
                live: true
                visible: false          // only feeds the effect below
            }
            MultiEffect {
                anchors.fill: parent
                source: capture
                blurEnabled: true
                blurMax: 48
                blur: root.blurAmount
                saturation: 0.2
            }
        }
    }
    Rectangle {
        objectName: "backdropTint"
        anchors.fill: parent
        color: KitTheme.reduceTransparency ? root.solid : root.effects ? root.tint : root.fallbackTint
    }
}
