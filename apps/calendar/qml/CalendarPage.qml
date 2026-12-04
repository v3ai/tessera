// CalendarPage - the root screen: year, month and day views that zoom into each other.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Page {
    id: page
    objectName: "calendarPage"
    title: ""
    largeTitle: false

    property var selected: H.startOfDay(CalendarStore.now)
    property int mode: 1                    // 0 = year, 1 = month, 2 = day (the level being shown / zoomed to)
    property real zoomOx: width / 2
    property real zoomOy: height / 2
    readonly property real level: lvl.value
    readonly property real toolbarHeight: 49 + KitTheme.safeBottom

    KitSpring {
        id: lvl
        preset: KitMotion.smooth
        epsilon: 0.0005
        Component.onCompleted: snapTo(page.mode)
    }

    // The year overview and the day timeline are not on screen at start (the app opens on the
    // month): they are built one after the other shortly after the first frame, or at once
    // when the user gets there first. Building them up front cost more than the month itself.
    function _year() {
        yearLoader.active = true
        return yearLoader.item
    }
    function _day() {
        dayLoader.active = true
        return dayLoader.item
    }
    Timer {
        interval: 150
        repeat: true
        running: KitSettings.startupDone && !yearLoader.active
        onTriggered: {
            if (!dayLoader.active)
                dayLoader.active = true
            else
                yearLoader.active = true
        }
    }

    // ---- navigation between levels
    function _origin(p) { zoomOx = p.x; zoomOy = p.y }
    function openMonth(y, m, origin) {
        const now = CalendarStore.now
        selected = (now.getFullYear() === y && now.getMonth() === m) ? H.startOfDay(now) : new Date(y, m, 1)
        monthView.showDate(selected)
        _origin(origin)
        mode = 1
        lvl.animateTo(1)
    }
    function openDay(d, origin) {
        selected = H.startOfDay(d)
        _day().resetScroll()
        _day().showDate(selected)
        _origin(origin)
        mode = 2
        lvl.animateTo(2)
    }
    function goUp() {
        KitHaptics.selection()
        if (mode === 2) {
            monthView.showDate(selected)
            _origin(monthView.cellCenter(selected))
            mode = 1
            lvl.animateTo(1)
        } else if (mode === 1) {
            _year().showMonth(selected.getFullYear(), selected.getMonth())
            _origin(_year().monthCenter(selected.getFullYear(), selected.getMonth()))
            mode = 0
            lvl.animateTo(0)
        }
    }
    function goToday() {
        KitHaptics.impact(KitHaptics.Light)
        const t = H.startOfDay(CalendarStore.now)
        if (mode === 0)
            _year().animateToYear(t.getFullYear())
        if (mode === 2)
            _day().resetScroll()
        selected = t
    }
    function openEvent(occ, day) {
        if (stack)
            stack.push(Qt.resolvedUrl("EventPage.qml"), { uid: occ.uid, occStart: occ.start })
    }
    function requestDelete(occ) {
        pendingOcc = occ
        if (occ.recurring) {
            recurringDelete.present()
        } else {
            KitHaptics.notification(KitHaptics.Warning)
            CalendarStore.deleteEvent(occ.uid)
        }
    }
    property var pendingOcc: null

    // ---- bar buttons
    leading: NavButton {
        objectName: "levelBack"
        tint: KitTheme.red
        visible: page.mode > 0
        iconName: "chevron-left"
        text: page.mode === 2 ? H.monthName(page.selected.getMonth(), true) : String(page.selected.getFullYear())
        onClicked: page.goUp()
    }
    trailing: NavButton {
        objectName: "addButton"
        tint: KitTheme.red
        iconName: "plus"
        onClicked: _editor().openNew(page.mode === 0 ? CalendarStore.now : page.selected)
    }

    // ---- the three zoom levels
    component ZoomLayer: Item {
        property int zoomLevel: 0
        readonly property real d: lvl.value - zoomLevel
        readonly property real s: d < 0 ? 1 + d * 0.65 : 1 + d * 1.6
        opacity: d < 0 ? Math.max(0, 1 + d * 1.7) : Math.max(0, 1 - d * 1.9)
        visible: opacity > 0.01
        enabled: Math.abs(d) < 0.3
        transform: Scale {
            origin.x: page.zoomOx
            origin.y: page.zoomOy
            xScale: s
            yScale: s
        }
    }

    Item {
        id: host
        y: page.headerHeight
        width: parent.width
        height: parent.height - y - page.toolbarHeight
        clip: true

        ZoomLayer {
            zoomLevel: 0
            anchors.fill: parent
            Loader {
                id: yearLoader
                anchors.fill: parent
                active: false
                // Positioned once the Loader has given it its size.
                onLoaded: item.showMonth(page.selected.getFullYear(), page.selected.getMonth())
                sourceComponent: YearView {
                    onMonthPicked: (y, m, origin) => page.openMonth(y, m, origin)
                }
            }
        }
        ZoomLayer {
            zoomLevel: 1
            anchors.fill: parent
            MonthView {
                id: monthView
                anchors.fill: parent
                selected: page.selected
                onSelectRequested: (d) => page.selected = H.startOfDay(d)
                onDayOpened: (d, origin) => page.openDay(d, origin)
                onEventClicked: (occ, day) => page.openEvent(occ, day)
                onEventDeleteRequested: (occ, day) => page.requestDelete(occ)
                onEventLongPressed: (occ, day, src, x, y) => {
                    page.pendingOcc = occ
                    ctxMenu.popupFrom(src, x, y)
                }
            }
        }
        ZoomLayer {
            zoomLevel: 2
            anchors.fill: parent
            Loader {
                id: dayLoader
                anchors.fill: parent
                active: false
                onLoaded: item.resetScroll()
                sourceComponent: DayView {
                    selected: page.selected
                    onSelectRequested: (d) => page.selected = H.startOfDay(d)
                    onEventClicked: (occ, day) => page.openEvent(occ, day)
                    onEventLongPressed: (occ, day, src, x, y) => {
                        page.pendingOcc = occ
                        ctxMenu.popupFrom(src, x, y)
                    }
                }
            }
        }
    }

    // ---- toolbar
    Rectangle {
        id: toolbar
        objectName: "toolbar"
        y: parent.height - height
        width: parent.width
        height: page.toolbarHeight
        color: KitTheme.groupedBackground
        Rectangle {
            anchors.fill: parent
            color: KitTheme.chromeFill
        }
        Rectangle {
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        NavButton {
            objectName: "todayButton"
            tint: KitTheme.red
            x: KitTheme.spacing.s
            y: 2
            text: "Today"
            onClicked: page.goToday()
        }
        NavButton {
            objectName: "calendarsButton"
            tint: KitTheme.red
            x: parent.width - width - KitTheme.spacing.s
            y: 2
            text: "Calendars"
            iconName: "calendar"
            onClicked: calendarsSheet.present("medium")
        }
    }

    // ---- overlays
    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _editor() {
        editorLoader.active = true
        return editorLoader.item
    }
    Loader {
        id: editorLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: EventEditor {
            id: editor
            anchors.fill: parent
            onSaved: (uid) => {
                const e = CalendarStore.eventData(uid)
                if (e.start)
                    page.selected = H.startOfDay(e.start)
            }
            onDeleteRequested: editor.dismiss()
        }
    }
    CalendarsSheet {
        id: calendarsSheet
        anchors.fill: parent
    }
    ContextMenu {
        id: ctxMenu
        objectName: "contextMenu"
        anchors.fill: parent
        items: [{ text: "Edit", icon: "pencil" }, { text: "Delete", icon: "trash", destructive: true }]
        onTriggered: (i) => {
            if (!page.pendingOcc)
                return
            if (i === 0)
                _editor().openEdit(page.pendingOcc.uid)
            else
                page.requestDelete(page.pendingOcc)
        }
    }
    ActionSheet {
        id: recurringDelete
        objectName: "recurringDelete"
        anchors.fill: parent
        title: "This is a repeating event"
        actions: [{ text: "Delete This Event Only", destructive: true },
                  { text: "Delete This and Future Events", destructive: true },
                  { text: "Delete All Events", destructive: true }]
        onTriggered: (i) => {
            const occ = page.pendingOcc
            if (!occ)
                return
            KitHaptics.notification(KitHaptics.Warning)
            if (i === 0) CalendarStore.deleteOccurrence(occ.uid, occ.start)
            else if (i === 1) CalendarStore.deleteFrom(occ.uid, occ.start)
            else CalendarStore.deleteEvent(occ.uid)
        }
    }
}
