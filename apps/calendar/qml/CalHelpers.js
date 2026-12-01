.pragma library
// Date helpers shared by the views. Dates are JS Date objects in local time; "day index" counts
// days since 1970-01-01 and "month index" months since January 1970 (list models use them).

var FIRST_YEAR = 1970
var LAST_YEAR = 2100
var MONTH_COUNT = (LAST_YEAR - FIRST_YEAR + 1) * 12
var EPOCH = new Date(1970, 0, 1)
var DAY_COUNT = Math.round((new Date(LAST_YEAR + 1, 0, 1) - EPOCH) / 86400000)

function startOfDay(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
function addDays(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
}
function dayIndex(d) { return Math.round((startOfDay(d) - EPOCH) / 86400000) }
function dateFromDayIndex(i) { return new Date(1970, 0, 1 + i) }
function monthIndex(y, m) { return (y - FIRST_YEAR) * 12 + m }
function monthIndexOf(d) { return monthIndex(d.getFullYear(), d.getMonth()) }
function yearOfMonthIndex(i) { return FIRST_YEAR + Math.floor(i / 12) }
function monthOfMonthIndex(i) { return ((i % 12) + 12) % 12 }
function daysInMonth(y, m) { return new Date(y, m + 1, 0).getDate() }

// Locale's first weekday as a JS day number (0 = Sunday).
function firstDow() { return Qt.locale().firstDayOfWeek % 7 }

// First cell of the six-row month grid.
function gridStart(y, m) {
    var first = new Date(y, m, 1)
    var lead = (first.getDay() - firstDow() + 7) % 7
    return new Date(y, m, 1 - lead)
}

function weekOffset() { return (4 - firstDow() + 7) % 7 }       // 1970-01-01 was a Thursday
function weekIndex(d) { return Math.floor((dayIndex(d) + weekOffset()) / 7) }
function weekStart(i) { return new Date(1970, 0, 1 + i * 7 - weekOffset()) }
function weekCount() { return Math.floor((DAY_COUNT + weekOffset()) / 7) + 1 }

function monthName(m, short) { return Qt.locale().monthName(m, short ? 1 : 0) }      // 1 = short, 0 = long
function dayLetter(dow) { return Qt.locale().dayName(dow, 2) }                       // narrow
function dayShort(dow) { return Qt.locale().dayName(dow, 1) }

function pad2(n) { return (n < 10 ? "0" : "") + n }
function timeText(d) { return Qt.formatTime(d, Qt.locale().timeFormat(1)) }
function hourText(h) {
    var f = Qt.locale().timeFormat(1)
    if (/ap/i.test(f))
        return h === 12 ? "Noon" : (h % 12 === 0 ? 12 : h % 12) + (h < 12 ? " AM" : " PM")
    return pad2(h) + ":00"
}
function longDate(d) { return Qt.locale().dayName(d.getDay(), 0) + ", " + d.getDate() + " " + monthName(d.getMonth(), false) }
function shortDate(d) { return dayShort(d.getDay()) + ", " + d.getDate() + " " + monthName(d.getMonth(), true) }
function compactDate(d) { return d.getDate() + " " + monthName(d.getMonth(), true) }
function fullDate(d) { return longDate(d) + " " + d.getFullYear() }

// "09:30 - 10:30", "all-day", "09:30 - Dec 2, 10:30" for the occurrence shown on `day`.
function rangeText(occ, day) {
    if (occ.allDay)
        return "all-day"
    var s = occ.start, e = occ.end
    var st = sameDay(s, day) ? timeText(s) : "00:00"
    var endsLater = !sameDay(addDays(e, -0), day) && e.getTime() > addDays(day, 1).getTime()
    var en = endsLater ? "24:00" : timeText(e)
    if (e.getTime() === s.getTime())
        return st
    return st + " – " + en
}

// Greedy column layout for overlapping timed events of one day.
// Input: occurrences sorted by start. Output: same objects wrapped as {occ, col, cols, top, bottom} in minutes.
function layoutDay(occs, day) {
    var dayStart = startOfDay(day).getTime()
    var dayEnd = addDays(day, 1).getTime()
    var items = []
    for (var i = 0; i < occs.length; ++i) {
        var o = occs[i]
        if (o.allDay)
            continue
        var s = Math.max(o.start.getTime(), dayStart)
        var e = Math.min(Math.max(o.end.getTime(), o.start.getTime() + 20 * 60000), dayEnd)
        items.push({ occ: o, top: (s - dayStart) / 60000, bottom: (e - dayStart) / 60000, col: 0, cols: 1 })
    }
    items.sort(function (a, b) { return a.top - b.top || b.bottom - a.bottom })
    var cluster = [], colEnds = [], clusterEnd = -1
    function closeCluster() {
        for (var k = 0; k < cluster.length; ++k)
            cluster[k].cols = colEnds.length
        cluster = []
        colEnds = []
    }
    for (var j = 0; j < items.length; ++j) {
        var it = items[j]
        if (it.top >= clusterEnd && cluster.length > 0) {
            closeCluster()
            clusterEnd = -1
        }
        var placed = false
        for (var c = 0; c < colEnds.length; ++c) {
            if (colEnds[c] <= it.top) {
                it.col = c
                colEnds[c] = it.bottom
                placed = true
                break
            }
        }
        if (!placed) {
            it.col = colEnds.length
            colEnds.push(it.bottom)
        }
        cluster.push(it)
        clusterEnd = Math.max(clusterEnd, it.bottom)
    }
    closeCluster()
    return items
}

var ALERTS = [
    { key: -1, text: "None" },
    { key: 0, text: "At time of event" },
    { key: 5, text: "5 minutes before" },
    { key: 10, text: "10 minutes before" },
    { key: 15, text: "15 minutes before" },
    { key: 30, text: "30 minutes before" },
    { key: 60, text: "1 hour before" },
    { key: 120, text: "2 hours before" },
    { key: 1440, text: "1 day before" },
    { key: 2880, text: "2 days before" },
    { key: 10080, text: "1 week before" }
]
// "yyyy-MM-dd" <-> local Date (no time-zone shift)
function isoDate(d) { return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate()) }
function fromIsoDate(s) {
    var p = String(s).split("-")
    return p.length === 3 ? new Date(+p[0], +p[1] - 1, +p[2]) : null
}
var REPEATS = [
    { key: "none", text: "Never" },
    { key: "daily", text: "Every day" },
    { key: "weekly", text: "Every week" },
    { key: "biweekly", text: "Every 2 weeks" },
    { key: "monthly", text: "Every month" },
    { key: "yearly", text: "Every year" }
]
function alertText(min) {
    for (var i = 0; i < ALERTS.length; ++i)
        if (ALERTS[i].key === min)
            return ALERTS[i].text
    return min < 0 ? "None" : min + " minutes before"
}
function repeatText(key) {
    for (var i = 0; i < REPEATS.length; ++i)
        if (REPEATS[i].key === key)
            return REPEATS[i].text
    return key === "custom" ? "Custom" : "Never"
}
