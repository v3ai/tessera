// Backdrop - blurred copy of `source` with a tint on top (used behind menus and sheets).
// Software renderer: no blur, the fallback tint alone.
//   Backdrop { anchors.fill: parent; source: appContent }   // appContent is a SIBLING, never an ancestor
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property Item source: null
    property color tint: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.35 : 0.22)
    property color fallbackTint: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.55 : 0.40)
    property real blurAmount: 1.0
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software && source !== null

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
        anchors.fill: parent
        color: root.effects ? root.tint : root.fallbackTint
    }
}
