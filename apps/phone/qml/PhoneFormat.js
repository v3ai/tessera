.pragma library
// Text helpers: number display, call times and durations, the letters under the keypad digits.

var letters = { "1": "", "2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO",
                "7": "PQRS", "8": "TUV", "9": "WXYZ", "0": "", "*": "", "#": "" }

function pad(n) { return n < 10 ? "0" + n : String(n) }

// 75 -> "1:15", 3725 -> "1:02:05"
function clock(seconds) {
    const s = Math.max(0, Math.floor(seconds))
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
    return h > 0 ? h + ":" + pad(m) + ":" + pad(r) : m + ":" + pad(r)
}

// The call timer: 75 -> "01:15", 3725 -> "1:02:05"
function timer(seconds) {
    const s = Math.max(0, Math.floor(seconds))
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
    return h > 0 ? h + ":" + pad(m) + ":" + pad(r) : pad(m) + ":" + pad(r)
}

// 75 -> "1 min 15 s"
function spoken(seconds) {
    const s = Math.max(0, Math.floor(seconds))
    if (s < 60)
        return s + " s"
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
    return (h > 0 ? h + " h " : "") + m + " min" + (h === 0 && r > 0 ? " " + r + " s" : "")
}

// Contact card durations: 34 -> "34 seconds", 61 -> "1 minute", 150 -> "2 minutes", 3700 -> "1 hour 1 minute"
function duration(seconds) {
    const s = Math.max(0, Math.floor(seconds))
    if (s < 60)
        return s + (s === 1 ? " second" : " seconds")
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
    const mins = m + (m === 1 ? " minute" : " minutes")
    if (h === 0)
        return mins
    return h + (h === 1 ? " hour" : " hours") + (m > 0 ? " " + mins : "")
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

// Day header of the "Recent calls" group: "Today", "Yesterday", weekday, date.
function day(ms, now, locale) {
    const t = new Date(ms)
    const days = Math.round((startOfDay(now) - startOfDay(t)) / 86400000)
    if (days <= 0)
        return "Today"
    if (days === 1)
        return "Yesterday"
    if (days < 7)
        return t.toLocaleDateString(locale, "dddd")
    return t.toLocaleDateString(locale, locale.dateFormat(1))
}

function time(ms, locale) {
    return new Date(ms).toLocaleTimeString(locale, locale.timeFormat(1))
}

// What a logged call was: "Outgoing Call", "Incoming Call", "Missed Call", "Canceled Call".
function kind(call) {
    if (call.direction === "missed")
        return "Missed Call"
    if (call.direction === "out")
        return call.duration > 0 ? "Outgoing Call" : "Canceled Call"
    return "Incoming Call"
}

// Full line: "Today, 09:41" etc.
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

// ---- numbers

// Length of the country code at the start of the digits after "+" (ITU zones, simplified).
function countryCodeLength(d) {
    if (d.length === 0)
        return 0
    if (d[0] === "1" || d[0] === "7")
        return 1
    const two = ["20", "27", "30", "31", "32", "33", "34", "36", "39", "40", "41", "43", "44", "45",
                 "46", "47", "48", "49", "51", "52", "53", "54", "55", "56", "57", "58", "60", "61",
                 "62", "63", "64", "65", "66", "81", "82", "84", "86", "90", "91", "92", "93", "94",
                 "95", "98"]
    return two.indexOf(d.slice(0, 2)) >= 0 ? 2 : 3
}

// Groups of digits without a country code: 7 -> 3-4, 8 -> 4-4, 9 -> 3-3-3, 10 -> 3-3-4, 11 -> 3-4-4.
function groupDigits(d) {
    const n = d.length
    const cut = (sizes) => {
        const out = []
        let i = 0
        for (const s of sizes) {
            out.push(d.slice(i, i + s))
            i += s
        }
        return out.join(" ")
    }
    if (n <= 4)
        return d
    if (n <= 6)
        return cut([3, n - 3])
    if (n === 7)
        return cut([3, 4])
    if (n === 8)
        return cut([4, 4])
    if (n === 9)
        return cut([3, 3, 3])
    if (n === 10)
        return cut([3, 3, 4])
    if (n === 11)
        return cut([3, 4, 4])
    return d
}

// Display form of a typed or received number: "5550100" -> "555 0100", "+15550100" -> "+1 555 0100".
// Anything that is not plain digits (spaces, *, #, pauses) is shown exactly as it is.
function formatNumber(s) {
    if (!s || /[^0-9+]/.test(s) || s.lastIndexOf("+") > 0)
        return s || ""
    if (s[0] !== "+")
        return groupDigits(s)
    const d = s.slice(1)
    const cc = countryCodeLength(d)
    if (d.length <= cc)
        return s
    return "+" + d.slice(0, cc) + " " + groupDigits(d.slice(cc))
}

// What the keypad accepts from the clipboard: 0-9 * # + , ;
function pasteFilter(s) {
    return (s || "").replace(/[^0-9*#+,;]/g, "")
}

// "*#06#", "*100#": not a voice call.
function isServiceCode(s) {
    const d = (s || "").replace(/[^0-9*#+]/g, "")
    return d.length > 1 && (d[0] === "*" || d[0] === "#") && d[d.length - 1] === "#"
}

var emergencyNumbers = ["112", "911", "999", "000", "110", "119", "118"]
function isEmergency(s) { return emergencyNumbers.indexOf((s || "").replace(/[^0-9]/g, "")) >= 0 }

function digits(s) { return (s || "").replace(/[^0-9]/g, "") }

// Initials for an avatar: given + family (1-2 letters), else the first letter of the name.
function initials(given, family, name) {
    const g = (given || "").trim(), f = (family || "").trim()
    if (g !== "" || f !== "")
        return ((g !== "" ? g.charAt(0) : "") + (f !== "" ? f.charAt(0) : "")).toUpperCase()
    const parts = (name || "").trim().split(/\s+/).filter(p => p.length > 0 && p.charAt(0).toUpperCase() !== p.charAt(0).toLowerCase())
    if (parts.length === 0)
        return ""
    if (parts.length === 1)
        return parts[0].charAt(0).toUpperCase()
    return (parts[0].charAt(0) + parts[parts.length - 1].charAt(0)).toUpperCase()
}
