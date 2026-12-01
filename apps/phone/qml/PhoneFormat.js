.pragma library
// Text helpers: relative call times, durations, the letters under the keypad digits.

var letters = { "1": "", "2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO",
                "7": "PQRS", "8": "TUV", "9": "WXYZ", "0": "", "*": "", "#": "" }

function pad(n) { return n < 10 ? "0" + n : String(n) }

// 75 -> "1:15", 3725 -> "1:02:05"
function clock(seconds) {
    const s = Math.max(0, Math.floor(seconds))
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
    return h > 0 ? h + ":" + pad(m) + ":" + pad(r) : m + ":" + pad(r)
}

// 75 -> "1 min 15 s"
function spoken(seconds) {
    const s = Math.max(0, Math.floor(seconds))
    if (s < 60)
        return s + " s"
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
    return (h > 0 ? h + " h " : "") + m + " min" + (h === 0 && r > 0 ? " " + r + " s" : "")
}

function startOfDay(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime() }

// Today: the time; yesterday: "Yesterday"; this week: the weekday; older: the short date.
function when(ms, now, locale) {
    const t = new Date(ms)
    const days = Math.round((startOfDay(now) - startOfDay(t)) / 86400000)
    if (days <= 0)
        return t.toLocaleTimeString(locale, locale.timeFormat(1))
    if (days === 1)
        return "Yesterday"
    if (days < 7)
        return t.toLocaleDateString(locale, "dddd")
    return t.toLocaleDateString(locale, locale.dateFormat(1))
}

// Full line for the detail page: "Today, 09:41" etc.
function whenLong(ms, now, locale) {
    const t = new Date(ms)
    const days = Math.round((startOfDay(now) - startOfDay(t)) / 86400000)
    const time = t.toLocaleTimeString(locale, locale.timeFormat(1))
    if (days <= 0)
        return "Today, " + time
    if (days === 1)
        return "Yesterday, " + time
    return t.toLocaleDateString(locale, "ddd d MMM") + ", " + time
}

function capitalize(s) { return s.length ? s.charAt(0).toUpperCase() + s.slice(1) : s }
