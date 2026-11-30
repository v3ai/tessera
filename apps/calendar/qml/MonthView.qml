// MonthView - swipeable month grid with event dots, and the selected day's agenda below it.
// Tap a day to select it; tap the selected day again (or the agenda header) to open the day view.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    readonly property color onAccent: Qt.rgba(1, 1, 1, 1) // no KitTheme token yet
    objectName: "monthView"
    property var selected: new Date()
    signal selectRequested(var date)          // user picked / swiped to a date
    signal dayOpened(var date, point origin)
    signal eventClicked(var occ, var day)
    signal eventLongPressed(var occ, var day, Item source, real x, real y)
    signal eventDeleteRequested(var occ, var day)

    readonly property real gridRowH: 50
    readonly property real titleH: 54
    readonly property real weekdayH: 24
    readonly property real pagerH: titleH + weekdayH + 6 * gridRowH + 6
    property bool _prog: false
    property bool _placed: false

    function _sync(animated) {
        const idx = H.monthIndexOf(selected)
        if (pager.currentIndex === idx)
            return
        _prog = true
        if (animated && Math.abs(pager.currentIndex - idx) <= 2) {
            pager.currentIndex = idx
        } else {
            pager.positionViewAtIndex(idx, ListView.SnapPosition)
            pager.currentIndex = idx
        }
        _prog = false
    }
    onSelectedChanged: _sync(true)
    function showDate(d) {
        _prog = true
        pager.positionViewAtIndex(H.monthIndexOf(d), ListView.SnapPosition)
        pager.currentIndex = H.monthIndexOf(d)
        _prog = false
    }
    // centre of a day's cell in this item's coordinates
    function cellCenter(d) {
        const it = pager.itemAtIndex(H.monthIndexOf(d))
        if (!it)
            return Qt.point(width / 2, pagerH / 2)
        const r = it.cellRect(d)
        return it.mapToItem(root, r.x + r.width / 2, r.y + r.height / 2)
    }

    ListView {
        id: pager
        objectName: "monthPager"
        width: parent.width
        height: root.pagerH
        orientation: ListView.Horizontal
        model: width > 0 ? H.MONTH_COUNT : 0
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
                const y = H.yearOfMonthIndex(currentIndex), m = H.monthOfMonthIndex(currentIndex)
                const now = CalendarStore.now
                const d = (now.getFullYear() === y && now.getMonth() === m) ? H.startOfDay(now) : new Date(y, m, 1)
                KitHaptics.selection()
                root.selectRequested(d)
            }
        }
        delegate: Item {
            id: monthPage
            required property int index
            readonly property int y0: H.yearOfMonthIndex(index)
            readonly property int m0: H.monthOfMonthIndex(index)
            readonly property date start: H.gridStart(y0, m0)
            readonly property var days: { CalendarStore.revision; return CalendarStore.occurrencesFor(start, 42) }
            readonly property real cellW: width / 7
            width: pager.width
            height: pager.height

            function cellRect(d) {
                const i = Math.max(0, Math.min(41, Math.round((H.startOfDay(d) - H.startOfDay(start)) / 86400000)))
                return Qt.rect((i % 7) * cellW, root.titleH + root.weekdayH + Math.floor(i / 7) * root.gridRowH, cellW, root.gridRowH)
            }

            Row {
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                height: root.titleH
                spacing: KitTheme.spacing.s
                KitText {
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    objectName: "monthTitle"
                    text: H.monthName(monthPage.m0, false)
                    font: KitTheme.largeTitle
                    color: (CalendarStore.now.getMonth() === monthPage.m0 && CalendarStore.now.getFullYear() === monthPage.y0) ? KitTheme.red : KitTheme.label
                    elide: Text.ElideNone
                }
                KitText {
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: String(monthPage.y0)
                    font: KitTheme.title2
                    color: KitTheme.secondaryLabel
                }
            }
            Row {
                y: root.titleH
                width: parent.width
                height: root.weekdayH
                Repeater {
                    model: 7
                    delegate: KitText {
                        required property int index
                        width: monthPage.cellW
                        height: root.weekdayH
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: H.dayLetter((H.firstDow() + index) % 7)
                        font: KitTheme.footnote
                        color: ((H.firstDow() + index) % 7 === 0 || (H.firstDow() + index) % 7 === 6) ? KitTheme.tertiaryLabel : KitTheme.secondaryLabel
                    }
                }
            }
            Rectangle {
                y: root.titleH + root.weekdayH
                width: parent.width
                height: KitTheme.hairline
                color: KitTheme.separator
            }
            Repeater {
                model: 42
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property date day: H.addDays(monthPage.start, index)
                    readonly property bool inMonth: day.getMonth() === monthPage.m0
                    readonly property bool isToday: H.sameDay(day, CalendarStore.now)
                    readonly property bool isSel: H.sameDay(day, root.selected)
                    readonly property var evs: monthPage.days[index] || []
                    x: (index % 7) * monthPage.cellW
                    y: root.titleH + root.weekdayH + 4 + Math.floor(index / 7) * root.gridRowH
                    width: monthPage.cellW
                    height: root.gridRowH
                    Rectangle {
                        id: disc
                        objectName: "dayDisc"
                        y: 3
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 34
                        height: 34
                        radius: 17
                        color: cell.isToday ? KitTheme.red : KitTheme.label
                        opacity: (cell.isSel || cell.isToday) ? 1 : 0
                        scale: cell.isSel ? 1 : (cell.isToday ? 0.0 : 0.6)
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
                        visible: opacity > 0.01
                    }
                    KitText {
                        objectName: "dayNumber"
                        y: 3
                        width: parent.width
                        height: 34
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: cell.day.getDate()
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.title3.pixelSize
                        font.weight: (cell.isToday || cell.isSel) ? Font.DemiBold : Font.Normal
                        color: cell.isSel ? (cell.isToday ? onAccent : KitTheme.background)
                               : cell.isToday ? KitTheme.red
                               : cell.inMonth ? ((cell.day.getDay() === 0 || cell.day.getDay() === 6) ? KitTheme.secondaryLabel : KitTheme.label)
                               : KitTheme.tertiaryLabel
                        elide: Text.ElideNone
                    }
                    Row {
                        objectName: "dayDots"
                        y: 40
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 3
                        Repeater {
                            model: {
                                const seen = [], out = []
                                for (let i = 0; i < cell.evs.length && out.length < 3; ++i) {
                                    if (seen.indexOf(cell.evs[i].color) < 0) {
                                        seen.push(cell.evs[i].color)
                                        out.push(cell.evs[i].color)
                                    }
                                }
                                while (out.length < Math.min(3, cell.evs.length))
                                    out.push(out[out.length - 1])
                                return out
                            }
                            delegate: Rectangle {
                                required property var modelData
                                width: 6
                                height: 6
                                radius: 3
                                color: modelData
                                opacity: cell.inMonth ? 1 : 0.5
                            }
                        }
                    }
                    MouseArea {
                        objectName: "dayCell_" + cell.index
                        anchors.fill: parent
                        onClicked: {
                            if (cell.isSel) {
                                KitHaptics.impact(KitHaptics.Light)
                                root.dayOpened(cell.day, root.cellCenter(cell.day))
                            } else {
                                KitHaptics.selection()
                                root.selectRequested(cell.day)
                            }
                        }
                        onDoubleClicked: {
                            root.selectRequested(cell.day)
                            root.dayOpened(cell.day, root.cellCenter(cell.day))
                        }
                    }
                }
            }
        }
    }

    // ---- agenda of the selected day
    readonly property var agenda: { CalendarStore.revision; return CalendarStore.occurrencesFor(H.startOfDay(selected), 1)[0] || [] }

    Rectangle {
        id: agendaHeader
        y: root.pagerH
        width: parent.width
        height: 46
        color: KitTheme.groupedBackground
        Rectangle {
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        MouseArea {
            objectName: "agendaHeaderArea"
            anchors.fill: parent
            onClicked: root.dayOpened(root.selected, root.cellCenter(root.selected))
        }
        KitText {
            objectName: "agendaTitle"
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 2 * KitTheme.margin - 24
            text: H.sameDay(root.selected, CalendarStore.now) ? "Today, " + H.longDate(root.selected) : H.longDate(root.selected)
            font: KitTheme.headline
        }
        KitIcon {
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 16
            strokeWidth: 2.6
            color: KitTheme.tertiaryLabel
        }
    }
    InsetGroupedList {
        id: agendaList
        objectName: "agendaList"
        y: agendaHeader.y + agendaHeader.height
        width: parent.width
        height: parent.height - y
        topPadding: KitTheme.spacing.s
        bottomPadding: KitTheme.spacing.l
        ListSection {
            visible: root.agenda.length > 0
            Repeater {
                model: root.agenda
                delegate: SwipeActions {
                    id: swipe
                    required property var modelData
                    objectName: "agendaItem_" + modelData.key
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: (name) => root.eventDeleteRequested(swipe.modelData, H.startOfDay(root.selected))
                    EventRow {
                        occ: swipe.modelData
                        day: root.selected
                        onClicked: root.eventClicked(swipe.modelData, H.startOfDay(root.selected))
                        onLongPressed: (x, y) => root.eventLongPressed(swipe.modelData, H.startOfDay(root.selected), this, x, y)
                    }
                }
            }
        }
    }
    KitText {
        objectName: "agendaEmpty"
        visible: root.agenda.length === 0
        y: agendaList.y + 40
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: "No events"
        font: KitTheme.title3
        color: KitTheme.tertiaryLabel
    }
}
