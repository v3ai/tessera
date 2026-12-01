// KitTheme - design tokens for Tessera apps. Light/dark follows the shell.
//
// The block between the @shared-tokens markers is a verbatim copy of lines of
// modules/core/qml/Theme.qml (apps must not link the compositor core). The ctest
// kit.token_sync fails when the two drift apart: change tokens in Theme.qml
// first, then copy the line here.
//
// The Kit already implements the design-foundations spec (docs/specs/foundations.md) for
// typography (text-size table, Bold Text, Inter tracking, leading), the colour set with
// Increase Contrast and elevated variants, and the shape tokens. Those lines live below
// the shared block until core adopts the same values (docs/core-requests/kit-foundation.md); then they
// move back into it.
pragma Singleton
import QtQuick

QtObject {
    id: theme

    readonly property bool dark: KitSettings.dark
    // Accessibility display options (settings.json, live).
    readonly property bool increaseContrast: KitSettings.increaseContrast
    readonly property bool reduceTransparency: KitSettings.reduceTransparency
    readonly property bool buttonShapes: KitSettings.buttonShapes
    readonly property bool onOffLabels: KitSettings.onOffLabels
    readonly property bool differentiateWithoutColor: KitSettings.differentiateWithoutColor
    // Text Size / Bold Text from Settings (settings.json), followed live like dark mode.
    readonly property real textScale: KitSettings.textScale     // legacy: body size / 17
    readonly property bool boldText: KitSettings.boldText
    // 0..11: 0 xSmall, 3 Large (default), 6 xxxLarge, 7..11 accessibility sizes AX1..AX5.
    readonly property int textStep: KitSettings.textStep
    readonly property bool isAccessibilitySize: textStep >= 7

    // @shared-tokens begin modules/core/qml/Theme.qml  (ctest kit.token_sync keeps these lines identical)
    // ---- colors
    readonly property color label: dark ? "#FFFFFF" : "#000000"
    readonly property color background: dark ? "#000000" : "#FFFFFF"
    readonly property color accent: blue
    readonly property color dimmer: Qt.rgba(0, 0, 0, 0.35)
    // ---- typography
    readonly property string fontFamily: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "sans-serif"
    readonly property string displayFontFamily: Qt.fontFamilies().indexOf("Inter Display") >= 0 ? "Inter Display" : fontFamily
    // ---- shape and spacing
    readonly property QtObject spacing: QtObject {
        readonly property real xxs: 2
        readonly property real xs: 4
        readonly property real s: 8
        readonly property real m: 12
        readonly property real l: 16
        readonly property real xl: 20
        readonly property real xxl: 24
        readonly property real xxxl: 32
    }
    readonly property real margin: 16          // standard screen side margin
    // @shared-tokens end

    // ================================================================ colour (spec 4)
    // Every semantic colour resolves for appearance (light/dark) x contrast (normal/increased).
    // Backgrounds also have an elevated variant (sheets, alerts, menus): bg(name, elevated).
    function _rgb(r, g, b, a) { return Qt.rgba(r / 255, g / 255, b / 255, a === undefined ? 1 : a) }
    // light, dark, increased-contrast light, increased-contrast dark
    function _pick(l, d, icl, icd) { return increaseContrast ? (dark ? icd : icl) : (dark ? d : l) }
    function _hue(l, d, icl, icd) {
        return _pick(_rgb(l[0], l[1], l[2]), _rgb(d[0], d[1], d[2]), _rgb(icl[0], icl[1], icl[2]), _rgb(icd[0], icd[1], icd[2]))
    }

    // ---- labels (4.2)
    readonly property color secondaryLabel: _pick(_rgb(60, 60, 67, 0.60), _rgb(235, 235, 245, 0.60), _rgb(60, 60, 67, 0.76), _rgb(235, 235, 245, 0.76))
    readonly property color tertiaryLabel: _pick(_rgb(60, 60, 67, 0.30), _rgb(235, 235, 245, 0.30), _rgb(60, 60, 67, 0.50), _rgb(235, 235, 245, 0.50))
    readonly property color quaternaryLabel: _pick(_rgb(60, 60, 67, 0.18), _rgb(235, 235, 245, 0.16), _rgb(60, 60, 67, 0.30), _rgb(235, 235, 245, 0.28))
    readonly property color placeholderText: tertiaryLabel
    readonly property color link: accent

    // ---- fills (4.3): thin shapes on content. Increase Contrast: alpha x1.5.
    readonly property real _fillBoost: increaseContrast ? 1.5 : 1.0
    readonly property color fill: _rgb(120, 120, 128, (dark ? 0.36 : 0.20) * _fillBoost)
    readonly property color secondaryFill: _rgb(120, 120, 128, (dark ? 0.32 : 0.16) * _fillBoost)
    readonly property color tertiaryFill: _rgb(118, 118, 128, (dark ? 0.24 : 0.12) * _fillBoost)
    readonly property color quaternaryFill: dark ? _rgb(118, 118, 128, 0.18 * _fillBoost) : _rgb(116, 116, 128, 0.08 * _fillBoost)

    // ---- backgrounds (4.4), base level. Elevated: bg(name, true).
    readonly property color secondaryBackground: bg("secondary", false)
    readonly property color tertiaryBackground: bg("tertiary", false)
    readonly property color groupedBackground: bg("grouped", false)
    readonly property color secondaryGroupedBackground: bg("secondaryGrouped", false)
    readonly property color tertiaryGroupedBackground: bg("tertiaryGrouped", false)
    // Gray ramps: [light, dark base, dark elevated] and the increased-contrast equivalents.
    readonly property var _bgTable: ({
        "background":       [[255, 255, 255], [0, 0, 0], [28, 28, 30], [255, 255, 255], [0, 0, 0], [36, 36, 38]],
        "secondary":        [[242, 242, 247], [28, 28, 30], [44, 44, 46], [235, 235, 240], [36, 36, 38], [54, 54, 56]],
        "tertiary":         [[255, 255, 255], [44, 44, 46], [58, 58, 60], [255, 255, 255], [54, 54, 56], [68, 68, 70]],
        "grouped":          [[242, 242, 247], [0, 0, 0], [28, 28, 30], [235, 235, 240], [0, 0, 0], [36, 36, 38]],
        "secondaryGrouped": [[255, 255, 255], [28, 28, 30], [44, 44, 46], [255, 255, 255], [36, 36, 38], [54, 54, 56]],
        "tertiaryGrouped":  [[242, 242, 247], [44, 44, 46], [58, 58, 60], [235, 235, 240], [54, 54, 56], [68, 68, 70]]
    })
    // bg("secondaryGrouped", Elevation.elevated). Names: background, secondary, tertiary, grouped,
    // secondaryGrouped, tertiaryGrouped (the token names with "Background" also work).
    // Light: elevated = base.
    function bg(name, elevated) {
        let key = String(name).replace(/Background$/, "")
        if (key === "")
            key = "background"
        const row = _bgTable[key] || _bgTable["background"]
        const i = (increaseContrast ? 3 : 0) + (dark ? (elevated ? 2 : 1) : 0)
        return _rgb(row[i][0], row[i][1], row[i][2])
    }

    // ---- separators (4.5)
    readonly property color separator: _pick(_rgb(60, 60, 67, 0.29), _rgb(84, 84, 88, 0.60), _rgb(60, 60, 67, 0.55), _rgb(84, 84, 88, 0.90))
    readonly property color opaqueSeparator: _pick(_rgb(198, 198, 200), _rgb(56, 56, 58), _rgb(160, 160, 164), _rgb(84, 84, 88))

    // ---- system palette (4.7)
    readonly property color red: _hue([255, 56, 60], [255, 66, 69], [233, 21, 45], [255, 97, 101])
    readonly property color orange: _hue([255, 141, 40], [255, 146, 48], [197, 83, 0], [255, 160, 86])
    readonly property color yellow: _hue([255, 204, 0], [255, 214, 0], [161, 106, 0], [254, 223, 67])
    readonly property color green: _hue([52, 199, 89], [48, 209, 88], [0, 137, 50], [74, 217, 104])
    readonly property color mint: _hue([0, 200, 179], [0, 218, 195], [0, 133, 117], [84, 223, 203])
    readonly property color teal: _hue([0, 195, 208], [0, 210, 224], [0, 129, 152], [59, 221, 236])
    readonly property color cyan: _hue([0, 192, 232], [60, 211, 254], [0, 126, 174], [109, 217, 255])
    readonly property color blue: _hue([0, 136, 255], [0, 145, 255], [30, 110, 244], [92, 184, 255])
    readonly property color indigo: _hue([97, 85, 245], [109, 124, 255], [86, 74, 222], [167, 170, 255])
    readonly property color purple: _hue([203, 48, 224], [219, 52, 242], [176, 47, 194], [234, 141, 255])
    readonly property color pink: _hue([255, 45, 85], [255, 55, 95], [231, 18, 77], [255, 138, 196])
    readonly property color brown: _hue([172, 127, 94], [183, 138, 102], [149, 109, 81], [219, 166, 121])
    readonly property color gray: _hue([142, 142, 147], [142, 142, 147], [108, 108, 112], [174, 174, 178])
    readonly property color gray2: _hue([174, 174, 178], [99, 99, 102], [142, 142, 147], [124, 124, 128])
    readonly property color gray3: _hue([199, 199, 204], [72, 72, 74], [174, 174, 178], [84, 84, 86])
    readonly property color gray4: _hue([209, 209, 214], [58, 58, 60], [188, 188, 192], [68, 68, 70])
    readonly property color gray5: _hue([229, 229, 234], [44, 44, 46], [216, 216, 220], [54, 54, 56])
    readonly property color gray6: _hue([242, 242, 247], [28, 28, 30], [235, 235, 240], [36, 36, 38])

    // ---- semantic roles
    readonly property color destructive: red
    readonly property color success: green
    readonly property color warning: orange
    readonly property color switchOn: green
    // Glyph / text on a filled accent shape (the spec's "onAccent"; QML reserves on* names).
    // foregroundOn(c) picks black on the light fills (yellow, mint, cyan, teal in light
    // appearance) where white would not be legible.
    readonly property color accentForeground: "#FFFFFF"
    function foregroundOn(c) {
        const lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        return lum > 0.62 ? "#000000" : "#FFFFFF"
    }

    // ---- dimming layers (5.6)
    readonly property QtObject dim: QtObject {
        readonly property color modal: Qt.rgba(0, 0, 0, theme.dark ? 0.48 : 0.20)
        readonly property color menu: Qt.rgba(0, 0, 0, theme.dark ? 0.30 : 0.10)
    }

    // ================================================================ typography (spec 3)
    // Regular weight per style (3.2) and the emphasized one ("bold" variant of a style).
    readonly property var _styleWeights: ({
        "largeTitle": [Font.Normal, Font.Bold], "title1": [Font.Normal, Font.Bold],
        "title2": [Font.Normal, Font.Bold], "title3": [Font.Normal, Font.DemiBold],
        "headline": [Font.DemiBold, Font.DemiBold], "body": [Font.Normal, Font.DemiBold],
        "callout": [Font.Normal, Font.DemiBold], "subheadline": [Font.Normal, Font.DemiBold],
        "footnote": [Font.Normal, Font.DemiBold], "caption1": [Font.Normal, Font.DemiBold],
        "caption2": [Font.Normal, Font.DemiBold]
    })
    // Bold Text raises every weight one step (3.7). Use for any explicit font.weight.
    function weight(w) {
        if (!boldText)
            return w
        if (w < Font.Normal) return Font.Normal
        if (w < Font.Medium) return Font.DemiBold
        if (w < Font.DemiBold) return Font.Bold
        if (w < Font.Bold) return Font.Bold
        if (w < Font.ExtraBold) return Font.ExtraBold
        return Font.Black
    }
    // Inter's size-dependent tracking (3.3), in pt for the final size; half for the Display cut.
    function tracking(size, displayCut) {
        const pt = (-0.0223 + 0.185 * Math.exp(-0.1745 * size)) * size
        return displayCut ? pt / 2 : pt
    }
    // The Display cut serves sizes >= 20 pt when it is installed.
    function _family(size) { return size >= 20 ? displayFontFamily : fontFamily }
    function _makeFont(size, w, extra) {
        const fam = _family(size)
        const f = { family: fam, pixelSize: size, weight: weight(w),
                    letterSpacing: tracking(size, fam !== fontFamily) }
        if (extra && extra.tabular)
            f.features = { "tnum": 1 }
        return Qt.font(f)
    }
    function _step(opts) {
        let s = opts && opts.scaled === false ? 3 : textStep
        if (opts && opts.maxStep !== undefined)
            s = Math.min(s, opts.maxStep)
        return s
    }
    // Text style object: { font, leading, size } for a style name (3.9). opts: emphasized,
    // tight (leading - 2), loose (leading + 2), scaled (false = fixed at the default size),
    // maxStep (cap, e.g. 6 for bar buttons), tabular (monospaced digits).
    function textStyle(name, opts) {
        const s = _step(opts)
        const w = (_styleWeights[name] || _styleWeights["body"])[opts && opts.emphasized ? 1 : 0]
        const size = KitSettings.styleSize(name, s)
        let lead = KitSettings.styleLeading(name, s)
        if (opts && opts.tight)
            lead -= 2
        if (opts && opts.loose)
            lead += 2
        return { font: _makeFont(size, w, opts), leading: lead, size: size }
    }
    // A style's size with an explicit weight (Bold Text applied): styleFont("footnote", Font.Medium).
    function styleFont(name, w, opts) {
        return _makeFont(KitSettings.styleSize(name, _step(opts)), w, opts)
    }
    // Leading (line pitch) for a font size at the current step: the style of that size, or -1
    // when no style has that size (display numbers, avatars: keep the font's natural pitch).
    function leadingFor(pixelSize) {
        const names = ["body", "caption2", "caption1", "footnote", "subheadline", "callout", "title3", "title2", "title1", "largeTitle"]
        for (let i = 0; i < names.length; ++i) {
            if (KitSettings.styleSize(names[i], textStep) === pixelSize)
                return KitSettings.styleLeading(names[i], textStep)
        }
        return -1
    }
    // Metric scaling next to text (3.4): value * size(style, step) / size(style, Large).
    function scaled(value, style) {
        const st = style || "body"
        return value * KitSettings.styleSize(st, textStep) / KitSettings.styleSize(st, 3)
    }

    // Style fonts. Title tokens are the emphasized (heading) form; *Regular the plain one.
    function _f(name, emphasized) { return textStyle(name, { emphasized: emphasized }).font }
    readonly property font largeTitle: _f("largeTitle", true)
    readonly property font title1: _f("title1", true)
    readonly property font title2: _f("title2", true)
    readonly property font title3: _f("title3", true)
    readonly property font largeTitleRegular: _f("largeTitle", false)
    readonly property font title1Regular: _f("title1", false)
    readonly property font title2Regular: _f("title2", false)
    readonly property font title3Regular: _f("title3", false)
    readonly property font headline: _f("headline", false)
    readonly property font body: _f("body", false)
    readonly property font callout: _f("callout", false)
    readonly property font subheadline: _f("subheadline", false)
    readonly property font footnote: _f("footnote", false)
    readonly property font caption1: _f("caption1", false)
    readonly property font caption2: _f("caption2", false)
    // Line pitch (pt) of each style at the current step.
    readonly property QtObject leading: QtObject {
        readonly property real largeTitle: KitSettings.styleLeading("largeTitle", theme.textStep)
        readonly property real title1: KitSettings.styleLeading("title1", theme.textStep)
        readonly property real title2: KitSettings.styleLeading("title2", theme.textStep)
        readonly property real title3: KitSettings.styleLeading("title3", theme.textStep)
        readonly property real headline: KitSettings.styleLeading("headline", theme.textStep)
        readonly property real body: KitSettings.styleLeading("body", theme.textStep)
        readonly property real callout: KitSettings.styleLeading("callout", theme.textStep)
        readonly property real subheadline: KitSettings.styleLeading("subheadline", theme.textStep)
        readonly property real footnote: KitSettings.styleLeading("footnote", theme.textStep)
        readonly property real caption1: KitSettings.styleLeading("caption1", theme.textStep)
        readonly property real caption2: KitSettings.styleLeading("caption2", theme.textStep)
    }
    // Chrome text capped at xxxLarge (3.4): bar buttons, inline nav titles, segmented controls.
    readonly property int chromeMaxStep: 6
    readonly property font barButton: textStyle("body", { maxStep: chromeMaxStep }).font
    readonly property font barButtonEmphasized: textStyle("body", { maxStep: chromeMaxStep, emphasized: true }).font
    readonly property font inlineTitle: textStyle("headline", { maxStep: chromeMaxStep }).font
    // Fixed styles (3.6): never scale, but follow Bold Text.
    readonly property QtObject fixed: QtObject {
        readonly property font tabBarLabel: Qt.font({ family: theme.fontFamily, pixelSize: 10, weight: theme.weight(Font.Medium), letterSpacing: 0.10 })
        readonly property font tabBarLabelFloating: Qt.font({ family: theme.fontFamily, pixelSize: 10, weight: theme.weight(Font.DemiBold), letterSpacing: 0.10 })
        readonly property font badge: Qt.font({ family: theme.fontFamily, pixelSize: 13, weight: theme.weight(Font.Normal), features: { "tnum": 1 } })
    }
    // Monospaced digits for numbers that change in place: font.features: KitTheme.tabularFeatures
    readonly property var tabularFeatures: ({ "tnum": 1 })

    // ================================================================ shape (spec 6)
    readonly property QtObject radius: QtObject {
        readonly property real small: 8
        readonly property real medium: 12
        readonly property real large: 20
        readonly property real xlarge: 28
        readonly property real sheet: 12
        readonly property real groupedCard: 26      // inset-grouped list sections (continuous)
        readonly property real widget: 22
        readonly property real banner: 24
        readonly property real alert: 30
        readonly property real menu: 22             // context menus, action sheet groups
        readonly property real button: 14           // large filled buttons
        readonly property real iconTile: 7          // 29 pt row icon tile
        function capsule(h) { return h / 2 }
        // Nested shapes share a centre: outer radius minus the gap, never below `fallback`.
        function concentric(outerRadius, inset, fallback) { return Math.max(fallback === undefined ? 0 : fallback, outerRadius - inset) }
    }

    // ================================================================ Kit-only metrics
    readonly property real screenWidth: 393
    readonly property real navBarHeight: 44
    // The large-title row grows with the title text (52 at the default size).
    readonly property real largeTitleHeight: Math.max(52, leading.largeTitle + 11)
    // ---- navigation, bars, lists (docs/specs/kit-nav.md 2.1)
    readonly property real barButtonSize: 44         // circular bar button / bar capsule height
    readonly property real barMargin: 16             // leading / trailing inset of bar groups
    readonly property real barGroupSpacing: 8        // gap between two floating groups in one bar
    readonly property real largeSubtitleHeight: 22   // optional line under the large title
    readonly property real bottomBarHeight: 48       // bottom toolbar items and search capsule
    readonly property real floatingInset: 27         // side / bottom inset of floating bottom chrome
    readonly property real tabCapsuleHeight: 62      // floating tab bar capsule (tabBarHeight stays the legacy strip)
    readonly property real tabPlatterInset: 4        // selection platter inset inside the tab capsule
    readonly property real accessoryHeight: 48       // tab-bar accessory (mini player)
    readonly property real compactRowHeight: 44
    readonly property real rowInset: 16              // text leading inset inside a card / plain row
    readonly property real separatorTrailingInset: 16
    readonly property real indexWidth: 16            // section index column
    readonly property real indexHitWidth: 30         // section index touch strip
    readonly property real indexRowHeight: 14        // per-title pitch of the section index
    readonly property real refreshHoldHeight: 60     // content inset held while refreshing
    readonly property real backSwipeEdge: 20         // edge strip that always starts a back swipe
    readonly property real touchSlop: 10             // movement before a drag claims the touch
    readonly property real edgeFadeExtent: 20        // soft scroll edge effect reaches this far past the chrome
    // Floating surface (bar buttons, tab capsule, toolbar items): no-blur fill, rim, shadow.
    readonly property color surfaceFill: dark ? Qt.rgba(44 / 255, 44 / 255, 48 / 255, 0.86) : Qt.rgba(250 / 255, 250 / 255, 252 / 255, 0.86)
    readonly property color surfaceRim: dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.7)
    readonly property color surfaceShadow: Qt.rgba(0, 0, 0, dark ? 0.35 : 0.10)
    // Large floating bars over scrolling content (tab capsule): opaque, there is no blur to hide text.
    readonly property color barFill: dark ? Qt.rgba(38 / 255, 38 / 255, 42 / 255, 1) : Qt.rgba(250 / 255, 250 / 255, 252 / 255, 1)
    readonly property color surfacePlatter: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.06)
    readonly property color scrollIndicator: dark ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(0, 0, 0, 0.35)
    readonly property color labelOnAccent: accentForeground   // text / glyphs on accent fills (spec name onAccent is a signal-handler name in QML)
    readonly property real rowHeight: 44
    readonly property real tabBarHeight: 49
    // The home indicator and its breathing room at the bottom of the app window (spec 2.3).
    readonly property real safeBottom: 34
    readonly property real insetMargin: 16          // side margin of inset grouped sections
    readonly property real iconTile: 29             // coloured settings-style icon tile in rows
    readonly property color groupedRowBackground: secondaryGroupedBackground
    readonly property color shadow: Qt.rgba(0, 0, 0, dark ? 0.55 : 0.20)
    // Bar backgrounds (nav bar, tab bar): translucent, opaque with Reduce Transparency.
    readonly property color chromeFill: reduceTransparency ? (dark ? _rgb(30, 30, 32) : _rgb(247, 247, 247))
                                                           : (dark ? Qt.rgba(0.11, 0.11, 0.12, 0.94) : Qt.rgba(0.98, 0.98, 0.99, 0.94))
    readonly property color pressedFill: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.07)
    // One physical pixel (spec 2.1): crisp separators at any device pixel ratio.
    readonly property real hairline: 1 / Math.max(1, Qt.application.screens.length > 0 ? Qt.application.screens[0].devicePixelRatio : 2)
    // Snap a coordinate to the physical pixel grid.
    function snap(v) { return Math.round(v / hairline) * hairline }

    // ---- Controls, menus, overlays (kit-controls spec, section 2.1)
    readonly property color controlFill: secondaryFill            // unselected track, segmented background, stepper
    readonly property color thumbColor: "#FFFFFF"                  // switch knob, slider thumb at rest
    readonly property color segmentThumb: dark ? "#636366" : "#FFFFFF"
    // Thumb shadow: two layers (y offset / blur / colour); dark mode multiplies the alpha by 1.6.
    readonly property QtObject thumbShadow: QtObject {
        readonly property real y1: 3
        readonly property real blur1: 8
        readonly property color color1: Qt.rgba(0, 0, 0, theme.dark ? 0.24 : 0.15)
        readonly property real y2: 3
        readonly property real blur2: 1
        readonly property color color2: Qt.rgba(0, 0, 0, theme.dark ? 0.096 : 0.06)
    }
    // Panel shadow (menus, popovers, alerts, floating sheets): y offset / blur / colour.
    readonly property QtObject panelShadow: QtObject {
        readonly property real y: 12
        readonly property real blur: 40
        readonly property color color: Qt.rgba(0, 0, 0, theme.dark ? 0.45 : 0.18)
    }
    readonly property color materialTint: dark ? Qt.rgba(40 / 255, 40 / 255, 42 / 255, 0.78) : Qt.rgba(250 / 255, 250 / 255, 252 / 255, 0.78)
    readonly property color materialFallback: dark ? "#2C2C2E" : "#F2F2F5"
    readonly property color sheetMaterialTint: dark ? Qt.rgba(28 / 255, 28 / 255, 30 / 255, 0.86) : Qt.rgba(248 / 255, 248 / 255, 250 / 255, 0.86)
    readonly property color dimSheet: Qt.rgba(0, 0, 0, dark ? 0.48 : 0.20)
    readonly property color dimAlert: Qt.rgba(0, 0, 0, dark ? 0.48 : 0.20)
    readonly property color dimContextMenu: Qt.rgba(0, 0, 0, dark ? 0.30 : 0.08)
    readonly property color grabber: tertiaryLabel
    readonly property real minHit: 44              // minimum touch target
    readonly property real hysteresis: 10          // movement before a touch becomes a drag
    readonly property real panelRadius: 22         // menus, action panels, popover cards
    readonly property real actionPanelRadius: 26   // action sheet panel (bottom and anchored)
    readonly property real alertRadius: 34
    readonly property real sheetRadius: 32         // floating sheet corners
    readonly property real sheetRadiusLarge: 12    // top corners at the large detent
    // Increase Contrast: borders on thumbs, stronger separators.
    readonly property bool highContrast: increaseContrast
    // The older 51 x 31 switch with a round knob (Toggle.classic follows it).
    readonly property bool classicSwitch: false
}
