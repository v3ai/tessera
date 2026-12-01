// WCAG contrast of the label tokens on every background token, in light and dark, base and elevated,
// with and without Increase Contrast (foundations spec 4.9).
//
// Minimums: `label` is body text: 4.5:1, 7:1 with Increase Contrast. `secondaryLabel` (subtitles,
// values, section headers; at the reference's 60 % alpha it is 3.5:1 on white) is held to the
// large/bold minimum 3:1, and to 4.5:1 with Increase Contrast. `tertiaryLabel`/`quaternaryLabel` are
// decorative (disabled, watermarks) and exempt, as in the spec.
import QtQuick
import QtTest
import Tessera.Core

TestCase {
    name: "Contrast"
    when: windowShown

    function lin(c) { return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4) }
    function luminance(c) { return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) }
    // Alpha-blend `fg` over the opaque `bg`.
    function over(fg, bg) {
        return { r: fg.r * fg.a + bg.r * (1 - fg.a), g: fg.g * fg.a + bg.g * (1 - fg.a), b: fg.b * fg.a + bg.b * (1 - fg.a) }
    }
    function ratio(fg, bg) {
        var a = luminance(over(fg, bg)), b = luminance(bg)
        return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
    }

    function init() { ShellState.reset() }
    function cleanup() {
        SettingsStore.remove("accessibility.increaseContrast")
        ShellState.darkMode = false
    }

    function test_labelsMeetMinimums_data() {
        var rows = []
        for (var d = 0; d < 2; ++d)
            for (var ic = 0; ic < 2; ++ic)
                rows.push({ tag: (d ? "dark" : "light") + (ic ? "-ic" : ""), dark: d === 1, ic: ic === 1 })
        return rows
    }

    function test_labelsMeetMinimums(data) {
        ShellState.darkMode = data.dark
        SettingsStore.setValue("accessibility.increaseContrast", data.ic)
        compare(Theme.increaseContrast, data.ic)
        var minLabel = data.ic ? 7 : 4.5
        var minSecondary = data.ic ? 4.5 : 3
        var checked = 0
        for (var e = 0; e < 2; ++e) {
            for (var i = 0; i < Theme.backgroundNames.length; ++i) {
                var name = Theme.backgroundNames[i]
                var bg = Theme.bg(name, e === 1)
                compare(bg.a, 1, name + " must be opaque")
                var r1 = ratio(Theme.label, bg)
                var r2 = ratio(Theme.secondaryLabel, bg)
                verify(r1 >= minLabel, "label on " + name + (e ? " (elevated)" : "") + ": " + r1.toFixed(2))
                verify(r2 >= minSecondary, "secondaryLabel on " + name + (e ? " (elevated)" : "") + ": " + r2.toFixed(2))
                checked += 2
            }
        }
        compare(checked, 24)
    }

    // Opaque material solids (Reduce Transparency) keep the label legible too.
    function test_reduceTransparencySolids() {
        var kinds = ["ultraThin", "thin", "regular", "thick", "chrome"]
        for (var d = 0; d < 2; ++d) {
            ShellState.darkMode = d === 1
            for (var i = 0; i < kinds.length; ++i) {
                var solid = Theme.materials[kinds[i]].solid
                compare(solid.a, 1)
                verify(ratio(Theme.label, solid) >= 4.5, kinds[i])
                verify(ratio(Theme.secondaryLabel, solid) >= 3, kinds[i])
            }
            verify(ratio(Theme.vibrantDark.label, Theme.materials.overlay.solid) >= 7)
        }
    }
}
