// DayView - week strip, date title and a pager of day timelines.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    objectName: "dayView"
    property var selected: new Date()
    signal selectRequested(var date)
    signal eventClicked(var occ, var day)
    signal eventLongPressed(var occ, var day, Item source, real x, real y)

    property bool _prog: false
    property bool _placed: false
    property real scrollY: 0
    readonly property real hourHeight: 56

    function _sync(animated) {
        const idx = H.dayIndex(selected)
        if (pager.currentIndex === idx)
            return
        _prog = true
        if (animated && Math.abs(pager.currentIndex - idx) <= 2)
            pager.currentIndex = idx
        else {
            pager.positionViewAtIndex(idx, ListView.SnapPosition)
            pager.currentIndex = idx
        }
        _prog = false
    }
    onSelectedChanged: _sync(true)
    function showDate(d) {
        _prog = true
        pager.positionViewAtIndex(H.dayIndex(d), ListView.SnapPosition)
        pager.currentIndex = H.dayIndex(d)
        _prog = false
        strip.show(d)
    }
    // Initial scroll: today = the current time minus 1.5 h; another day = its first timed event
    // minus 30 min, else 08:00. The position is then shared while paging through days.
    function resetScroll() {
        const n = CalendarStore.now
        let minutes = 8 * 60
        if (H.sameDay(selected, n)) {
            minutes = n.getHours() * 60 + n.getMinutes() - 90
        } else {
            const occs = (CalendarStore.occurrencesFor(H.startOfDay(selected), 1)[0] || []).filter(o => !o.allDay)
            let first = -1
            for (const o of occs) {
                const m = H.sameDay(o.start, selected) ? o.start.getHours() * 60 + o.start.getMinutes() : 0
                if (first < 0 || m < first)
                    first = m
            }
            if (first >= 0)
                minutes = first - 30
        }
        scrollY = Math.max(0, minutes / 60 * hourHeight)
    }
    // centre of the day column (zoom origin when coming back from the day view)
    function dayCenter() { return Qt.point(width / 2, height / 2) }

    Rectangle {
        anchors.fill: parent
        color: KitTheme.background
    }
    WeekStrip {
        id: strip
        width: parent.width
        selected: root.selected
        onSelectRequested: (d) => root.selectRequested(d)
    }
    Rectangle {
        id: titleBar
        y: strip.height
        width: parent.width
        height: 30
        color: KitTheme.background
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        KitText {
            objectName: "dayTitle"
            x: KitTheme.margin
            width: parent.width - 2 * KitTheme.margin
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            text: H.fullDate(root.selected)
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.footnote.pixelSize
            font.weight: Font.DemiBold
        }
    }
    ListView {
        id: pager
        objectName: "dayPager"
        y: titleBar.y + titleBar.height
        width: parent.width
        height: parent.height - y
        orientation: ListView.Horizontal
        model: width > 0 ? H.DAY_COUNT : 0
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: 0
        preferredHighlightEnd: width
        highlightMoveDuration: KitMotion.slow
        highlightMoveVelocity: -1
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 0
        clip: true
        flickDeceleration: 3000
        onCountChanged: if (count > 0 && !root._placed) { root._placed = true; Qt.callLater(root.showDate, root.selected) }
        onCurrentIndexChanged: {
            if (root._prog || currentIndex < 0)
                return
            if (dragging || flicking) {
                KitHaptics.selection()
                root.selectRequested(H.dateFromDayIndex(currentIndex))
            }
        }
        delegate: DayTimeline {
            required property int index
            width: pager.width
            height: pager.height
            day: H.dateFromDayIndex(index)
            hourHeight: root.hourHeight
            scrollShare: root.scrollY
            onUserScrolled: (y) => root.scrollY = y
            onEventClicked: (occ, d) => root.eventClicked(occ, d)
            onEventLongPressed: (occ, d, src, x, y) => root.eventLongPressed(occ, d, src, x, y)
        }
    }
}
