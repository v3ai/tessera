// NoteListView - local variant of Kit's GroupedListView for a model that is reset often
// (every autosave, pin, search keystroke).
//
// A ListView with `section.delegate` keeps stale / shifted section headers after a model
// reset (Qt 6.10: the first header goes missing, the rest move up one). Here the header is part
// of the first cell of its section and reads the attached ListView.section, which is always
// right. Same API and look as GroupedListView; see docs/core-requests/kit-notes.md.
import QtQuick
import Tessera.Kit

ListView {
    id: view
    property bool inset: true
    property string sectionProperty
    property Component rowDelegate: null
    property real bottomPadding: KitTheme.safeBottom + KitTheme.spacing.l

    clip: true
    // No current item: ListView would hand the keyboard focus to it when rows come and go,
    // taking it away from the search field in the header.
    currentIndex: -1
    keyNavigationEnabled: false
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

    delegate: Item {
        id: cell
        required property int index
        required property var model
        objectName: "groupedCell"
        readonly property string sectionName: ListView.section
        readonly property bool isFirst: index === 0 || ListView.previousSection !== ListView.section
        readonly property bool isLast: index === view.count - 1 || ListView.nextSection !== ListView.section
        readonly property real radius: view.inset ? KitTheme.radius.medium + 2 : 0
        readonly property real side: view.inset ? KitTheme.insetMargin : 0
        readonly property bool hasHeader: isFirst && sectionName !== ""
        readonly property real headerHeight: isFirst ? (hasHeader ? headText.implicitHeight + KitTheme.spacing.xl + KitTheme.spacing.s : KitTheme.spacing.s) : 0
        property Item rowItem: null

        width: view.width
        height: headerHeight + (rowItem ? rowItem.height : 0)

        KitText {
            id: headText
            objectName: "sectionHeader"
            visible: cell.hasHeader
            x: view.inset ? KitTheme.margin + KitTheme.spacing.l : KitTheme.margin
            width: cell.width - x - KitTheme.margin
            y: cell.headerHeight - height - KitTheme.spacing.s + 2
            text: cell.sectionName.toUpperCase()
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            elide: Text.ElideRight
        }
        Rectangle {
            objectName: "cellCard"
            x: cell.side
            y: cell.headerHeight
            width: parent.width - 2 * cell.side
            height: cell.rowItem ? cell.rowItem.height : 0
            color: KitTheme.groupedRowBackground
            topLeftRadius: cell.isFirst ? cell.radius : 0
            topRightRadius: cell.isFirst ? cell.radius : 0
            bottomLeftRadius: cell.isLast ? cell.radius : 0
            bottomRightRadius: cell.isLast ? cell.radius : 0
        }
        Binding { target: cell.rowItem; property: "x"; value: cell.side; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "y"; value: cell.headerHeight; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "width"; value: cell.width - 2 * cell.side; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "isFirst"; value: cell.isFirst; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "isLast"; value: cell.isLast; when: cell.rowItem !== null }
        Binding { target: cell.rowItem; property: "cornerRadius"; value: cell.radius; when: cell.rowItem !== null }

        Component.onCompleted: {
            if (view.rowDelegate)
                rowItem = view.rowDelegate.createObject(cell, { "model": cell.model, "index": cell.index })
        }
    }
}
