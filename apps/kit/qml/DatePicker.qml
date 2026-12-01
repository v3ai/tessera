// DatePicker - dates, times and countdown durations.
//
//   DatePicker { mode: "date"; style: "wheels"; date: model.birthday
//                onCommitted: (d) => model.birthday = d }
//   DatePicker { mode: "dateAndTime"; style: "compact"; minuteInterval: 5 }   // pills + popover
//   DatePicker { mode: "date"; style: "inline" }                              // month calendar
//   DatePicker { mode: "countdown"; countdownDuration: 90 * 60 }               // hours + min
//
// mode: "date" | "time" | "dateAndTime" | "countdown".
// style: "wheels" (216 pt drums), "inline" (calendar; for time a pill that reveals wheels in
// place), "compact" (pills that open the editor in an anchored popover), "automatic" (compact
// for date / dateAndTime, wheels for time and countdown).
// Wheel column order follows the locale's short date format (day first in many locales); 12 or
// 24 hour from the locale unless `use24h` is set. `minuteInterval` must divide 60 (1-30), else 1.
// Dates outside minimumDate / maximumDate are dimmed on the wheels and in the calendar and the
// value is clamped. edited(date) fires live, committed(date) when the person finishes (wheels
// settle, a day is tapped, the popover closes). countdownDuration is in seconds (minimum 60).
import QtQuick
import QtQuick.Window

Item {
    id: root
    property string mode: "date"
    property string style: "automatic"
    property var date: new Date()
    property var minimumDate: null
    property var maximumDate: null
    property int minuteInterval: 1
    property var locale: Qt.locale()
    property bool use24h: !/a/i.test(locale.timeFormat(Locale.ShortFormat))
    property var today: new Date()
    property int countdownDuration: 3600
    signal edited(var date)
    signal committed(var date)

    readonly property string effectiveStyle: style !== "automatic" ? style
        : (mode === "date" || mode === "dateAndTime") ? "compact" : "wheels"
    readonly property int interval: [1, 2, 3, 4, 5, 6, 10, 12, 15, 20, 30].indexOf(minuteInterval) >= 0 ? minuteInterval : 1
    // Wheel columns in display order: "month", "day", "year", "date", "hour", "minute", "ampm".
    readonly property var columnKinds: {
        if (mode === "countdown")
            return ["hour", "minute"]
        const time = use24h ? ["hour", "minute"] : ["hour", "minute", "ampm"]
        if (mode === "time")
            return time
        if (mode === "dateAndTime")
            return ["date"].concat(time)
        return _dateOrder
    }
    readonly property Item wheels: wheelLoader.item
    readonly property bool editorOpen: _openPill !== ""
    readonly property alias popover: editor             // the compact editor (Popover)

    implicitWidth: effectiveStyle === "compact" ? pills.implicitWidth : 360
    implicitHeight: effectiveStyle === "wheels" ? 216
                  : effectiveStyle === "compact" ? 34
                  : mode === "time" ? inlineTime.height
                  : calendar.implicitHeight + (mode === "dateAndTime" ? 45 : 0)

    // ---------------------------------------------------------------- value helpers
    readonly property var _dateOrder: {
        const f = locale.dateFormat(Locale.ShortFormat)
        const pos = [["day", f.search(/d/)], ["month", f.search(/M/)], ["year", f.search(/y/)]]
        for (const p of pos)
            if (p[1] < 0)
                p[1] = 99
        pos.sort((a, b) => a[1] - b[1])
        return pos.map((p) => p[0])
    }
    readonly property int _firstYear: minimumDate ? minimumDate.getFullYear() : 1900
    readonly property int _lastYear: maximumDate ? maximumDate.getFullYear() : 2100
    // dateAndTime: the "date" column counts days from this base
    readonly property var _dayBase: {
        const b = minimumDate ? minimumDate : new Date(today.getFullYear() - 5, 0, 1)
        return new Date(b.getFullYear(), b.getMonth(), b.getDate())
    }
    readonly property int _dayCount: {
        const end = maximumDate ? maximumDate : new Date(today.getFullYear() + 5, 11, 31)
        return Math.max(1, Math.round((new Date(end.getFullYear(), end.getMonth(), end.getDate()) - _dayBase) / 86400000) + 1)
    }
    function _daysIn(y, m) { return new Date(y, m + 1, 0).getDate() }
    function _clamp(d) {
        let t = d
        if (minimumDate && t < minimumDate)
            t = new Date(minimumDate)
        if (maximumDate && t > maximumDate)
            t = new Date(maximumDate)
        return t
    }
    function _dayIndex(d) {
        return Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - _dayBase) / 86400000)
    }
    function _sameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
    }
    function _two(n) { return String(n).padStart(2, "0") }
    function formatTime(d) {
        return use24h ? _two(d.getHours()) + ":" + _two(d.getMinutes())
                      : ((d.getHours() + 11) % 12 + 1) + ":" + _two(d.getMinutes()) + " "
                        + (d.getHours() < 12 ? locale.amText : locale.pmText)
    }
    function formatDate(d) {
        const dayFirst = _dateOrder[0] === "day"
        return d.toLocaleDateString(locale, dayFirst ? "d MMM yyyy" : "MMM d, yyyy")
    }

    // Countdown keeps its own value; at least one minute.
    onCountdownDurationChanged: if (mode === "countdown" && countdownDuration < 60) countdownDuration = 60
    // Out-of-range dates are clamped.
    property bool _internal: false
    onDateChanged: {
        const c = _clamp(date)
        if (c.getTime() !== date.getTime()) {
            date = c
            return
        }
        if (!_internal)
            _syncWheels(true)
    }
    onMinimumDateChanged: date = _clamp(date)
    onMaximumDateChanged: date = _clamp(date)
    function _set(d, commit) {
        _internal = true
        date = _clamp(d)
        _internal = false
        edited(date)
        if (commit)
            committed(date)
    }

    // ---------------------------------------------------------------- wheels
    function _columnFor(kind) {
        const d = date
        switch (kind) {
        case "month":
            return { kind: kind, count: 12, wrap: true, index: d.getMonth(),
                     labelAt: (i) => locale.standaloneMonthName(i, Locale.LongFormat) }
        case "day":
            return { kind: kind, count: _daysIn(d.getFullYear(), d.getMonth()), wrap: true, index: d.getDate() - 1,
                     labelAt: (i) => String(i + 1) }
        case "year":
            return { kind: kind, count: _lastYear - _firstYear + 1, index: d.getFullYear() - _firstYear,
                     labelAt: (i) => String(_firstYear + i) }
        case "date":
            return { kind: kind, count: _dayCount, index: _dayIndex(d), alignment: "right",
                     labelAt: (i) => {
                         const x = new Date(_dayBase.getFullYear(), _dayBase.getMonth(), _dayBase.getDate() + i)
                         return _sameDay(x, today) ? "Today"
                              : x.toLocaleDateString(locale, _dateOrder[0] === "day" ? "ddd d MMM" : "ddd MMM d")
                     } }
        case "hour":
            if (mode === "countdown")
                return { kind: kind, count: 24, index: Math.floor(countdownDuration / 3600), unit: "hours",
                         alignment: "right", labelAt: (i) => String(i) }
            if (use24h)
                return { kind: kind, count: 24, wrap: true, index: d.getHours(), alignment: "right",
                         labelAt: (i) => _two(i) }
            return { kind: kind, count: 12, wrap: true, index: d.getHours() % 12, alignment: "right",
                     labelAt: (i) => String(i === 0 ? 12 : i) }
        case "minute": {
            const n = 60 / interval
            const m = mode === "countdown" ? Math.floor(countdownDuration % 3600 / 60) : d.getMinutes()
            return { kind: kind, count: n, wrap: true, index: Math.round(m / interval) % n,
                     alignment: mode === "countdown" ? "right" : "left",
                     unit: mode === "countdown" ? "min" : undefined, labelAt: (i) => _two(i * interval) }
        }
        case "ampm":
            return { kind: kind, model: [locale.amText, locale.pmText], index: d.getHours() < 12 ? 0 : 1 }
        }
        return { count: 0 }
    }
    // The day column's length follows the selected month (and year): rebuilt when they settle.
    property int _dayColumnKey: 0
    readonly property var _columns: {
        _dayColumnKey
        return columnKinds.map((k) => _columnFor(k))
    }
    function _index(kind) {
        const w = wheels
        const i = columnKinds.indexOf(kind)
        return w && i >= 0 ? w.currentIndexes[i] : -1
    }
    function _compose(kinds, indexes) {
        kinds = kinds || columnKinds
        indexes = indexes || wheels.currentIndexes
        const d = date
        let y = d.getFullYear(), mo = d.getMonth(), day = d.getDate(), h = d.getHours(), mi = d.getMinutes()
        for (let c = 0; c < kinds.length; ++c) {
            const k = kinds[c], i = indexes[c]
            if (k === "year") y = _firstYear + i
            else if (k === "month") mo = i
            else if (k === "day") day = i + 1
            else if (k === "date") {
                const x = new Date(_dayBase.getFullYear(), _dayBase.getMonth(), _dayBase.getDate() + i)
                y = x.getFullYear(); mo = x.getMonth(); day = x.getDate()
            } else if (k === "hour") h = use24h ? i : (i % 12) + (h >= 12 ? 12 : 0)
            else if (k === "minute") mi = i * interval
            else if (k === "ampm") h = (h % 12) + (i === 1 ? 12 : 0)
        }
        day = Math.min(day, _daysIn(y, mo))
        return new Date(y, mo, day, h, mi, 0)
    }
    function _syncWheels(animated) {
        const w = wheels
        if (!w || mode === "countdown")
            return
        for (let c = 0; c < columnKinds.length; ++c) {
            const col = _columnFor(columnKinds[c])
            if (col.count !== undefined && w.columnItem(c) && w.columnItem(c).count !== col.count)
                _dayColumnKey++
            w.setIndex(c, col.index, animated)
        }
    }
    function _enabled(c, i) {
        if (!minimumDate && !maximumDate)
            return true
        const k = columnKinds[c]
        const d = date
        let from, to
        if (k === "day") {
            from = new Date(d.getFullYear(), d.getMonth(), i + 1)
            to = new Date(d.getFullYear(), d.getMonth(), i + 1, 23, 59, 59)
        } else if (k === "month") {
            from = new Date(d.getFullYear(), i, 1)
            to = new Date(d.getFullYear(), i + 1, 0, 23, 59, 59)
        } else if (k === "year") {
            from = new Date(_firstYear + i, 0, 1)
            to = new Date(_firstYear + i, 11, 31, 23, 59, 59)
        } else {
            return true
        }
        return !(maximumDate && from > maximumDate) && !(minimumDate && to < minimumDate)
    }
    Component {
        id: wheelsComp
        KitWheelPicker {
            objectName: "dateWheels"
            columns: root._columns
            isEnabled: (c, i) => root._enabled(c, i)
            onMoved: (c, i) => {
                if (root.mode !== "countdown")
                    root.edited(root._compose())
            }
            onSettled: (c, i) => {
                if (root.mode === "countdown") {
                    const h = currentIndexes[0], m = currentIndexes[1] * root.interval
                    if (h === 0 && m === 0) {
                        setIndex(1, Math.ceil(1 / root.interval), true)     // never 0 h 0 min
                        root.countdownDuration = Math.max(60, Math.ceil(1 / root.interval) * root.interval * 60)
                    } else {
                        root.countdownDuration = h * 3600 + m * 60
                    }
                    root.committed(root.date)
                    return
                }
                const kind = root.columnKinds[c]
                const before = root.date
                let d = root._compose()
                const clamped = root._clamp(d)
                root._set(clamped, true)
                if (kind === "month" || kind === "year") {
                    if (root._daysIn(before.getFullYear(), before.getMonth()) !== root._daysIn(d.getFullYear(), d.getMonth()))
                        root._dayColumnKey++
                }
                if (clamped.getTime() !== d.getTime() || kind === "month" || kind === "year")
                    root._syncWheels(true)
            }
        }
    }
    Loader {
        id: wheelLoader
        active: root.effectiveStyle === "wheels"
        width: root.width
        height: 216
        sourceComponent: wheelsComp
    }

    // ---------------------------------------------------------------- inline calendar
    DateCalendar {
        id: calendar
        objectName: "dateCalendar"
        visible: root.effectiveStyle === "inline" && root.mode !== "time" && root.mode !== "countdown"
        width: root.width
        date: root.date
        minimumDate: root.minimumDate
        maximumDate: root.maximumDate
        locale: root.locale
        today: root.today
        onPicked: (d) => root._set(d, true)
    }
    Item {
        // dateAndTime inline: a "Time" row under the calendar
        visible: calendar.visible && root.mode === "dateAndTime"
        y: calendar.implicitHeight
        width: root.width
        height: 45
        Rectangle { x: 16; width: parent.width - 16; height: KitTheme.hairline; color: KitTheme.separator }
        KitText { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "Time"; font: KitTheme.body }
        Pill {
            id: inlineTimePill
            objectName: parent.visible ? "timePill" : ""
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: root.formatTime(root.date)
            open: root._openPill === "time"
            onTapped: root._openEditor("time", inlineTimePill)
        }
    }

    // inline time: a pill that reveals wheels in place
    property bool _timeExpanded: false
    Item {
        id: inlineTime
        visible: root.effectiveStyle === "inline" && root.mode === "time"
        width: root.width
        height: 34 + expand.value
        clip: true
        KitSpring { id: expand; preset: KitMotion.present }
        Pill {
            id: expandPill
            objectName: inlineTime.visible ? "timePill" : ""
            anchors.right: parent.right
            text: root.formatTime(root.date)
            open: root._timeExpanded
            onTapped: {
                root._timeExpanded = !root._timeExpanded
                expand.animateTo(root._timeExpanded ? 224 : 0, 0)
                if (root._timeExpanded)
                    root._reveal()
            }
        }
        TimeWheels {
            objectName: "inlineTimeWheels"
            y: 42
            width: parent.width
            visible: expand.value > 1
            commitOnSettle: true
        }
    }

    // Keep the expanded wheels on screen inside an enclosing list.
    function _reveal() {
        let f = root.parent
        while (f && !(f.contentY !== undefined && f.flick !== undefined))
            f = f.parent
        if (!f)
            return
        const bottom = inlineTime.mapToItem(f.contentItem, 0, 34 + 224 + 8).y
        const target = Math.max(f.contentY, bottom - f.height)
        if (target <= f.contentY + 0.5)
            return
        revealSpring.flick = f
        revealSpring.snapTo(f.contentY)
        revealSpring.animateTo(target, 0)
    }
    KitSpring {
        id: revealSpring
        property Item flick: null
        preset: KitMotion.present
        onValueChanged: if (flick && running) flick.contentY = value
    }

    // ---------------------------------------------------------------- compact pills + popover
    Row {
        id: pills
        visible: root.effectiveStyle === "compact"
        anchors.right: parent.right
        spacing: 8
        Pill {
            id: datePill
            objectName: pills.visible && visible ? "datePill" : ""
            visible: root.mode !== "time" && root.mode !== "countdown"
            text: root.formatDate(root.date)
            open: root._openPill === "date"
            onTapped: root._openEditor("date", datePill)
        }
        Pill {
            id: timePill
            objectName: pills.visible && visible ? "timePill" : ""
            visible: root.mode === "time" || root.mode === "dateAndTime"
            text: root.formatTime(root.date)
            open: root._openPill === "time"
            onTapped: root._openEditor("time", timePill)
        }
    }

    property string _openPill: ""
    function _openEditor(which, source) {
        _openPill = which
        // Inside an AppWindow the popover moves to the overlay layer itself; anywhere else it
        // covers the whole window so placement and outside taps work.
        editor._attach()
        if (editor.parent === root && root.Window.window) {
            editor.parent = root.Window.window.contentItem
            editor.anchors.fill = editor.parent
        }
        editor.open(source)
    }
    Popover {
        id: editor
        objectName: "datePopover"
        anchors.fill: parent
        preferredWidth: root._openPill === "time" ? 300 : Math.min((root.Window.width || 393) - 16, 360)
        onClosed: {
            if (root._openPill !== "") {
                root._openPill = ""
                root.committed(root.date)
            }
        }
        onDismissedOutside: {}
        Item {
            width: editor.cardWidth
            height: root._openPill === "time" ? 216 + 16 : popCalendar.implicitHeight + 8
            DateCalendar {
                id: popCalendar
                objectName: "popoverCalendar"
                visible: root._openPill === "date"
                y: 4
                width: parent.width
                date: root.date
                minimumDate: root.minimumDate
                maximumDate: root.maximumDate
                locale: root.locale
                today: root.today
                onPicked: (d) => root._set(d, false)
            }
            TimeWheels {
                objectName: "popoverTime"
                visible: root._openPill === "time"
                y: 8
                width: parent.width
            }
        }
    }
    // Hour / minute (/ AM-PM) wheels editing the time of `date` (inline time and the time popover).
    readonly property var _timeKinds: use24h ? ["hour", "minute"] : ["hour", "minute", "ampm"]
    component TimeWheels: KitWheelPicker {
        property bool commitOnSettle: false
        height: 216
        columns: root._timeKinds.map((k) => root._columnFor(k))
        onMoved: (c, i) => root.edited(root._compose(root._timeKinds, currentIndexes))
        onSettled: (c, i) => root._set(root._compose(root._timeKinds, currentIndexes), commitOnSettle)
    }

    component Pill: Rectangle {
        id: pill
        property string text
        property bool open: false
        signal tapped()
        implicitWidth: label.implicitWidth + 24
        width: implicitWidth
        height: 34
        radius: height / 2
        color: KitTheme.controlFill
        Accessible.role: Accessible.Button
        Accessible.name: text
        KitText {
            id: label
            anchors.centerIn: parent
            text: pill.text
            font: KitTheme.body
            color: pill.open ? KitTheme.label : KitTheme.accent
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: KitTheme.pressedFill
            opacity: tap.pressed && tap.containsMouse ? 1 : 0
        }
        MouseArea {
            id: tap
            anchors.fill: parent
            anchors.margins: -5          // 44 pt target
            onClicked: pill.tapped()
        }
    }
}
