.pragma library

function pad2(n) {
    return (n < 10 ? "0" : "") + n
}

// 24 h: "07:05"; 12 h: "7:05" + suffix "AM".
function clockText(hour, minute, use24h) {
    if (use24h)
        return { text: pad2(hour) + ":" + pad2(minute), suffix: "" }
    const h12 = hour % 12 === 0 ? 12 : hour % 12
    return { text: h12 + ":" + pad2(minute), suffix: hour < 12 ? "AM" : "PM" }
}

// "1 h 05 min", "7 min", "42 s" for a countdown label.
function spokenDuration(totalSec) {
    const s = Math.max(0, Math.round(totalSec))
    const h = Math.floor(s / 3600)
    const m = Math.floor((s % 3600) / 60)
    const r = s % 60
    if (h > 0)
        return h + " h " + (m < 10 ? "0" : "") + m + " min"
    if (m > 0)
        return m + " min" + (r > 0 ? " " + r + " s" : "")
    return r + " s"
}

// Countdown display: "1:05:09", "4:59", "0:07": no leading zero on the first field (rounds up
// so it reads 0:01 until it is really done).
function countdown(ms) {
    const s = Math.max(0, Math.ceil(ms / 1000))
    const h = Math.floor(s / 3600)
    const m = Math.floor((s % 3600) / 60)
    const r = s % 60
    return (h > 0 ? h + ":" + pad2(m) : String(m)) + ":" + pad2(r)
}

// Stopwatch display: "00:07.43", "1:02:03.50".
function stopwatch(ms) {
    const t = Math.max(0, Math.floor(ms / 10))
    const cs = t % 100
    const s = Math.floor(t / 100) % 60
    const m = Math.floor(t / 6000) % 60
    const h = Math.floor(t / 360000)
    return (h > 0 ? h + ":" : "") + pad2(m) + ":" + pad2(s) + "." + pad2(cs)
}

// "in 7 h 36 min" style text until a future instant.
function until(ms) {
    const mins = Math.max(1, Math.ceil(ms / 60000))
    const d = Math.floor(mins / 1440)
    const h = Math.floor((mins % 1440) / 60)
    const m = mins % 60
    const parts = []
    if (d > 0)
        parts.push(d + (d === 1 ? " day" : " days"))
    if (h > 0)
        parts.push(h + " h")
    if (m > 0 && d === 0)
        parts.push(m + " min")
    return parts.join(" ")
}

function offsetText(deltaMinutes) {
    if (deltaMinutes === 0)
        return "Same time"
    const a = Math.abs(deltaMinutes)
    const h = Math.floor(a / 60)
    const m = a % 60
    const body = m === 0 ? h + " h" : h + " h " + m + " min"
    return (deltaMinutes > 0 ? "+" : "-") + body
}

function dayText(dayOffset) {
    return dayOffset === 0 ? "Today" : (dayOffset > 0 ? "Tomorrow" : "Yesterday")
}

var weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
var months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

// "Saturday, 14 March" for an instant seen from a zone with the given UTC offset.
function dateText(ms, offsetMinutes) {
    const d = new Date(ms + offsetMinutes * 60000)
    return weekdays[d.getUTCDay()] + ", " + d.getUTCDate() + " " + months[d.getUTCMonth()]
}

var dayNames =["", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
var dayLetters = ["", "M", "T", "W", "T", "F", "S", "S"]
