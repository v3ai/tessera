// GroupedList - scrolling container of ListSections (edge-to-edge sections).
// InsetGroupedList is the same with rounded, inset sections.
//   GroupedList { id: list
//       ListSection { header: "General"; ListRow { title: "About"; chevron: true } } }
// Inside a Page the Page finds it automatically and drives the large title collapse.
import QtQuick

Flickable {
    id: list
    property bool inset: false
    default property alias content: col.data
    property real topPadding: KitTheme.spacing.s
    property real bottomPadding: KitTheme.safeBottom + KitTheme.spacing.l

    contentWidth: width
    contentHeight: col.height + topPadding + bottomPadding
    boundsBehavior: Flickable.DragAndOvershootBounds
    // Fling feel closer to the exponential decay of motion spec 4 (K2; full physics: K7).
    maximumFlickVelocity: 5000
    flickDeceleration: 2500
    flickableDirection: Flickable.VerticalFlick
    clip: true

    Rectangle {
        // Backing colour for overscroll areas, behind the content.
        parent: list
        z: -1
        anchors.fill: parent
        color: KitTheme.bg("grouped", list.Elevation.elevated)
    }
    Column {
        id: col
        y: list.topPadding
        width: list.width
        // Positions now, not at the next frame: a tap right after the sections changed (search
        // typing) must hit the rows where they are.
        KitLayout.immediate: true
        // Sections read this to pick their style.
        property bool inset: list.inset
    }
}
