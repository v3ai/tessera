// ContactList - local copy of Tessera.Kit GroupedListView; the section delegate reads the injected
// `section` context property instead of a `required property` (which goes stale when ListView
// reuses section items after a far jump; see docs/core-requests/kit-contacts.md).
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
import Tessera.Kit

ListView {
    id: view
    property bool inset: true
    property real trailingMargin: 0      // extra room kept free on the right (the index scrubber's gutter)
    property string sectionProperty
    property Component rowDelegate: null
    property real bottomPadding: KitTheme.safeBottom + KitTheme.spacing.l

    clip: true
    boundsBehavior: Flickable.DragAndOvershootBounds
    bottomMargin: bottomPadding
    cacheBuffer: 400
    section.property: sectionProperty
    section.criteria: ViewSection.FullString

    Rectangle {
        // Backing colour for overscroll areas, behind the content.
        parent: view
        z: -1
        anchors.fill: parent
        color: KitTheme.groupedBackground
    }

    section.delegate: Item {
        id: head
        objectName: "sectionHeader"
        readonly property string sectionText: section
        width: view.width
        height: section !== "" ? headText.implicitHeight + KitTheme.spacing.xl + KitTheme.spacing.s : KitTheme.spacing.s
        KitText {
            id: headText
            visible: head.sectionText !== ""
            x: view.inset ? KitTheme.margin + KitTheme.spacing.l : KitTheme.margin
            width: head.width - x - KitTheme.margin - view.trailingMargin
            anchors.bottom: parent.bottom
            anchors.bottomMargin: KitTheme.spacing.s - 2
            text: head.sectionText.toUpperCase()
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
        readonly property real radius: view.inset ? KitTheme.radius.medium + 2 : 0
        readonly property real side: view.inset ? KitTheme.insetMargin : 0
        property Item rowItem: null

        width: view.width
        height: rowItem ? rowItem.height : 0

        Rectangle {
            objectName: "cellCard"
            x: cell.side
            width: parent.width - 2 * cell.side - view.trailingMargin
            height: parent.height
            color: KitTheme.groupedRowBackground
            topLeftRadius: cell.isFirst ? cell.radius : 0
            topRightRadius: cell.isFirst ? cell.radius : 0
            bottomLeftRadius: cell.isLast ? cell.radius : 0
            bottomRightRadius: cell.isLast ? cell.radius : 0
        }
        Binding { target: cell.rowItem; property: "x"; value: cell.side; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "width"; value: cell.width - 2 * cell.side - view.trailingMargin; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "isFirst"; value: cell.isFirst; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "isLast"; value: cell.isLast; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "cornerRadius"; value: cell.radius; when: cell.rowItem !== null }

        Component.onCompleted: {
            if (view.rowDelegate)
                rowItem = view.rowDelegate.createObject(cell, { "model": cell.model, "index": cell.index })
        }
    }
}
