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
        readonly property real radius: view.inset ? KitTheme.radius.groupedCard : 0
        readonly property real side: view.inset ? KitTheme.insetMargin : 0
        property Item rowItem: null

        width: view.width
        height: rowItem ? rowItem.height : 0

        ContinuousRect {
            objectName: "cellCard"
            x: cell.side
            width: parent.width - 2 * cell.side
            height: parent.height
            color: KitTheme.bg("secondaryGrouped", view.Elevation.elevated)
            topLeftRadius: cell.isFirst ? cell.radius : 0
            topRightRadius: cell.isFirst ? cell.radius : 0
            bottomLeftRadius: cell.isLast ? cell.radius : 0
            bottomRightRadius: cell.isLast ? cell.radius : 0
        }
        Binding { target: cell.rowItem; property: "x"; value: cell.side; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "width"; value: cell.width - 2 * cell.side; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "isFirst"; value: cell.isFirst; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "isLast"; value: cell.isLast; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "cornerRadius"; value: cell.radius; when: cell.rowItem !== null }

        Component.onCompleted: {
            if (view.rowDelegate)
                rowItem = view.rowDelegate.createObject(cell, { "model": cell.model, "index": cell.index })
            // `index` is handed in once at creation; keep it bound so it follows inserts/removes.
            if (rowItem && rowItem.index !== undefined)
                rowItem.index = Qt.binding(() => cell.index)
        }
    }
}
