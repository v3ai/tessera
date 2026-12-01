.pragma library
// Small pure helpers shared by the pages (labels, URIs, date pieces).

var monthNames = ["January", "February", "March", "April", "May", "June", "July",
                  "August", "September", "October", "November", "December"]

// Labels are lower case on the card and in the edit form (spec 4.3): "mobile", "home", ...
function typeLabel(t) {
    if (!t) return "other"
    return String(t).toLowerCase()
}

function digitsOnly(n) { return String(n).replace(/[^+\d#*,;]/g, "") }
function phoneUri(n) { return "tel:" + digitsOnly(n) }
// Place the call at once (the Phone app's tel: handler, spec 2.6).
function callUri(n) { return "tel:" + digitsOnly(n) + "?call=1" }
function smsUri(n) { return "sms:" + digitsOnly(n) }
function mailUri(a) { return "mailto:" + String(a).trim() }

function formatAddress(a) {
    const line2 = [a.city, a.region, a.postcode].filter(function (s) { return s && s.length > 0 }).join(" ")
    return [a.street, line2, a.country].filter(function (s) { return s && s.length > 0 }).join("\n")
}

function daysIn(month, year) {
    if (month === 2)
        return (year > 0 && !(year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0))) ? 28 : 29
    return [4, 6, 9, 11].indexOf(month) >= 0 ? 30 : 31
}

function pad(n, w) { let s = String(n); while (s.length < w) s = "0" + s; return s }

// "1988-03-15" / "--03-15" -> { month, day, year (0 = none) } or null
function parseBirthday(b) {
    if (!b) return null
    const m = /^(?:(\d{4})|-)-(\d{2})-(\d{2})$/.exec(b)
    if (!m) return null
    return { year: m[1] ? parseInt(m[1], 10) : 0, month: parseInt(m[2], 10), day: parseInt(m[3], 10) }
}

function composeBirthday(month, day, year) {
    const d = Math.min(day, daysIn(month, year))
    return (year > 0 ? pad(year, 4) : "-") + "-" + pad(month, 2) + "-" + pad(d, 2)
}

// App-local glyphs (24 x 24 grid), drawn for this app.
var phonePath = "M6 3h3l1.5 4-2 1.5a10 10 0 0 0 6 6l1.5-2 4 1.5v3a2 2 0 0 1-2 2C10.5 19 5 13.5 5 5a2 2 0 0 1 1-2z"
var videoPath = "M3 7.5A1.5 1.5 0 0 1 4.5 6h9A1.5 1.5 0 0 1 15 7.5v9a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 3 16.5zM15 10.5l5.2-3.2a.5.5 0 0 1 .8.4v8.6a.5.5 0 0 1-.8.4L15 13.5z"
var chatPath = "M5 5h14a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-7l-4.5 3.5V17H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z"

// FN-only contacts have no given / family parts: split the last word off as the family name.
function splitName(fn) {
    const s = String(fn || "").trim()
    const i = s.lastIndexOf(" ")
    if (i <= 0) return { given: s, family: "" }
    return { given: s.substring(0, i), family: s.substring(i + 1) }
}
