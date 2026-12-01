// BackdropPatch (private) - a Material that takes its blur from a SharedBackdrop.
//
//   BackdropPatch { backdrop: sharedBackdrop; kind: "regular"; radius: Theme.radius.banner; anchors.fill: parent }
//
// Same look and the same properties as the core Material (kind, radius, continuous,
// tint, strength, darkStyle, vibrant, fillColor): the blurred backdrop behind the
// item with the kind's saturation, masked to the shape, the tint on top and the
// Increase Contrast hairline. Moving it costs no offscreen pass (the blur is shared).
// Without a ready backdrop (software renderer, Reduce Transparency, no backdrop) it
// is a plain core Material, so tests and fallbacks see exactly what they saw before.
// Kinds that blur by 1.0 or by the backdrop's thinBlur (ultraThin) share; others
// (thin) keep their own Material.
import QtQuick
import Tessera.Core

Item {
    id: root

    property Item backdrop: null
    property string kind: "regular"
    property real radius: 0
    property bool continuous: radius >= 12
    property var tint: undefined
    property real strength: 1.0

    readonly property var spec: Theme.materials[kind] !== undefined ? Theme.materials[kind] : Theme.materials.regular
    readonly property bool darkStyle: spec.darkStyle === true
    readonly property var vibrant: Theme.vibrantFor(darkStyle)
    readonly property bool _thin: backdrop !== null && spec.blur === backdrop.thinBlur
    readonly property bool shared: backdrop !== null && backdrop.ready && (spec.blur === 1 || _thin)
    readonly property bool effectsAvailable: shared || (fallback.item !== null && fallback.item.effectsAvailable)
    readonly property color tintColor: tint !== undefined ? tint : spec.tint
    readonly property color fillColor: fallback.item !== null ? fallback.item.fillColor : tintColor

    Loader {
        id: fallback
        anchors.fill: parent
        active: !root.shared
        sourceComponent: Material {
            kind: root.kind
            radius: root.radius
            continuous: root.continuous
            tint: root.tint
            strength: root.strength
        }
    }

    Loader {
        anchors.fill: parent
        active: root.shared
        sourceComponent: Item {
            id: patch
            opacity: root.strength

            // Where this item lies in the backdrop (0..1), refreshed every animation
            // frame while visible, like Material's capture rect.
            property rect area: Qt.rect(0, 0, 1, 1)
            function updateArea() {
                const b = root.backdrop
                if (!b || !b.source || b.width <= 0 || b.height <= 0)
                    return
                const p0 = patch.mapToItem(b.source, 0, 0)
                const p1 = patch.mapToItem(b.source, patch.width, patch.height)
                const r = Qt.rect(p0.x / b.width, p0.y / b.height, (p1.x - p0.x) / b.width, (p1.y - p0.y) / b.height)
                if (r.x !== area.x || r.y !== area.y || r.width !== area.width || r.height !== area.height)
                    area = r
            }
            Connections {
                target: patch.Window.window
                enabled: patch.visible
                function onAfterAnimating() { patch.updateArea() }
            }
            onWidthChanged: updateArea()
            onHeightChanged: updateArea()
            Component.onCompleted: updateArea()
            // Visible ultraThin patches keep the backdrop's second blur alive.
            readonly property bool usesThin: root._thin && visible
            property bool _counted: false
            function countThin(on) {
                if (on === _counted || !root.backdrop)
                    return
                _counted = on
                root.backdrop.thinUsers += on ? 1 : -1
            }
            onUsesThinChanged: countThin(usesThin)
            Component.onDestruction: countThin(false)

            // The shape mask, drawn once per size change (the items Material uses).
            Item {
                id: mask
                visible: false
                width: patch.width
                height: patch.height
                layer.enabled: true
                Rectangle {
                    visible: !root.continuous
                    anchors.fill: parent
                    radius: root.radius
                    color: "black"
                }
                ContinuousRect {
                    visible: root.continuous
                    anchors.fill: parent
                    radius: root.radius
                    color: "black"
                }
            }

            ShaderEffect {
                objectName: "backdropPatch"
                anchors.fill: parent
                property var source: root._thin ? (patch._counted ? root.backdrop.thinTexture : null) : root.backdrop.texture
                property var maskSource: mask
                property rect area: patch.area
                property real saturation: root.spec.saturation
                fragmentShader: Qt.resolvedUrl("shaders/backdroppatch.frag.qsb")
            }

            // Tint and Increase Contrast hairline, as in Material.
            Rectangle {
                objectName: !root.continuous ? "materialTint" : ""
                visible: !root.continuous
                anchors.fill: parent
                radius: root.radius
                color: root.tintColor
                border.width: Theme.increaseContrast ? Theme.hairline : 0
                border.color: Theme.materialBorder(root.darkStyle)
            }
            ContinuousRect {
                objectName: root.continuous ? "materialTint" : ""
                visible: root.continuous
                anchors.fill: parent
                radius: root.radius
                color: root.tintColor
                border.width: Theme.increaseContrast ? Theme.hairline : 0
                border.color: Theme.materialBorder(root.darkStyle)
            }
        }
    }
}
