.pragma library

// Small date helpers shared by the pickers. Dates are local; ISO strings have no zone
// ("yyyy-MM-ddTHH:mm:ss"), the same shape ReminderStore stores.

function pad(n) { return n < 10 ? "0" + n : "" + n }

function toIso(d) {
    return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate())
        + "T" + pad(d.getHours()) + ":" + pad(d.getMinutes()) + ":00"
}

function fromIso(s) {
    if (!s)
        return null
    var m = /^(\d+)-(\d+)-(\d+)T(\d+):(\d+)/.exec(s)
    return m ? new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]) : null
}

function startOfDay(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }

function addDays(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }

function sameDay(a, b) {
    return !!a && !!b && a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
}

// 42 days (6 weeks) covering the month; the week starts on firstDow (0 = Sunday).
function monthGrid(year, month, firstDow) {
    var first = new Date(year, month, 1)
    var offset = (first.getDay() - firstDow + 7) % 7
    var out = []
    for (var i = 0; i < 42; ++i)
        out.push(new Date(year, month, 1 - offset + i))
    return out
}

function clock(hour, minute, ampm) {
    if (!ampm)
        return pad(hour) + ":" + pad(minute)
    var h = hour % 12
    return (h === 0 ? 12 : h) + ":" + pad(minute) + " " + (hour < 12 ? "AM" : "PM")
}

// The glyphs the Kit has no icon for (24 x 24 grid, stroke paths).
var flagPath = "M6 21V4M6 5h11l-2.5 4 2.5 4H6"
var listIcons = ["list", "home", "star", "heart", "bell", "folder", "person", "calendar",
                 "globe", "camera", "mail", "tray", "moon", "sun", "wifi", "clock"]
var listColors = ["blue", "green", "red", "orange", "yellow", "teal", "indigo", "purple", "pink", "gray"]
