// WidgetStyle — small helpers shared by the built-in widgets (module private).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    // A shell font with a custom size/weight (Theme only ships the fixed ramp).
    function font(size: real, weight: int, spacing: real): font {
        return Qt.font({ family: size >= 28 ? Theme.displayFontFamily : Theme.fontFamily,
                         pixelSize: Math.max(1, size), weight: weight,
                         letterSpacing: spacing })
    }
    // Calendar colour names -> theme colours.
    function named(name: var): var {
        switch (name) {
        case "red": return Theme.red
        case "orange": return Theme.orange
        case "yellow": return Theme.yellow
        case "green": return Theme.green
        case "teal": return Theme.teal
        case "purple": return Theme.purple
        case "pink": return Theme.pink
        case "indigo": return Theme.indigo
        default: return Theme.blue
        }
    }
    // 1h 05m / 42m
    function duration(seconds: var): var {
        var m = Math.round(seconds / 60)
        if (m < 60) return m + "m"
        var h = Math.floor(m / 60)
        var r = m % 60
        return h + "h " + (r < 10 ? "0" : "") + r + "m"
    }
}
