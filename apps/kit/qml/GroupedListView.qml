// GroupedListView - model-backed, virtualized grouped list (inset cards by default).
// Use it for long lists (mail, contacts, notes); use InsetGroupedList + ListSection for
// short static settings screens.
//
//   GroupedListView {
//       anchors.fill: parent
//       model: contactsModel                 // ListModel / array / C++ model, sorted by section
//       sectionProperty: "initial"           // role that groups rows; "" = one group
//       rowDelegate: Component {
//           ListRow {
//               required property var model  // handed in by the list
//               required property int index
//               title: model.name; chevron: true
//               onClicked: ...
//           }
//       }
//   }
//
// Every row is wrapped in a cell that draws the inset card background, sets the margins, and
// tells the ListRow `isFirst` / `isLast` (section boundaries, so only the first and last row of a
// group get rounded corners and the last has no separator). Section headers use the same
// look as ListSection. Inside a Page, the Page finds the list and drives the large-title collapse.
// Cells are "groupedCell" (their card is "cellCard"), headers "sectionHeader".
import QtQuick

ListView {
    id: view
    property bool inset: true
    property string sectionProperty
    property Component rowDelegate: null
    property real bottomPadding: KitTheme.safeBottom + KitTheme.spacing.l

    // Per-list values every cell reads (looked up once here instead of once per cell).
    readonly property color _cardColor: view.Elevation.elevated ? KitTheme.elevated.secondaryGroupedBackground
                                                                : KitTheme.secondaryGroupedBackground
    readonly property real _cardRadius: view.inset ? KitTheme.radius.groupedCard : 0
    readonly property real _side: view.inset ? KitTheme.insetMargin : 0

    clip: true
    // No current item: a text field in the header must keep focus while the model filters.
    currentIndex: -1
    keyNavigationEnabled: false
    highlightFollowsCurrentItem: false
    boundsBehavior: Flickable.DragAndOvershootBounds
    // Fling feel closer to the exponential decay of motion spec 4 (K2; full physics: K7).
    maximumFlickVelocity: 5000
    flickDeceleration: 2500
    bottomMargin: bottomPadding
    cacheBuffer: 400
    section.property: sectionProperty
    section.criteria: ViewSection.FullString

    Rectangle {
        // Backing colour for overscroll areas, behind the content.
        parent: view
        z: -1
        anchors.fill: parent
        color: KitTheme.bg("grouped", view.Elevation.elevated)
    }

    // The section name comes from the context property ListView injects (`section`), not a
    // `required` property: header items are cached and must follow the section they show now.
    section.delegate: Item {
        id: head
        objectName: "sectionHeader"
        readonly property string title: section
        width: view.width
        height: title !== "" ? headText.implicitHeight + KitTheme.spacing.xl + KitTheme.spacing.s : KitTheme.spacing.s
        KitText {
            id: headText
            visible: head.title !== ""
            x: view.inset ? KitTheme.margin + KitTheme.spacing.l : KitTheme.margin
            width: head.width - x - KitTheme.margin
            anchors.bottom: parent.bottom
            anchors.bottomMargin: KitTheme.spacing.s - 2
            text: head.title.toUpperCase()
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            elide: Text.ElideRight
        }
    }

    delegate: Item {
        id: cell
        required property int index
        required property var model
        objectName: "groupedCell"
        readonly property bool isFirst: index === 0 || ListView.previousSection !== ListView.section
        readonly property bool isLast: index === view.count - 1 || ListView.nextSection !== ListView.section
        readonly property real radius: view._cardRadius
        readonly property real side: view._side
        property Item rowItem: null

        width: view.width
        height: rowItem ? rowItem.height : 0

        ContinuousRect {
            objectName: "cellCard"
            x: cell.side
            width: parent.width - 2 * cell.side
            height: parent.height
            color: view._cardColor
            topLeftRadius: cell.isFirst ? cell.radius : 0
            topRightRadius: cell.isFirst ? cell.radius : 0
            bottomLeftRadius: cell.isLast ? cell.radius : 0
            bottomRightRadius: cell.isLast ? cell.radius : 0
        }

        // The row follows the cell through plain bindings (cheaper per cell than five Binding
        // objects, and the row only exists once they are set).
        Component.onCompleted: {
            if (!view.rowDelegate)
                return
            const r = view.rowDelegate.createObject(cell, { "model": cell.model, "index": cell.index })
            if (!r)
                return
            r.x = Qt.binding(() => cell.side)
            r.width = Qt.binding(() => cell.width - 2 * cell.side)
            r.isFirst = Qt.binding(() => cell.isFirst)
            r.isLast = Qt.binding(() => cell.isLast)
            r.cornerRadius = Qt.binding(() => cell.radius)
            // `index` is handed in once at creation; keep it bound so it follows inserts/removes.
            if (r.index !== undefined)
                r.index = Qt.binding(() => cell.index)
            rowItem = r
        }
    }
}
