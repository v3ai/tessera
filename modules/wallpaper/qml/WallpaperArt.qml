// WallpaperArt - renders one procedural wallpaper style with four colours.
// GPU path: a ShaderEffect cached in a layer, so zoom/parallax/dim transforms
// never re-run the shader (it only re-renders when colours or size change).
// Software-renderer fallback: gradient plus soft discs built from Rectangles.
import QtQuick

Item {
    id: root
    property string style: "mesh"      // "mesh" | "waves" | "orbs" | "solid" (plain c0, no shader)
    property real seed: 0
    property color c0: "black"
    property color c1: "black"
    property color c2: "black"
    property color c3: "black"

    // Fraction of the physical resolution the cached shader layer is rendered at. The art is
    // smooth gradients, so half resolution is indistinguishable and a quarter of the fill-rate.
    property real textureScale: 0.5

    // Only a known software renderer takes the fallback; Unknown (not yet
    // resolved at first evaluation) stays on the shader path.
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    readonly property bool plain: style === "solid"

    // A plain colour: one rectangle, no shader and no cached layer.
    Rectangle {
        objectName: "wallpaperSolid"
        anchors.fill: parent
        visible: root.plain
        color: root.c0
    }

    ShaderEffect {
        anchors.fill: parent
        visible: !root.software && !root.plain
        // Cached: scale/translate of the parent never re-runs the fragment shader.
        layer.enabled: !root.software && !root.plain
        layer.smooth: true
        layer.textureSize: Qt.size(Math.max(1, Math.ceil(root.width * Screen.devicePixelRatio * root.textureScale)),
                                   Math.max(1, Math.ceil(root.height * Screen.devicePixelRatio * root.textureScale)))

        property real seed: root.seed
        property real aspect: root.width / Math.max(1, root.height)
        property color c0: root.c0
        property color c1: root.c1
        property color c2: root.c2
        property color c3: root.c3
        fragmentShader: Qt.resolvedUrl("shaders/" + (root.style === "waves" || root.style === "orbs" ? root.style : "mesh") + ".frag.qsb")
    }

    // --- software fallback ---------------------------------------------------
    Item {
        anchors.fill: parent
        visible: root.software && !root.plain

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.c0 }
                GradientStop { position: 0.5; color: Qt.tint(root.c1, Qt.rgba(root.c0.r, root.c0.g, root.c0.b, 0.3)) }
                GradientStop { position: 1.0; color: root.c2 }
            }
        }
        Repeater {
            model: [
                { x: 0.70, y: 0.30, r: 0.55, c: 1 },
                { x: 0.15, y: 0.62, r: 0.50, c: 3 },
                { x: 0.75, y: 0.88, r: 0.45, c: 2 }
            ]
            Rectangle {
                required property var modelData
                readonly property real d: modelData.r * root.width * 2
                width: d
                height: d
                radius: d / 2
                x: modelData.x * root.width - d / 2 + Math.sin(root.seed + modelData.x) * root.width * 0.05
                y: modelData.y * root.height - d / 2
                color: modelData.c === 1 ? root.c1 : (modelData.c === 2 ? root.c2 : root.c3)
                opacity: 0.45
            }
        }
    }
}
