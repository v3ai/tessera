// DateCalendar - the month calendar used by DatePicker (inline style and the compact popover).
//
//   DateCalendar { width: parent.width; date: model.due; onPicked: (d) => model.due = d }
//
// Header with "April 2025" (tap: month / year wheels in place of the grid, tap again to return)
// and previous / next chevrons; weekday initials from the locale's first weekday; 44 pt day rows
// (only as many weeks as the month needs, the height springs when it changes). Today is drawn in
// the accent colour, the selected day on a tinted circle (solid when it is today). A horizontal
// swipe on the grid pages months: the grid follows the finger with the neighbour month beside
// it, release pages past half the width or above 300 pt/s. Days outside minimumDate /
// maximumDate are dimmed and ignore taps. Tapping a day emits picked(date) (time of day kept).
// `month` (0-11) and `year` are the displayed page; they start at `date`'s.
import QtQuick

Item {
    id: root
    property var date: new Date()
    property var minimumDate: null
    property var maximumDate: null
    property var locale: Qt.locale()
    property var today: new Date()
    property int month: date.getMonth()
    property int year: date.getFullYear()
    readonly property bool wheelsOpen: _wheels
    readonly property real cellHeight: 44
    signal picked(var date)

    property bool _wheels: false
    implicitWidth: 360
    implicitHeight: header.height + weekdays.height + gridBox.height + 8
    Accessible.role: Accessible.Grouping
    Accessible.name: title.text

    function _sameDay(a, b) {
        return a && b && a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
    }
    function _dayStart(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
    function _inRange(d) {
        const t = _dayStart(d).getTime()
        if (minimumDate && t < _dayStart(minimumDate).getTime())
            return false
        if (maximumDate && t > _dayStart(maximumDate).getTime())
            return false
        return true
    }
    // JS getDay(): 0 = Sunday; Locale.firstDayOfWeek: Qt.Monday (1) .. Qt.Sunday (7)
    readonly property int _firstWeekday: locale.firstDayOfWeek % 7
    function _weeks(y, m) {
        const offset = (new Date(y, m, 1).getDay() - _firstWeekday + 7) % 7
        const days = new Date(y, m + 1, 0).getDate()
        return Math.ceil((offset + days) / 7)
    }
    function showMonth(y, m) {
        const d = new Date(y, m, 1)
        year = d.getFullYear()
        month = d.getMonth()
    }
    function page(delta) {
        if (pager.running)
            return
        pager.preset = KitMotion.present
        pager.animateTo(-delta * gridBox.width, 0)
    }
    function _pick(d) {
        const cur = root.date || new Date()
        const out = new Date(d.getFullYear(), d.getMonth(), d.getDate(), cur.getHours(), cur.getMinutes(), cur.getSeconds())
        KitHaptics.selection(root)
        root.picked(out)
    }

    // ---- header
    Item {
        id: header
        width: parent.width
        height: 44
        Item {
            id: titleButton
            objectName: "calendarTitle"
            x: 16
            width: titleRow.width
            height: parent.height
            Accessible.role: Accessible.Button
            Accessible.name: title.text
            Row {
                id: titleRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                KitText {
                    id: title
                    text: root.locale.standaloneMonthName(root.month, Locale.LongFormat) + " " + root.year
                    font: KitTheme.headline
                    color: root._wheels ? KitTheme.accent : KitTheme.label
                }
                KitIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-right"
                    size: 14
                    strokeWidth: 3
                    color: KitTheme.accent
                    rotation: root._wheels ? 90 : 0
                    Behavior on rotation { KitSpringBehavior { preset: KitMotion.segment } }
                }
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                onClicked: {
                    root._wheels = !root._wheels
                    if (root._wheels) {
                        monthYear.setIndex(0, root.month, false)
                        monthYear.setIndex(1, root.year - monthYear.firstYear, false)
                    }
                }
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            height: parent.height
            spacing: 8
            visible: !root._wheels
            Repeater {
                model: [-1, 1]
                delegate: Item {
                    required property int modelData
                    objectName: modelData < 0 ? "calendarPrev" : "calendarNext"
                    width: 44
                    height: 44
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData < 0 ? "Previous month" : "Next month"
                    KitIcon {
                        anchors.centerIn: parent
                        name: modelData < 0 ? "chevron-left" : "chevron-right"
                        size: 20
                        strokeWidth: 2.5
                        color: KitTheme.accent
                    }
                    MouseArea { anchors.fill: parent; onClicked: root.page(parent.modelData) }
                }
            }
        }
    }

    // ---- weekday initials
    Row {
        id: weekdays
        y: header.height
        x: 8
        width: parent.width - 16
        height: 20
        opacity: root._wheels ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: KitMotion.crossFade } }
        Repeater {
            model: 7
            delegate: KitText {
                required property int index
                width: weekdays.width / 7
                horizontalAlignment: Text.AlignHCenter
                text: root.locale.dayName((root._firstWeekday + index) % 7, Locale.ShortFormat).toUpperCase()
                font.family: KitTheme.fontFamily
                font.pixelSize: Math.round(13 * KitTheme.textScale)
                font.weight: Font.DemiBold
                color: KitTheme.tertiaryLabel
            }
        }
    }

    // ---- day grid (three months side by side while paging)
    Item {
        id: gridBox
        objectName: "calendarGrid"
        y: weekdays.y + weekdays.height + 4
        x: 8
        width: parent.width - 16
        readonly property real target: root._weeks(root.year, root.month) * root.cellHeight
        height: heightSpring.value
        clip: true
        Component.onCompleted: heightSpring.snapTo(target)
        onTargetChanged: { heightSpring.preset = KitMotion.present; heightSpring.animateTo(target, 0) }
        KitSpring { id: heightSpring }
        opacity: root._wheels ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.crossFade } }

        KitSpring {
            id: pager
            onSettled: {
                const w = gridBox.width
                if (Math.abs(value) >= w - 0.5) {
                    const delta = value < 0 ? 1 : -1
                    root.showMonth(root.year, root.month + delta)
                    pager.snapTo(0)
                }
            }
        }
        Item {
            x: pager.value
            width: parent.width
            height: parent.height
            MonthGrid { x: -gridBox.width; offsetMonths: -1 }
            MonthGrid { x: 0; offsetMonths: 0; current: true }
            MonthGrid { x: gridBox.width; offsetMonths: 1 }
        }

        MouseArea {
            id: swipe
            anchors.fill: parent
            property real pressX
            property real pressY
            property bool horizontal: false
            property bool decided: false
            property var samples: []
            onPressed: (m) => {
                pressX = m.x
                pressY = m.y
                decided = false
                horizontal = false
                samples = [{ t: Date.now(), x: m.x }]
            }
            onPositionChanged: (m) => {
                const dx = m.x - pressX, dy = m.y - pressY
                if (!decided && Math.max(Math.abs(dx), Math.abs(dy)) > KitTheme.hysteresis) {
                    decided = true
                    horizontal = Math.abs(dx) > Math.abs(dy)
                    preventStealing = horizontal
                    if (horizontal)
                        pager.stop()
                }
                if (!horizontal)
                    return
                pager.snapTo(dx)
                const now = Date.now()
                samples.push({ t: now, x: m.x })
                while (samples.length > 2 && now - samples[0].t > 100)
                    samples.shift()
            }
            onReleased: (m) => {
                preventStealing = false
                if (!decided) {
                    const cell = gridBox.cellAt(m.x, m.y)
                    if (cell && cell.selectable)
                        root._pick(cell.day)
                    return
                }
                if (!horizontal)
                    return
                const a = samples[0], b = samples[samples.length - 1]
                const v = b.t > a.t && Date.now() - b.t < 80 ? (b.x - a.x) * 1000 / (b.t - a.t) : 0
                const w = gridBox.width
                const projected = KitMotion.project(pager.value, v, KitMotion.decelerationNormal)
                let target = 0
                if (projected < -w / 2 || v < -300)
                    target = -w
                else if (projected > w / 2 || v > 300)
                    target = w
                pager.preset = KitMotion.sheetRelease
                pager.animateTo(target, v)
            }
            onCanceled: { preventStealing = false; pager.preset = KitMotion.present; pager.animateTo(0, 0) }
        }
        function cellAt(x, y) {
            const g = currentGrid.grid
            const col = Math.floor(x / (gridBox.width / 7))
            const row = Math.floor(y / root.cellHeight)
            const i = row * 7 + col
            const day = i - g.offset + 1
            if (day < 1 || day > g.days)
                return null
            const d = new Date(g.y, g.m, day)
            return { day: d, selectable: root._inRange(d) }
        }
        QtObject {
            id: currentGrid
            readonly property var grid: {
                const d = new Date(root.year, root.month, 1)
                return { y: d.getFullYear(), m: d.getMonth(), days: new Date(root.year, root.month + 1, 0).getDate(),
                         offset: (d.getDay() - root._firstWeekday + 7) % 7 }
            }
        }
    }

    // ---- month / year wheels (tap the title)
    KitWheelPicker {
        id: monthYear
        objectName: "calendarWheels"
        y: weekdays.y
        x: 8
        width: parent.width - 16
        height: Math.max(216, gridBox.height + weekdays.height)
        opacity: root._wheels ? 1 : 0
        visible: opacity > 0.01
        enabled: root._wheels
        Behavior on opacity { NumberAnimation { duration: KitMotion.crossFade } }
        readonly property int firstYear: root.minimumDate ? root.minimumDate.getFullYear() : 1900
        readonly property int lastYear: root.maximumDate ? root.maximumDate.getFullYear() : 2100
        columns: [
            { count: 12, wrap: true, labelAt: (i) => root.locale.standaloneMonthName(i, Locale.LongFormat), index: root.month },
            { count: lastYear - firstYear + 1, labelAt: (i) => String(firstYear + i), index: root.year - firstYear }
        ]
        onSettled: (c, i) => {
            if (c === 0)
                root.showMonth(root.year, i)
            else
                root.showMonth(firstYear + i, root.month)
        }
    }

    component MonthGrid: Item {
        id: mg
        property int offsetMonths: 0
        property bool current: false
        readonly property var first: new Date(root.year, root.month + offsetMonths, 1)
        readonly property int gy: first.getFullYear()
        readonly property int gm: first.getMonth()
        readonly property int offset: (first.getDay() - root._firstWeekday + 7) % 7
        readonly property int days: new Date(gy, gm + 1, 0).getDate()
        width: gridBox.width
        height: 6 * root.cellHeight
        Repeater {
            model: 42
            delegate: Item {
                id: cell
                required property int index
                readonly property int day: index - mg.offset + 1
                readonly property bool exists: day >= 1 && day <= mg.days
                readonly property var when: new Date(mg.gy, mg.gm, Math.max(1, day))
                readonly property bool selected: exists && root._sameDay(when, root.date)
                readonly property bool isToday: exists && root._sameDay(when, root.today)
                readonly property bool selectable: exists && root._inRange(when)
                objectName: mg.current && exists ? "day" + day : ""
                visible: exists
                x: (index % 7) * (gridBox.width / 7)
                y: Math.floor(index / 7) * root.cellHeight
                width: gridBox.width / 7
                height: root.cellHeight
                Accessible.role: Accessible.Button
                Accessible.name: root.locale.toString(when, Locale.LongFormat)
                Accessible.selected: selected
                Rectangle {
                    anchors.centerIn: parent
                    width: 40
                    height: 40
                    radius: 20
                    color: cell.isToday ? KitTheme.accent
                         : Qt.rgba(KitTheme.accent.r, KitTheme.accent.g, KitTheme.accent.b, KitTheme.dark ? 0.25 : 0.12)
                    scale: cell.selected ? 1 : 0.6
                    opacity: cell.selected ? 1 : 0
                    Behavior on scale { KitSpringBehavior { preset: KitMotion.popIn } }
                    Behavior on opacity { NumberAnimation { duration: KitMotion.crossFade } }
                }
                KitText {
                    anchors.centerIn: parent
                    text: cell.exists ? String(cell.day) : ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: Math.round((cell.selected ? 24 : 20) * KitTheme.textScale)
                    font.weight: cell.selected ? Font.DemiBold : Font.Normal
                    font.features: { "tnum": 1 }
                    color: !cell.selectable ? KitTheme.tertiaryLabel
                         : cell.selected && cell.isToday ? KitTheme.accentForeground
                         : (cell.selected || cell.isToday) ? KitTheme.accent : KitTheme.label
                }
            }
        }
    }
}
