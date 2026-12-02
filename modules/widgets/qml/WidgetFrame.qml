// WidgetFrame — the material tile every widget sits in. Sizes in home-grid cells:
// small 2x2, medium 4x2, large 4x4 (WidgetCatalog.cells(size)).
//
//   WidgetFrame { size: "medium"; onTapped: ... ShellText { text: "Hi" } }
//
// Press feedback: the tile scales down on a spring while a finger is on it and
// springs back (interruptible) on release. The tap handler is passive, so a
// parent Flickable/pager still scrolls when a drag starts on a widget.
import QtQuick
import Tessera.Core

Item {
    id: frame
    // "small" (2x2), "medium" (4x2), "large" (4x4)
    property string size: "small"
    // Backdrop to blur. Widgets on the home screen live inside the underlay,
    // so they must blur the wallpaper only.
    property Item backdrop: Backdrops.wallpaper
    // false: draw no tile (content only). Used by WidgetStack, which owns one tile for its pages.
    property bool framed: true
    // false: no press feedback / taps (edit mode, gallery previews).
    property bool interactive: true
    // Padding between the tile edge and the content.
    property real contentMargin: Theme.spacing.l
    default property alias content: inner.data

    readonly property bool pressed: interactive && tap.pressed
    readonly property real pressScale: pressSpring.value
    signal tapped()

    // Column pitch of the home grid (kept for older callers; sizes come from WidgetCatalog.frameSize).
    readonly property real cell: WidgetCatalog.columnPitch
    readonly property bool isSmall: size === "small"
    readonly property bool isMedium: size === "medium"
    readonly property bool isLarge: size === "large"
    // Home grid frame: small 158 x 158, medium 338 x 158, large 338 x 354 on a 393 pt screen.
    readonly property size frameSize: WidgetCatalog.frameSize(size)
    implicitWidth: frameSize.width
    implicitHeight: frameSize.height

    // Content area (inside the margins), for children that need absolute sizes.
    readonly property real innerWidth: width - 2 * contentMargin
    readonly property real innerHeight: height - 2 * contentMargin

    scale: pressSpring.value
    SpringValue {
        id: pressSpring
        preset: Motion.interactive
        Component.onCompleted: snapTo(1)
    }
    onPressedChanged: pressSpring.animateTo(pressed ? 0.965 : 1)

    // Material masks its blur and draws its tint with the same continuous-corner outline that
    // is stroked below, so the fill and the edge are one shape. No extra layer around it: a
    // layer here re-rendered the whole tile on every frame the widget moved (page swipes).
    Material {
        objectName: "widgetMaterial"
        anchors.fill: parent
        visible: frame.framed
        kind: "thin"
        source: frame.backdrop
        radius: Theme.radius.widget
    }
    ContinuousRect {
        anchors.fill: parent
        visible: frame.framed
        radius: Theme.radius.widget
        strokeWidth: 0.5
        strokeColor: ShellState.darkMode ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.45)
    }
    Item {
        id: inner
        anchors.fill: parent
        anchors.margins: frame.contentMargin
    }
    TapHandler {
        id: tap
        enabled: frame.interactive
        onTapped: frame.tapped()
    }
}
