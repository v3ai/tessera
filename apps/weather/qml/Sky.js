.pragma library
// Sky palettes: the full-bleed background colours by condition and time of day, the white "ink"
// used on top of them and the temperature colour ramp. The sky is art, not chrome, so it does not
// follow the light/dark theme except for a slight dimming (`dim`).

var ink = "#FFFFFF"
var inkSecondary = "#B3FFFFFF"      // 70 %
var inkTertiary = "#73FFFFFF"       // 45 %
var inkOnLight = "#1C1C1E"          // dark text on a white plate (selected day, scrub bubble)
var sheetFill = "#1A2233"           // detail sheet base, tinted by the sky on top
var hairline = "#33FFFFFF"           // card border, separators (white 20 %)
var pressedFill = "#1AFFFFFF"        // pressed row on a card
var trackColor = "#33FFFFFF"         // range bar track (white 20 %)
var ringColor = "#59000000"          // ring around the current-temperature dot
var sunGlyph = "#FFC93C"             // sunrise / sunset glyphs
var precipInk = "#6ED5FF"            // precipitation probability under glyphs
var textShadow = "#40000000"         // hero text shadow (black 25 %)
var curveColor = "#73FFFFFF"         // daylight curve on the sunset tile
var horizonColor = "#99FFFFFF"
var uvRamp = ["#4CD964", "#FFD23F", "#FF9F0A", "#FF453A", "#B05CF2"]   // low .. extreme
var cardRadius = 16
// Card fill alpha. The spec's 35 % assumes a backdrop blur behind the cards, which the app does
// not draw yet (see README); without it the fill has to subdue rain, snow and clouds by itself.
var cardAlpha = 0.55
var cardAlphaSoftware = 0.6
var barTintAlpha = 0.3               // bottom toolbar tint over the blurred sky

// [day top, day bottom, night top, night bottom, warmth (how much dusk orange shows), cloud darkness 0..1]
var PALETTE = {
    clear:     ["#2877E4", "#7DC3F6", "#0A1233", "#1F3672", 1.0, 0.0],
    partly:    ["#3A80DA", "#86BBEA", "#0F1838", "#2B3C69", 0.9, 0.0],
    cloudy:    ["#60758C", "#93A4B6", "#1A2236", "#364359", 0.45, 0.35],
    fog:       ["#7C8A97", "#B2BCC5", "#252D3B", "#48535F", 0.25, 0.1],
    drizzle:   ["#52687F", "#8097AB", "#131B2B", "#2D3B52", 0.3, 0.5],
    rain:      ["#43546C", "#697D96", "#101827", "#283750", 0.2, 0.7],
    heavyrain: ["#303E54", "#51627A", "#0A101C", "#202C40", 0.1, 0.9],
    sleet:     ["#566A80", "#8296AB", "#192335", "#394A5F", 0.25, 0.5],
    snow:      ["#74899F", "#B4C3D3", "#25324A", "#4C5E7A", 0.4, 0.2],
    thunder:   ["#2B3650", "#505C78", "#090D19", "#252C44", 0.1, 1.0]
}

var GLOW = "#FF9A5C"

function _rgb(hex) {
    return [parseInt(hex.substr(1, 2), 16), parseInt(hex.substr(3, 2), 16), parseInt(hex.substr(5, 2), 16)]
}
function _hex(c) {
    var h = function (v) {
        v = Math.max(0, Math.min(255, Math.round(v)))
        return (v < 16 ? "0" : "") + v.toString(16)
    }
    return "#" + h(c[0]) + h(c[1]) + h(c[2])
}
function mix(a, b, t) {
    var x = _rgb(a), y = _rgb(b)
    return _hex([x[0] + (y[0] - x[0]) * t, x[1] + (y[1] - x[1]) * t, x[2] + (y[2] - x[2]) * t])
}
function scale(a, f) {
    var x = _rgb(a)
    return _hex([x[0] * f, x[1] * f, x[2] * f])
}

function entry(kind) { return PALETTE[kind] !== undefined ? PALETTE[kind] : PALETTE.cloudy }

// Gradient colours for a condition at a given daylight (0 night .. 1 day). Around dawn and dusk
// (daylight in the middle) the horizon takes on a warm glow. `dim` darkens everything a little.
function colors(kind, daylight, dim) {
    var p = entry(kind)
    var d = Math.max(0, Math.min(1, daylight))
    var top = mix(p[2], p[0], d)
    var bottom = mix(p[3], p[1], d)
    var glow = (1 - Math.abs(2 * d - 1)) * p[4]
    var mid = mix(top, bottom, 0.55)
    mid = mix(mid, GLOW, glow * 0.30)
    bottom = mix(bottom, GLOW, glow * 0.72)
    var f = dim === undefined ? 1 : dim
    return { top: scale(top, f), mid: scale(mid, f), bottom: scale(bottom, f), glow: glow }
}

// "#AARRGGBB" from "#RRGGBB" and an alpha 0..1.
function withAlpha(hex, a) {
    var v = Math.max(0, Math.min(255, Math.round(a * 255)))
    return "#" + (v < 16 ? "0" : "") + v.toString(16) + hex.substr(1)
}

// Card material over the sky: the sky's mid colour darkened 15 %, translucent. With the software
// renderer (no blur) the fill is denser so rain and snow behind a card stay subdued.
function cardFill(kind, daylight, software, dim) {
    return withAlpha(scale(colors(kind, daylight, dim).mid, 0.85), software ? cardAlphaSoftware : cardAlpha)
}

function cloudDarkness(kind) { return entry(kind)[5] }

// Cloud puffs per condition.
function cloudCount(kind) {
    switch (kind) {
    case "clear": return 0
    case "partly": return 3
    case "fog": return 2
    case "cloudy": return 6
    case "heavyrain": case "thunder": return 8
    case "snow": return 5
    default: return 6
    }
}

// Temperature colour ramp (degrees C) for the 10-day range bars and the detail charts.
var RAMP = [[-10, "#3C6EEB"], [0, "#5AC8FA"], [10, "#4CD9A8"], [18, "#B5E550"], [24, "#FFD23F"], [30, "#FF9F0A"], [36, "#FF453A"]]

function tempColor(c) {
    if (c <= RAMP[0][0])
        return RAMP[0][1]
    for (var i = 1; i < RAMP.length; ++i) {
        if (c <= RAMP[i][0])
            return mix(RAMP[i - 1][1], RAMP[i][1], (c - RAMP[i - 1][0]) / (RAMP[i][0] - RAMP[i - 1][0]))
    }
    return RAMP[RAMP.length - 1][1]
}

// Deterministic pseudo random in [0, 1) for decorations (stars, drops, flakes).
function rnd(i, salt) {
    var x = Math.sin(i * 127.1 + salt * 311.7) * 43758.5453
    return x - Math.floor(x)
}
