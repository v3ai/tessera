// CCSlider — tall vertical slider (brightness, volume), overlays spec 4.6.
// Drag anywhere on it: the fill follows the finger 1:1 relative to where the
// touch began (a tap never jumps). Past either end the slider stretches along
// its long axis with a rubber band, anchored at the opposite end, and springs
// back on release. One Rigid impact when the value arrives at 0 or 1, no
// detents, no readout. A press grows it a little; a long press asks to expand.
import QtQuick
import Tessera.Core

Item {
    id: root

    property real value: 0              // 0..1, bound by the owner
    property string icon                // glyph name; "sun" draws the brightness sun
    property real glyphSize: CCStyle.sliderGlyph
    property bool expandable: true      // long press emits expandRequested()
    property real radius: Theme.radius.xlarge
    readonly property bool pressed: drag.active || press.pressed
    readonly property real _h: Math.max(1, height)
    readonly property real _r: Math.min(radius, width / 2)
    // Over-drag stretch along the long axis (1 at rest).
    readonly property real stretchY: stretch.value
    readonly property real stretchX: 1 - (stretch.value - 1) * 0.25

    signal moved(real value)
    signal expandRequested()

    Accessible.role: Accessible.Slider
    Accessible.name: icon === "sun" ? qsTr("Brightness") : qsTr("Volume")

    // Press hint: grows to 1.04 while pressed (before or during a drag).
    scale: pressed ? CCStyle.pressScale : 1
    Behavior on scale { SpringBehavior { preset: CCStyle.pressPreset } }

    SpringValue { id: stretch; preset: CCStyle.releasePreset; Component.onCompleted: snapTo(1) }
    // true: stretching upward (anchored at the bottom), false: downward
    property bool _stretchUp: true

    Item {
        id: body
        anchors.fill: parent
        transform: Scale {
            origin.x: root.width / 2
            origin.y: root._stretchUp ? root.height : 0
            xScale: root.stretchX
            yScale: root.stretchY
        }

        Rectangle {
            id: track
            objectName: "sliderTrack"
            // the stretch the track is drawn with (tests)
            readonly property real scaleY: root.stretchY
            anchors.fill: parent
            radius: root._r
            color: Theme.tileOff
            border.width: 0.5
            border.color: CCStyle.hairline
        }

        // Fill: the track's own pill shape cut off by a flat top at the value. A clipping
        // band (the value's height, from the bottom) shows the lower part of a full-size
        // pill, so the fill follows the track's curve at every value: a low value is a
        // sliver inside the round bottom, never a wider block poking out of it.
        Item {
            id: fill
            objectName: "sliderFill"
            // the drawn fill's shape (tests): radius and the full pill it is cut from
            readonly property alias shapeRadius: fillShape.radius
            readonly property alias shapeHeight: fillShape.height
            anchors.bottom: parent.bottom
            width: parent.width
            height: Motion.clamp(root.value, 0, 1) * root._h
            clip: true
            visible: height > 0
            Rectangle {
                id: fillShape
                y: fill.height - height
                width: fill.width
                height: root.height
                radius: root._r
                color: Theme.tileOn
            }
        }

        // Glyph 18 pt above the bottom; dark grey once the fill top passes its centre.
        readonly property real glyphCentreY: root.height - CCStyle.sliderGlyphBottom - root.glyphSize / 2
        readonly property color glyphColor: fill.height > root.height - glyphCentreY ? CCStyle.coveredGlyph
                                                                                    : Theme.tileGlyphOff
        CCGlyph {
            objectName: "sliderIcon"
            visible: root.icon !== "sun"
            anchors.horizontalCenter: parent.horizontalCenter
            y: body.glyphCentreY - root.glyphSize / 2
            name: root.icon
            size: root.glyphSize
            color: body.glyphColor
        }
        // Brightness: a sun whose rays lengthen with the value.
        Item {
            id: sun
            objectName: "sliderSun"
            visible: root.icon === "sun"
            width: root.glyphSize
            height: root.glyphSize
            anchors.horizontalCenter: parent.horizontalCenter
            y: body.glyphCentreY - height / 2
            readonly property real rayLength: Motion.mix(2, 4.5, Motion.clamp(root.value, 0, 1))
            readonly property real core: root.glyphSize * 0.36
            Rectangle {
                anchors.centerIn: parent
                width: sun.core
                height: width
                radius: width / 2
                color: body.glyphColor
            }
            Repeater {
                model: 8
                delegate: Item {
                    required property int index
                    anchors.fill: parent
                    rotation: index * 45
                    Rectangle {
                        width: 2
                        radius: 1
                        height: sun.rayLength
                        x: (parent.width - width) / 2
                        y: parent.height / 2 - sun.core / 2 - 2 - height
                        color: body.glyphColor
                    }
                }
            }
        }
    }

    property real _start: 0
    property bool _atEnd: false

    // Press (hint) and long press (expand).
    // Press (hint) and long press (expand). Drag-threshold policy: the grab stays
    // passive, so the drag below takes over as soon as the finger moves.
    TapHandler {
        id: press
        longPressThreshold: CCStyle.longPressSeconds
        gesturePolicy: TapHandler.DragThreshold
        onLongPressed: if (root.expandable && !drag.active) {
            Haptics.impact(Haptics.Medium)
            root.expandRequested()
        }
    }

    DragHandler {
        id: drag
        target: null
        xAxis.enabled: false
        dragThreshold: 4
        // Nobody may steal a slider drag (the panel's swipe-up-to-close included).
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersAndItems
        onActiveChanged: {
            if (active) {
                stretch.stop()
                root._start = root.value
                root._atEnd = root.value <= 0 || root.value >= 1
            } else {
                stretch.animateTo(1, stretch.velocity)
            }
        }
        onActiveTranslationChanged: {
            const raw = root._start - activeTranslation.y / root._h
            const v = Motion.clamp(raw, 0, 1)
            const end = v <= 0 || v >= 1
            if (end && !root._atEnd)
                Haptics.impact(Haptics.Rigid)
            root._atEnd = end
            // past the end: stretch, anchored at the opposite end
            const over = raw > 1 ? (raw - 1) * root._h : raw < 0 ? -raw * root._h : 0
            if (over > 0)
                root._stretchUp = raw > 1
            const L = CCStyle.sliderStretchLength
            stretch.snapTo(1 + CCStyle.sliderStretch * Motion.rubberBand(over, L, 0.55) / L)
            if (v !== root.value)
                root.moved(v)
        }
    }
}
