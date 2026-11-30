.pragma library
// Stable placeholder colours for cover art that has no picture: a hue from the album seed.

function hash(s) {
    var h = 2166136261
    for (var i = 0; i < s.length; ++i) {
        h ^= s.charCodeAt(i)
        h = Math.imul(h, 16777619) >>> 0
    }
    return h >>> 0
}

// 0..1, spread over a palette-friendly set of hues (no muddy yellow-greens)
function hue(seed) {
    var stops = [0.97, 0.02, 0.07, 0.40, 0.45, 0.50, 0.56, 0.62, 0.70, 0.76, 0.83, 0.92]
    return stops[hash(String(seed)) % stops.length]
}
