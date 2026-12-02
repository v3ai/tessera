// BackdropPatch (private) - a Material that takes its blur from a SharedBackdrop.
// Same file as Tessera.Notifications' and Tessera.AppLibrary's BackdropPatch (proposed for core, see
// docs/core-requests/core.md "Shared material backdrops").
//
//   BackdropPatch { backdrop: sharedBackdrop; kind: "regular"; radius: Theme.radius.banner; anchors.fill: parent }
//
// Same look and the same properties as the core Material (kind, radius, continuous,
// tint, strength, darkStyle, vibrant, fillColor): the blurred backdrop behind the
// item with the kind's saturation, masked to the shape, the tint on top and the
// Increase Contrast hairline. Moving it costs no offscreen pass (the blur is shared).
// It shares when the kind blurs by the backdrop's `blur` or `secondBlur`; otherwise,
// and without a ready backdrop (software renderer, Reduce Transparency, no
// backdrop), it is a plain core Material over the backdrop's source.
import QtQuick
import Tessera.Core

Item {
    id: root

    property Item backdrop: null
    // What the fallback Material blurs (the backdrop's source when there is one).
    property Item source: backdrop && backdrop.source ? backdrop.source : Backdrops.underlay
    property string kind: "regular"
    property real radius: 0
    property bool continuous: radius >= 12
    property var tint: undefined
    property real strength: 1.0

    readonly property var spec: Theme.materials[kind] !== undefined ? Theme.materials[kind] : Theme.materials.regular
    readonly property bool darkStyle: spec.darkStyle === true
    readonly property var vibrant: Theme.vibrantFor(darkStyle)
    readonly property bool _second: backdrop !== null && spec.blur !== backdrop.blur && spec.blur === backdrop.secondBlur
    readonly property bool shared: backdrop !== null && backdrop.ready && (spec.blur === backdrop.blur || _second)
    readonly property bool effectsAvailable: shared || (fallback.item !== null && fallback.item.effectsAvailable)
    readonly property color tintColor: tint !== undefined ? tint : spec.tint
    readonly property color fillColor: fallback.item !== null ? fallback.item.fillColor : tintColor

    Loader {
        id: fallback
        anchors.fill: parent
        active: !root.shared
        sourceComponent: Material {
            kind: root.kind
            source: root.source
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

            // Visible patches of the second blur keep that texture alive.
            readonly property bool usesSecond: root._second && visible
            property bool _counted: false
            function countSecond(on) {
                if (on === _counted || !root.backdrop)
                    return
                _counted = on
                root.backdrop.secondUsers += on ? 1 : -1
            }
            onUsesSecondChanged: countSecond(usesSecond)
            Component.onDestruction: countSecond(false)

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
                property var source: root._second ? (patch._counted ? root.backdrop.secondTexture : null)
                                                  : root.backdrop.texture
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
