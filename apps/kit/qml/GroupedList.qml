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
    flickableDirection: Flickable.VerticalFlick
    clip: true

    Rectangle {
        // Backing colour for overscroll areas, behind the content.
        parent: list
        z: -1
        anchors.fill: parent
        color: KitTheme.groupedBackground
    }
    Column {
        id: col
        y: list.topPadding
        width: list.width
        // Sections read this to pick their style.
        property bool inset: list.inset
    }
}
