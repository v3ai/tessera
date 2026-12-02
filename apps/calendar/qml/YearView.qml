// YearView - years stacked vertically, twelve mini months each (3 x 4).
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    objectName: "yearView"
    property int year: 2026                 // year to show / currently at the top
    signal monthPicked(int year, int month, point origin)

    readonly property real gap: 14
    readonly property real miniW: (width - 2 * KitTheme.margin - 2 * gap) / 3
    readonly property real miniH: 22 + 6 * 15
    readonly property real rowH: miniH + 14
    readonly property real headerH: 60
    readonly property real yearH: headerH + 4 * rowH + 18

    function showMonth(y, m) {
        // Show the year from its top when the month's row fits, else centre the row (no animation:
        // called while the view is hidden).
        const row = Math.floor(m / 3)
        const top = (y - H.FIRST_YEAR) * yearH
        let target = top
        if (headerH + (row + 1) * rowH > height - 8)
            target = top + headerH + row * rowH - (height - rowH) / 2
        _jumpTo(target, true)
    }
    function showYear(y) {
        _jumpTo((y - H.FIRST_YEAR) * yearH, false)
    }
    // A far contentY jump makes the ListView build every year between the old and the new
    // position (at start: 1970 up to now, ~450 ms and 150 MB); positioning at the year first
    // only builds the years on screen. Every year has the same height, so contentY stays exact.
    function _jumpTo(cy, clamp) {
        if (lv.count <= 0) {
            lv.contentY = clamp ? 0 : cy
            return
        }
        lv.forceLayout()                // at creation the list has not laid out its first item yet
        if (clamp)
            cy = Math.max(0, Math.min(cy, lv.contentHeight - lv.height))
        lv.positionViewAtIndex(Math.max(0, Math.min(lv.count - 1, Math.floor(cy / yearH))), ListView.Beginning)
        lv.contentY = cy
    }
    // centre of a month's mini calendar in this item's coordinates
    function monthCenter(y, m) {
        const row = Math.floor(m / 3), col = m % 3
        const cy = (y - H.FIRST_YEAR) * yearH + headerH + row * rowH + miniH / 2 - lv.contentY
        return Qt.point(KitTheme.margin + col * (miniW + gap) + miniW / 2, Math.max(0, Math.min(height, cy)))
    }
    function animateToYear(y) {
        scroll.snapTo(lv.contentY)
        scroll.animateTo(Math.max(0, Math.min((y - H.FIRST_YEAR) * yearH, lv.contentHeight - lv.height)), 0)
    }
    readonly property int topYear: H.FIRST_YEAR + Math.max(0, Math.min(H.LAST_YEAR - H.FIRST_YEAR, Math.floor((lv.contentY + yearH * 0.35) / yearH)))
    onTopYearChanged: root.year = topYear

    ListView {
        id: lv
        objectName: "yearList"
        anchors.fill: parent
        clip: true
        model: H.LAST_YEAR - H.FIRST_YEAR + 1
        boundsBehavior: Flickable.DragAndOvershootBounds
        bottomMargin: KitTheme.spacing.l
        delegate: Item {
            id: yearItem
            required property int index
            readonly property int y0: H.FIRST_YEAR + index
            width: lv.width
            height: root.yearH
            KitText {
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                height: root.headerH
                verticalAlignment: Text.AlignVCenter
                text: String(yearItem.y0)
                font: KitTheme.largeTitle
                color: CalendarStore.now.getFullYear() === yearItem.y0 ? KitTheme.red : KitTheme.label
            }
            Repeater {
                model: 12
                delegate: MiniMonth {
                    required property int index
                    objectName: "mini_" + yearItem.y0 + "_" + index
                    year: yearItem.y0
                    month: index
                    x: KitTheme.margin + (index % 3) * (root.miniW + root.gap)
                    y: root.headerH + Math.floor(index / 3) * root.rowH
                    width: root.miniW
                    height: root.miniH
                    onTapped: {
                        KitHaptics.selection()
                        const p = mapToItem(root, width / 2, height / 2)
                        root.monthPicked(yearItem.y0, index, p)
                    }
                }
            }
        }
    }
    KitSpring {
        id: scroll
        preset: KitMotion.smooth
        onValueChanged: if (running) lv.contentY = value
    }
}
