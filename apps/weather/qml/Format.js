.pragma library
// Formatting and small derived values for the Weather UI. Everything here is pure.
//
// Times are "local wall clock milliseconds" (see weatherparser.h): format them with the getUTC*
// accessors and they read as the place's own clock.

var DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

function bad(v) { return v === undefined || v === null || isNaN(v) }

function pad(n) { return n < 10 ? "0" + n : "" + n }

function toF(c) { return c * 9 / 5 + 32 }

// "21°" - the value rounded, no unit letter (the degree sign is the unit everywhere).
function temp(c, imperial) {
    if (c === undefined || c === null || isNaN(c))
        return "--°"
    var v = Math.round(imperial ? toF(c) : c)
    if (v === 0)
        v = 0           // never "-0"
    return v + "°"
}

function speedValue(kmh, imperial) { return bad(kmh) ? 0 : Math.round(imperial ? kmh * 0.621371 : kmh) }
function speedUnit(imperial) { return imperial ? "mph" : "km/h" }
function speed(kmh, imperial) { return speedValue(kmh, imperial) + " " + speedUnit(imperial) }

function precip(mm, imperial) {
    if (bad(mm))
        return "--"
    if (imperial) {
        var inch = mm / 25.4
        return (inch < 0.01 && inch > 0 ? "<0.01" : inch.toFixed(2)) + " in"
    }
    return (mm < 0.1 && mm > 0 ? "<0.1" : (mm >= 10 ? Math.round(mm).toString() : mm.toFixed(1))) + " mm"
}

function distance(km, imperial) {
    if (bad(km))
        return "--"
    var v = imperial ? km * 0.621371 : km
    return (v >= 10 ? Math.round(v).toString() : v.toFixed(1)) + (imperial ? " mi" : " km")
}

function pressure(hpa, imperial) {
    if (bad(hpa))
        return "--"
    return imperial ? (hpa * 0.02953).toFixed(2) + " inHg" : Math.round(hpa) + " hPa"
}
function pressureValue(hpa, imperial) {
    if (bad(hpa))
        return "--"
    return imperial ? (hpa * 0.02953).toFixed(2) : String(Math.round(hpa))
}
function pressureUnit(imperial) { return imperial ? "inHg" : "hPa" }

function hhmm(ms) {
    var d = new Date(ms)
    return pad(d.getUTCHours()) + ":" + pad(d.getUTCMinutes())
}

function hourLabel(ms) { return pad(new Date(ms).getUTCHours()) }

function dayName(ms, todayMs) {
    if (todayMs !== undefined && Math.floor(ms / 86400000) === Math.floor(todayMs / 86400000))
        return "Today"
    return DAYS[new Date(ms).getUTCDay()].substring(0, 3)
}

function dayLong(ms) { return DAYS[new Date(ms).getUTCDay()] }

// The place's clock now: the observation time moved on by the time since it was fetched.
function localNow(fc, nowMs) {
    if (!fc)
        return 0
    var elapsed = fc.fetchedAt > 0 ? Math.max(0, nowMs - fc.fetchedAt) : 0
    return fc.nowLocal + elapsed
}

function ago(ms) {
    var s = Math.max(0, Math.round(ms / 1000))
    if (s < 60)
        return "just now"
    var m = Math.round(s / 60)
    if (m < 60)
        return m + (m === 1 ? " minute ago" : " minutes ago")
    var h = Math.round(m / 60)
    if (h < 48)
        return h + (h === 1 ? " hour ago" : " hours ago")
    return Math.round(h / 24) + " days ago"
}

// Dew point (Magnus formula), degrees C.
function dewPoint(tempC, humidity) {
    if (bad(tempC) || bad(humidity))
        return NaN
    var a = 17.62, b = 243.12
    var g = Math.log(Math.max(humidity, 1) / 100) + a * tempC / (b + tempC)
    return b * g / (a - g)
}

function uvLabel(uv) {
    if (uv < 3) return "Low"
    if (uv < 6) return "Moderate"
    if (uv < 8) return "High"
    if (uv < 11) return "Very high"
    return "Extreme"
}

function visibilityLabel(km) {
    if (km >= 10) return "Clear view"
    if (km >= 4) return "Slightly hazy"
    if (km >= 1) return "Hazy"
    return "Poor visibility"
}

function pressureLabel(hpa) {
    if (hpa < 1005) return "Low"
    if (hpa > 1022) return "High"
    return "Normal"
}

function feelsText(c) {
    var d = c.feels - c.temp
    if (d <= -2) return "It feels colder than the air temperature."
    if (d >= 2) return "It feels warmer than the air temperature."
    return "Similar to the air temperature."
}

// The hourly strip: the next `count` hours, with sunrise and sunset slotted in between.
// -> [{ type: "hour"|"sun", t, label, temp, kind, isDay, pop, rising }]
function hourlyStrip(fc, nowLocal, count) {
    var out = []
    if (!fc || !fc.hourly || fc.hourly.length === 0)
        return out
    var start = 0
    for (var i = 0; i < fc.hourly.length; ++i) {
        if (fc.hourly[i].t <= nowLocal)
            start = i
        else
            break
    }
    var suns = []
    for (var d = 0; d < Math.min(fc.daily.length, 3); ++d) {
        suns.push({ t: fc.daily[d].sunrise, rising: true })
        suns.push({ t: fc.daily[d].sunset, rising: false })
    }
    var hourEnd = function (h) { return h.t + 3600000 }
    for (var k = 0; k < count && start + k < fc.hourly.length; ++k) {
        var h = fc.hourly[start + k]
        out.push({ type: "hour", t: h.t, label: k === 0 ? "Now" : hourLabel(h.t),
                   temp: k === 0 ? fc.current.temp : h.temp, kind: k === 0 ? fc.current.kind : h.kind,
                   isDay: k === 0 ? fc.current.isDay : h.isDay, pop: h.pop })
        for (var s = 0; s < suns.length; ++s) {
            if (suns[s].t > Math.max(h.t, nowLocal) && suns[s].t < hourEnd(h))
                out.push({ type: "sun", t: suns[s].t, label: hhmm(suns[s].t), rising: suns[s].rising })
        }
    }
    return out
}

function calm(cur) {
    switch (cur.kind) {
    case "clear": return cur.isDay ? "Sunny skies expected." : "Clear skies expected."
    case "partly": return "Partly cloudy skies expected."
    case "cloudy": return "Cloudy skies expected."
    case "fog": return "Fog expected to linger."
    default: return cur.text + " expected."
    }
}

// One sentence about the coming day for the hourly card.
function summary(fc, nowLocal, imperial) {
    if (!fc || !fc.hourly)
        return ""
    var start = 0
    for (var i = 0; i < fc.hourly.length; ++i)
        if (fc.hourly[i].t <= nowLocal) start = i
    var wet = { drizzle: 1, rain: 1, heavyrain: 1, sleet: 1, snow: 1, thunder: 1 }
    var nowWet = !!wet[fc.current.kind]
    var changeAt = -1
    for (var k = 1; k < 24 && start + k < fc.hourly.length; ++k) {
        var h = fc.hourly[start + k]
        var isWet = !!wet[h.kind] && h.pop >= 40
        if (isWet !== nowWet) { changeAt = h.t; break }
    }
    var noun = fc.current.kind === "snow" ? "Snow" : (fc.current.kind === "thunder" ? "Thunderstorms" : "Rain")
    var text
    if (nowWet)
        text = changeAt > 0 ? noun + " easing around " + hhmm(changeAt) + "." : noun + " continuing through the next day."
    else
        text = changeAt > 0 ? "Rain expected from " + hhmm(changeAt) + "." : calm(fc.current)
    var gust = fc.current.gustKmh
    if (gust >= 30)
        text += " Wind gusts up to " + speed(gust, imperial) + "."
    return text
}

// Daylight 0 (night) .. 1 (day), smooth over the half hour either side of sunrise and sunset.
function daylight(fc, nowLocal) {
    if (!fc)
        return 1
    var day = fc.daily && fc.daily.length > 0 ? fc.daily[0] : null
    if (!day || !(day.sunrise > 0) || !(day.sunset > day.sunrise))
        return fc.current.isDay ? 1 : 0
    var ramp = 3600000
    var smooth = function (x) { x = Math.max(0, Math.min(1, x)); return x * x * (3 - 2 * x) }
    if (nowLocal < (day.sunrise + day.sunset) / 2)
        return smooth((nowLocal - (day.sunrise - ramp / 2)) / ramp)
    return 1 - smooth((nowLocal - (day.sunset - ramp / 2)) / ramp)
}

// Position of the sun along its arc, 0 at sunrise .. 1 at sunset (clamped).
function sunProgress(day, nowLocal) {
    if (!day || !(day.sunset > day.sunrise))
        return 0
    return Math.max(0, Math.min(1, (nowLocal - day.sunrise) / (day.sunset - day.sunrise)))
}

// Plain word for a condition kind (accessibility text).
var KIND_WORDS = { clear: "clear", partly: "partly cloudy", cloudy: "cloudy", fog: "fog", drizzle: "drizzle",
                   rain: "rain", heavyrain: "heavy rain", sleet: "sleet", snow: "snow", thunder: "thunderstorm" }
function kindWord(kind) { return KIND_WORDS[kind] !== undefined ? KIND_WORDS[kind] : "cloudy" }

// ------------------------------------------------------------------ detail sheet
var METRICS = [
    { id: "conditions", name: "Conditions" },
    { id: "uv", name: "UV Index" },
    { id: "wind", name: "Wind" },
    { id: "precipitation", name: "Precipitation" },
    { id: "feels", name: "Feels Like" },
    { id: "humidity", name: "Humidity" },
    { id: "visibility", name: "Visibility" },
    { id: "pressure", name: "Pressure" }
]
function metricName(id) {
    for (var i = 0; i < METRICS.length; ++i)
        if (METRICS[i].id === id) return METRICS[i].name
    return "Conditions"
}
// Bars (probability) for precipitation, a line for everything else.
function metricIsBars(id) { return id === "precipitation" }

// The hourly entries of day `day` (0 = today) in the forecast.
function dayHours(fc, day) {
    if (!fc || !fc.daily || !fc.hourly || day < 0 || day >= fc.daily.length)
        return []
    var start = fc.daily[day].t, end = start + 86400000
    return fc.hourly.filter(function (h) { return h.t >= start && h.t < end })
}

// One hour's value of a metric in display units (null when the provider has no value).
function metricValue(h, metric, imperial) {
    if (!h) return null
    var v
    switch (metric) {
    case "conditions": v = h.temp; return bad(v) ? null : (imperial ? toF(v) : v)
    case "feels": v = h.feels; return bad(v) ? null : (imperial ? toF(v) : v)
    case "uv": v = h.uv; return bad(v) ? null : v
    case "wind": v = h.windKmh; return bad(v) ? null : (imperial ? v * 0.621371 : v)
    case "precipitation": v = h.pop; return bad(v) ? null : v
    case "humidity": v = h.humidity; return bad(v) ? null : v
    case "visibility": v = h.visibilityKm; return bad(v) ? null : (imperial ? v * 0.621371 : v)
    case "pressure": v = h.pressure; return bad(v) ? null : (imperial ? v * 0.02953 : v)
    }
    return null
}
function metricText(v, metric, imperial) {
    if (v === null || v === undefined || isNaN(v)) return "--"
    switch (metric) {
    case "conditions": case "feels": return Math.round(v) + "°"
    case "uv": return String(Math.round(v))
    case "wind": return Math.round(v) + " " + speedUnit(imperial)
    case "precipitation": case "humidity": return Math.round(v) + "%"
    case "visibility": return Math.round(v) + (imperial ? " mi" : " km")
    case "pressure": return imperial ? v.toFixed(2) + " inHg" : Math.round(v) + " hPa"
    }
    return String(v)
}
// Spoken form for the chart's per-hour accessibility elements.
function metricSpoken(v, metric, imperial) {
    if (v === null || v === undefined || isNaN(v)) return "no data"
    switch (metric) {
    case "conditions": case "feels": return Math.round(v) + " degrees"
    case "uv": return "UV index " + Math.round(v)
    case "precipitation": return Math.round(v) + " percent chance of rain"
    case "humidity": return Math.round(v) + " percent humidity"
    }
    return metricText(v, metric, imperial)
}

// Round axis range with 3-4 gridlines: {lo, hi, step}. fixedLo/fixedHi widen the range.
function niceRange(lo, hi, fixedLo, fixedHi) {
    if (fixedLo !== undefined && fixedLo !== null) lo = Math.min(lo, fixedLo)
    if (fixedHi !== undefined && fixedHi !== null) hi = Math.max(hi, fixedHi)
    if (!(hi > lo)) hi = lo + 1
    var raw = (hi - lo) / 3
    var mag = Math.pow(10, Math.floor(Math.log(raw) / Math.LN10))
    var steps = [1, 2, 5, 10]
    var step = 10 * mag
    for (var i = 0; i < steps.length; ++i) {
        if (steps[i] * mag >= raw) { step = steps[i] * mag; break }
    }
    return { lo: Math.floor(lo / step) * step, hi: Math.ceil(hi / step) * step, step: step }
}

// "Today's high is 21°, low 14°." / "Tuesday's high is ..."
function dayHeadline(fc, day, imperial) {
    if (!fc || !fc.daily || day < 0 || day >= fc.daily.length) return ""
    var d = fc.daily[day]
    var name = day === 0 ? "Today" : dayLong(d.t)
    return name + "'s high is " + temp(d.max, imperial) + ", low " + temp(d.min, imperial) + "."
}
