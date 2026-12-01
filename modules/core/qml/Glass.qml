// Glass — the material of the floating control layer (foundations 5.4): buttons, pills, bars.
//
//   Glass { width: 56; height: 56; pressed: tap.pressed
//           Icon { anchors.centerIn: parent; name: "list-add-symbolic"; color: parent.contentColor } }
//   Glass { variant: "clear" }                      // only over media (photos, video, viewfinder)
//   Glass { tint: Theme.accent }                    // tinted primary action; content white
//
// Layers: shadow, lightly blurred backdrop (`source`, default Backdrops.underlay; items inside the
// underlay use Backdrops.wallpaper as with Material), tint by style, a specular hairline rim, and a
// touch glow. Pressing scales the element up (1.06 up to 60 pt, 1.02 for larger bars) and releases
// with the bouncy spring. `darkStyle` follows the appearance (backdrop-adaptive switching is not
// implemented yet). Reduce Transparency draws the opaque material colour; the software renderer
// draws near-opaque fallbacks. The refracting lens edge needs a shader and is not drawn yet.
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property string variant: "regular"       // "regular" | "clear"
    property Item source: Backdrops.underlay
    property real radius: Math.min(width, height) / 2
    property bool pressed: false
    // Where the finger is (item coordinates), for the glow; centre by default.
    property point pressPoint: Qt.point(width / 2, height / 2)
    property color tint: "transparent"
    property bool darkStyle: Theme.dark
    readonly property bool clear: variant === "clear"
    readonly property bool tinted: tint.a > 0
    readonly property bool effectsAvailable: material.effectsAvailable
    // Colour for monochrome labels and glyphs on this glass.
    readonly property color contentColor: tinted || clear ? Theme.glass.darkContent
                                          : (darkStyle ? Theme.glass.darkContent : Theme.glass.lightContent)
    readonly property real pressScale: Math.max(width, height) <= 60 ? Theme.glass.pressScale : Theme.glass.pressScaleBar
    readonly property color fillColor: material.fillColor
    default property alias content: contentItem.data

    readonly property color _tint: tinted ? Qt.rgba(tint.r, tint.g, tint.b, Theme.glass.tintedAlpha)
                                   : clear ? Theme.glass.clearTint
                                   : (darkStyle ? Theme.glass.darkTint : Theme.glass.lightTint)
    readonly property color _fallback: tinted ? Qt.rgba(tint.r, tint.g, tint.b, 1)
                                       : clear ? Theme.glass.clearFallback
                                       : (darkStyle ? Theme.glass.darkFallback : Theme.glass.lightFallback)

    scale: pressSpring.value

    SpringValue {
        id: pressSpring
        preset: Motion.bouncy
        Component.onCompleted: snapTo(1)
    }
    onPressedChanged: {
        pressSpring.preset = pressed ? Motion.snappy : Motion.bouncy
        pressSpring.animateTo(pressed ? pressScale : 1.0, 0)
        if (pressed)
            glow.opacity = 1
    }

    RectangularShadow {
        anchors.fill: parent
        visible: root.effectsAvailable
        radius: root.radius
        offset.y: Theme.glass.shadowOffsetY
        blur: Theme.glass.shadowBlur
        color: root.clear ? Theme.glass.clearShadow : Theme.glass.shadow
    }

    Material {
        id: material
        anchors.fill: parent
        source: root.source
        radius: root.radius
        kind: root.darkStyle ? "chrome" : "regular"
        blur: (root.clear ? Theme.glass.clearBlur : Theme.glass.blur) / Theme.blurMax
        saturation: Theme.glass.saturation
        tint: effectsAvailable ? root._tint : root._fallback
    }

    ContinuousRect {
        objectName: "glassRim"
        anchors.fill: parent
        radius: root.radius
        border.width: Theme.hairline
        border.color: root.clear ? Theme.glass.clearRim : Theme.glass.rim
        visible: !LiveSettings.reduceTransparency
    }

    // Touch glow (white 0.20). Small elements glow as a whole; on larger ones a 66 pt disc follows the
    // finger, clipped to the straight middle of the shape so it never leaves the rounded ends.
    Item {
        id: glow
        objectName: "glassGlow"
        anchors.fill: parent
        opacity: 0
        visible: opacity > 0
        readonly property bool whole: Math.max(root.width, root.height) <= Theme.glass.glowRadius * 2
        states: State {
            when: !root.pressed
            PropertyChanges { glow.opacity: 0 }
        }
        transitions: Transition {
            NumberAnimation { property: "opacity"; duration: Motion.normal }
        }
        ContinuousRect {
            anchors.fill: parent
            visible: glow.whole
            radius: root.radius
            color: Theme.glass.glow
        }
        Item {
            visible: !glow.whole
            x: Math.min(root.radius, root.width / 2)
            width: Math.max(0, root.width - 2 * x)
            height: parent.height
            clip: true
            Rectangle {
                width: Theme.glass.glowRadius * 2
                height: width
                radius: width / 2
                x: root.pressPoint.x - parent.x - width / 2
                y: root.pressPoint.y - height / 2
                color: Theme.glass.glow
            }
        }
    }

    Item {
        id: contentItem
        anchors.fill: parent
    }
}
