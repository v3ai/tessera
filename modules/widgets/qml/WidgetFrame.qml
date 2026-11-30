// STUB — Tessera.Widgets / WidgetFrame. See ../README.md for the contract.
// The rounded material tile every widget sits in. Sizes in home-grid cells.
import QtQuick
import Tessera.Core

Item {
    id: frame
    // "small" (2x2), "medium" (4x2), "large" (4x4)
    property string size: "small"
    // Backdrop to blur. Widgets on the home screen live inside the underlay,
    // so they must blur the wallpaper only.
    property Item backdrop: Backdrops.wallpaper
    default property alias content: inner.data

    readonly property real cell: (Theme.screenWidth - 2 * Theme.spacing.xl) / Theme.grid.columns
    implicitWidth: size === "small" ? 2 * cell - Theme.spacing.l : 4 * cell - Theme.spacing.l
    implicitHeight: size === "large" ? 4 * cell - Theme.spacing.l : 2 * cell - Theme.spacing.l

    Material {
        anchors.fill: parent
        kind: "thin"
        source: frame.backdrop
        radius: Theme.radius.widget
    }
    Item {
        id: inner
        anchors.fill: parent
        anchors.margins: Theme.spacing.l
    }
}
