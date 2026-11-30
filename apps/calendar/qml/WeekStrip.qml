// WeekStrip - swipeable row of seven days above the day timeline.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    readonly property color onAccent: Qt.rgba(1, 1, 1, 1) // no KitTheme token yet
    objectName: "weekStrip"
    property var selected: new Date()
    signal selectRequested(var date)
    implicitHeight: 76
    height: implicitHeight
    property bool _prog: false
    property bool _placed: false

    function _sync(animated) {
        const idx = H.weekIndex(selected)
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
    function show(d) {
        _prog = true
        pager.positionViewAtIndex(H.weekIndex(d), ListView.SnapPosition)
        pager.currentIndex = H.weekIndex(d)
        _prog = false
    }

    ListView {
        id: pager
        objectName: "weekPager"
        anchors.fill: parent
        orientation: ListView.Horizontal
        model: width > 0 ? H.weekCount() : 0
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: 0
        preferredHighlightEnd: width
        highlightMoveDuration: KitMotion.slow
        highlightMoveVelocity: -1
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 0
        clip: true
        onCountChanged: if (count > 0 && !root._placed) { root._placed = true; Qt.callLater(root.show, root.selected) }
        onCurrentIndexChanged: {
            if (root._prog || currentIndex < 0)
                return
            if (dragging || flicking) {
                // same weekday in the new week
                const cur = H.weekIndex(root.selected)
                KitHaptics.selection()
                root.selectRequested(H.addDays(root.selected, (currentIndex - cur) * 7))
            }
        }
        delegate: Item {
            id: weekItem
            required property int index
            readonly property date start: H.weekStart(index)
            width: pager.width
            height: pager.height
            Repeater {
                model: 7
                delegate: Item {
                    id: dcell
                    required property int index
                    readonly property date day: H.addDays(weekItem.start, index)
                    readonly property bool isSel: H.sameDay(day, root.selected)
                    readonly property bool isToday: H.sameDay(day, CalendarStore.now)
                    x: index * weekItem.width / 7
                    width: weekItem.width / 7
                    height: weekItem.height
                    KitText {
                        y: 6
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: H.dayLetter(dcell.day.getDay())
                        font: KitTheme.footnote
                        color: (dcell.day.getDay() === 0 || dcell.day.getDay() === 6) ? KitTheme.tertiaryLabel : KitTheme.secondaryLabel
                    }
                    Rectangle {
                        y: 26
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 38
                        height: 38
                        radius: 19
                        color: dcell.isToday ? KitTheme.red : KitTheme.label
                        opacity: dcell.isSel ? 1 : 0
                        scale: dcell.isSel ? 1 : 0.6
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
                    }
                    KitText {
                        objectName: "weekDay_" + dcell.day.getDate()
                        y: 26
                        width: parent.width
                        height: 38
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: dcell.day.getDate()
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.title3.pixelSize
                        font.weight: (dcell.isSel || dcell.isToday) ? Font.DemiBold : Font.Normal
                        color: dcell.isSel ? (dcell.isToday ? onAccent : KitTheme.background)
                               : dcell.isToday ? KitTheme.red : KitTheme.label
                        elide: Text.ElideNone
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: { KitHaptics.selection(); root.selectRequested(dcell.day) }
                        onDoubleClicked: root.selectRequested(dcell.day)
                    }
                }
            }
        }
    }
}
