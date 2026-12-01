// ListSection - a titled group of rows inside a GroupedList / InsetGroupedList.
//   ListSection { header: "Network"; footer: "Known networks are joined automatically."
//       ListRow { title: "Wi-Fi"; value: "Home"; chevron: true }
//       ListRow { title: "Bluetooth"; value: "On"; chevron: true } }
// Rows get `isLast` set so the last one has no separator. Hide a row with visible: false.
import QtQuick

Item {
    id: section
    property string header
    property string footer
    // Inherited from the list; sections can also be used on their own.
    property bool inset: parent && parent.inset !== undefined ? parent.inset : true
    default property alias rows: rowCol.data

    width: parent ? parent.width : 320
    implicitHeight: headerText.height + card.height + (footer !== "" ? footerText.implicitHeight : 0)

    function _relayout() {
        let first = null
        let last = null
        const kids = rowCol.children
        const r = section.inset ? card.radius : 0
        for (let i = 0; i < kids.length; ++i) {
            const k = kids[i]
            if (k.isLast === undefined)
                continue
            k.isLast = false
            if (k.isFirst !== undefined)
                k.isFirst = false
            if (k.cornerRadius !== undefined)
                k.cornerRadius = r
            if (k.visible) {
                if (!first)
                    first = k
                last = k
            }
        }
        if (first && first.isFirst !== undefined)
            first.isFirst = true
        if (last)
            last.isLast = true
    }
    Component.onCompleted: _relayout()
    Connections {
        target: rowCol
        function onChildrenChanged() { Qt.callLater(section._relayout) }
        function onVisibleChildrenChanged() { Qt.callLater(section._relayout) }
    }

    KitText {
        id: headerText
        objectName: "sectionHeader"
        x: section.inset ? KitTheme.margin + KitTheme.spacing.l : KitTheme.margin
        width: section.width - x - KitTheme.margin
        height: section.header !== "" ? implicitHeight + KitTheme.spacing.s + 6 : (section.inset ? 0 : 0)
        verticalAlignment: Text.AlignBottom
        bottomPadding: section.header !== "" ? KitTheme.spacing.s - 2 : 0
        text: section.header.toUpperCase()
        font: KitTheme.footnote
        color: KitTheme.secondaryLabel
        visible: section.header !== ""
        elide: Text.ElideRight
    }
    // Card colour: the grouped row background, elevated inside sheets and other overlays.
    readonly property color cardColor: KitTheme.bg("secondaryGrouped", section.Elevation.elevated)
    Item {
        id: card
        objectName: "sectionCard"
        y: headerText.height
        x: section.inset ? KitTheme.insetMargin : 0
        width: section.width - 2 * x
        height: rowCol.childrenRect.height
        readonly property real radius: section.inset ? KitTheme.radius.groupedCard : 0
        readonly property color color: section.cardColor
        clip: section.inset
        // Continuous corners (foundations spec 6.1); plain fill when not inset.
        ContinuousRect {
            anchors.fill: parent
            radius: card.radius
            color: card.color
        }
        Column {
            id: rowCol
            width: parent.width
            KitLayout.immediate: true       // rows are where they are drawn before the next frame
        }
        Rectangle {
            visible: !section.inset
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        Rectangle {
            visible: !section.inset
            y: parent.height - height
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
    }
    KitText {
        id: footerText
        objectName: "sectionFooter"
        y: card.y + card.height
        x: section.inset ? KitTheme.margin + KitTheme.spacing.l : KitTheme.margin
        width: section.width - x - KitTheme.margin
        topPadding: section.footer !== "" ? KitTheme.spacing.s : 0
        bottomPadding: section.footer !== "" ? KitTheme.spacing.xs : 0
        text: section.footer
        font: KitTheme.footnote
        color: KitTheme.secondaryLabel
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        visible: section.footer !== ""
        // No explicit height (a section created hidden and shown later looped on it): the
        // section counts the implicit height only while there is a footer.
    }
    // Space between sections.
    height: implicitHeight + KitTheme.spacing.xxl
}
