// Theme — design tokens for the whole shell. OWNED BY CORE.
// All sizes are logical points (1pt = Session.device.scale physical px; FP4 = 2.75).
// The values follow docs/specs/foundations.md (sections in brackets below).
pragma Singleton
import QtQuick
import QtQuick.Window

QtObject {
    id: theme

    readonly property bool dark: ShellState.darkMode
    // Accessibility > Increase Contrast (settings.json accessibility.increaseContrast), live.
    readonly property bool increaseContrast: LiveSettings.increaseContrast
    readonly property bool reduceTransparency: LiveSettings.reduceTransparency

    // ---------------------------------------------------------------- device [2]
    readonly property var device: Session.device
    readonly property real screenWidth: device.logicalWidth || 393
    readonly property real screenHeight: device.logicalHeight || 851
    readonly property real displayCornerRadius: device.cornerRadius || 0
    // Rect of the camera cutout in screen coordinates (zero-size when none).
    readonly property rect cutout: device.cutout ? Qt.rect(device.cutout.x, device.cutout.y, device.cutout.width, device.cutout.height)
                                                 : Qt.rect(0, 0, 0, 0)
    readonly property real statusBarHeight: device.statusBarHeight || 44
    // Vertical centre of the status bar's content (clock, signal, battery). A device profile
    // may move it (`statusBarContentY`, points from the top of the screen) when its cutout or
    // corners call for it; the default is one point below the middle of the bar.
    readonly property real statusBarContentY: device.statusBarContentY || statusBarHeight / 2 + 1
    readonly property real homeIndicatorHeight: device.homeIndicatorHeight || 21
    // One physical pixel in points (separators, material rims) [2.1]; FP4: 1 / 2.75.
    readonly property real hairline: 1 / Math.max(1, Screen.devicePixelRatio)
    // Snap a coordinate to the physical pixel grid (hairline positions).
    function pixelAlign(v: real): real {
        var dpr = Math.max(1, Screen.devicePixelRatio)
        return Math.round(v * dpr) / dpr
    }
    // Regions UI must keep interactive content out of [2.3]. Bottom: the home indicator plus its air.
    component TSafeArea: QtObject {
        required property real _statusBarHeight
        readonly property real top: _statusBarHeight
        readonly property real bottom: 34
        readonly property real left: 0
        readonly property real right: 0
    }
    readonly property TSafeArea safeArea: TSafeArea { _statusBarHeight: theme.statusBarHeight }
    // Where app windows are placed (below the status bar, above the home indicator zone).
    readonly property rect appArea: Qt.rect(0, statusBarHeight, screenWidth, screenHeight - statusBarHeight)

    // ---------------------------------------------------------------- layout [2.4, 2.6]
    readonly property real margin: 16          // standard screen side margin
    readonly property real insetMargin: screenWidth >= 414 ? 20 : 16   // side inset of inset-grouped cards
    readonly property real cellPadding: screenWidth >= 414 ? 20 : 16   // text inset inside a row or card
    readonly property real readableWidth: 672
    readonly property real minTouchTarget: 44

    // ---------------------------------------------------------------- typography [3]
    // Settings > Display & Brightness > Text Size and Accessibility > Bold Text, live (LiveSettings).
    readonly property real textScale: LiveSettings.textScale      // body ratio, for legacy callers
    readonly property int textStep: LiveSettings.textStep         // 0..11, 3 = Large (default)
    readonly property bool isAccessibilitySize: textStep >= 7     // AX1..AX5: stack horizontal pairs [3.8]
    readonly property bool boldText: LiveSettings.boldText
    readonly property string fontFamily: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "sans-serif"
    readonly property string displayFontFamily: Qt.fontFamilies().indexOf("Inter Display") >= 0 ? "Inter Display" : fontFamily
    readonly property bool hasDisplayCut: displayFontFamily !== fontFamily
    // Inter's tabular figures (clocks, timers, counters): `font.features: Theme.tabularFeatures`.
    readonly property var tabularFeatures: ({ "tnum": 1 })

    // Bold Text raises every weight one step [3.7]. Use for any explicit font.weight.
    function weight(w) {
        if (!boldText)
            return w
        if (w < Font.Normal) return w + 100
        if (w < Font.Medium) return Font.DemiBold
        if (w < Font.Bold) return Font.Bold
        if (w < Font.ExtraBold) return Font.ExtraBold
        return Font.Black
    }
    // Inter's size-dependent tracking curve in points [3.3]; half of it for the Display cut.
    function tracking(size, displayCut) {
        var em = -0.0223 + 0.185 * Math.exp(-0.1745 * size)
        return em * size * (displayCut ? 0.5 : 1)
    }
    // QFont keeps letterSpacing in 1/64 pt and truncates; round instead so the curve value survives.
    function _spacing(v) { return Math.round(v * 64) / 64 }
    // Display cut for 20 pt and up, when installed.
    function familyFor(size) { return size >= 20 ? displayFontFamily : fontFamily }

    // Text styles [3.2]: regular and emphasized weight of each.
    readonly property var _styleWeights: ({
        "largeTitle": [Font.Normal, Font.Bold], "title1": [Font.Normal, Font.Bold], "title2": [Font.Normal, Font.Bold],
        "title3": [Font.Normal, Font.DemiBold], "headline": [Font.DemiBold, Font.DemiBold], "body": [Font.Normal, Font.DemiBold],
        "callout": [Font.Normal, Font.DemiBold], "subheadline": [Font.Normal, Font.DemiBold], "footnote": [Font.Normal, Font.DemiBold],
        "caption1": [Font.Normal, Font.DemiBold], "caption2": [Font.Normal, Font.DemiBold]
    })
    readonly property var textStyles: LiveSettings.textStyles()
    // Size / leading of a style at a step (default: the current step) [3.4].
    function textSize(style, step) { return LiveSettings.textSizeFor(style, step === undefined ? textStep : step) }
    function textLeading(style, step) { return LiveSettings.leadingFor(style, step === undefined ? textStep : step) }
    function _makeFont(size, w, extra) {
        var display = size >= 20 && hasDisplayCut
        var f = { family: display ? displayFontFamily : fontFamily, pixelSize: size, weight: weight(w),
                  letterSpacing: _spacing(tracking(size, display)) }
        if (extra)
            for (var k in extra) f[k] = extra[k]
        return Qt.font(f)
    }
    // A style as {font, leading, size}. options: emphasized, tight (-2 leading), loose (+2),
    // scaled (default true; false = the Large step), capped (stop at xxxLarge, for bar chrome) [3.9].
    function textStyle(style, options) {
        var o = options || {}
        var step = o.scaled === false ? 3 : (o.capped ? Math.min(textStep, 6) : textStep)
        var w = (_styleWeights[style] || _styleWeights.body)[o.emphasized ? 1 : 0]
        var size = textSize(style, step)
        var lead = textLeading(style, step) + (o.tight ? -2 : 0) + (o.loose ? 2 : 0)
        return { font: _makeFont(size, w), leading: lead, size: size }
    }
    // Scale a metric that sits next to text (glyphs, row heights, avatars) with the text step [3.4].
    function scaled(value, style) {
        var s = style || "body"
        return value * textSize(s, textStep) / textSize(s, 3)
    }
    function _style(name, emphasized) { return _makeFont(textSize(name, textStep), _styleWeights[name][emphasized ? 1 : 0]) }

    // Legacy font tokens: names kept; titles are the emphasized (heading) form, the rest regular.
    readonly property font largeTitle: _style("largeTitle", true)
    readonly property font title1: _style("title1", true)
    readonly property font title2: _style("title2", true)
    readonly property font title3: _style("title3", true)
    readonly property font headline: _style("headline", false)
    readonly property font body: _style("body", false)
    readonly property font callout: _style("callout", false)
    readonly property font subheadline: _style("subheadline", false)
    readonly property font footnote: _style("footnote", false)
    readonly property font caption1: _style("caption1", false)
    readonly property font caption2: _style("caption2", false)
    // Regular forms of the title styles (the tokens above are their emphasized forms).
    readonly property font largeTitleRegular: _style("largeTitle", false)
    readonly property font title1Regular: _style("title1", false)
    readonly property font title2Regular: _style("title2", false)
    readonly property font title3Regular: _style("title3", false)
    // Line pitch (baseline to baseline) of each style at the current step [3.5]:
    // Text { lineHeightMode: Text.FixedHeight; lineHeight: Theme.leading.body }
    component TLeading: QtObject {
        required property int _textStep
        readonly property real largeTitle: LiveSettings.leadingFor("largeTitle", _textStep)
        readonly property real title1: LiveSettings.leadingFor("title1", _textStep)
        readonly property real title2: LiveSettings.leadingFor("title2", _textStep)
        readonly property real title3: LiveSettings.leadingFor("title3", _textStep)
        readonly property real headline: LiveSettings.leadingFor("headline", _textStep)
        readonly property real body: LiveSettings.leadingFor("body", _textStep)
        readonly property real callout: LiveSettings.leadingFor("callout", _textStep)
        readonly property real subheadline: LiveSettings.leadingFor("subheadline", _textStep)
        readonly property real footnote: LiveSettings.leadingFor("footnote", _textStep)
        readonly property real caption1: LiveSettings.leadingFor("caption1", _textStep)
        readonly property real caption2: LiveSettings.leadingFor("caption2", _textStep)
    }
    readonly property TLeading leading: TLeading { _textStep: theme.textStep }
    // Fixed shell styles [3.6]: do not follow the text size, do follow Bold Text.
    function _fixedFont(size, w, family, spacing, extra) {
        var f = { family: family || fontFamily, pixelSize: size, weight: weight(w),
                  letterSpacing: _spacing(spacing === undefined ? tracking(size, false) : spacing) }
        if (extra)
            for (var k in extra) f[k] = extra[k]
        return Qt.font(f)
    }
    component TFixedLeading: QtObject {
        readonly property real statusBar: 21
        readonly property real statusBarSmall: 16
        readonly property real iconLabel: 14
        readonly property real badge: 16
        readonly property real tabBarLabel: 12
        readonly property real lockDate: 25
        readonly property real keyboardKey: 28
    }
    component TFixed: QtObject {
        readonly property font statusBar: theme._fixedFont(16, Font.DemiBold)
        readonly property font statusBarSmall: theme._fixedFont(12, Font.DemiBold)
        readonly property font iconLabel: theme._fixedFont(12, Font.Normal)
        readonly property font badge: theme._fixedFont(13, Font.Normal, undefined, 0, { features: theme.tabularFeatures })
        readonly property font tabBarLabel: theme._fixedFont(10, Font.Medium)
        readonly property font lockClock: theme._fixedFont(96, Font.DemiBold, theme.displayFontFamily,
                                                           theme.tracking(96, theme.hasDisplayCut), { features: theme.tabularFeatures })
        readonly property font lockDate: theme._fixedFont(20, Font.DemiBold)
        readonly property font keyboardKey: theme._fixedFont(22, Font.Normal, undefined, 0)
        readonly property font keyboardFunctionKey: theme._fixedFont(16, Font.Normal, undefined, 0)
        readonly property TFixedLeading leading: TFixedLeading {}
    }
    readonly property TFixed fixed: TFixed {}
    // Shell chrome (legacy names, now the fixed styles).
    readonly property font iconLabel: fixed.iconLabel
    readonly property font statusBar: fixed.statusBar
    readonly property font lockClock: fixed.lockClock
    readonly property font lockDate: fixed.lockDate

    // ---------------------------------------------------------------- colors [4]
    // A token's value per appearance and contrast (light, dark, IC light, IC dark).
    function _pick(light, darkV, icLight, icDark) {
        return increaseContrast ? (dark ? icDark : icLight) : (dark ? darkV : light)
    }
    function _rgb(r, g, b, a) { return Qt.rgba(r / 255, g / 255, b / 255, a === undefined ? 1 : a) }

    // Labels [4.2]
    readonly property color label: dark ? "#FFFFFF" : "#000000"
    readonly property color secondaryLabel: _pick(_rgb(60, 60, 67, 0.60), _rgb(235, 235, 245, 0.60), _rgb(60, 60, 67, 0.76), _rgb(235, 235, 245, 0.76))
    readonly property color tertiaryLabel: _pick(_rgb(60, 60, 67, 0.30), _rgb(235, 235, 245, 0.30), _rgb(60, 60, 67, 0.50), _rgb(235, 235, 245, 0.50))
    readonly property color quaternaryLabel: _pick(_rgb(60, 60, 67, 0.18), _rgb(235, 235, 245, 0.16), _rgb(60, 60, 67, 0.30), _rgb(235, 235, 245, 0.28))
    readonly property color placeholderText: tertiaryLabel
    readonly property color link: accent
    // Backgrounds [4.4] (base level; elevated: Theme.bg(name, true) or Theme.elevated.*)
    readonly property color background: dark ? "#000000" : "#FFFFFF"
    readonly property color secondaryBackground: _pick(_rgb(242, 242, 247), _rgb(28, 28, 30), _rgb(235, 235, 240), _rgb(36, 36, 38))
    readonly property color tertiaryBackground: _pick(_rgb(255, 255, 255), _rgb(44, 44, 46), _rgb(255, 255, 255), _rgb(54, 54, 56))
    readonly property color groupedBackground: _pick(_rgb(242, 242, 247), _rgb(0, 0, 0), _rgb(235, 235, 240), _rgb(0, 0, 0))
    readonly property color secondaryGroupedBackground: _pick(_rgb(255, 255, 255), _rgb(28, 28, 30), _rgb(255, 255, 255), _rgb(36, 36, 38))
    readonly property color tertiaryGroupedBackground: _pick(_rgb(242, 242, 247), _rgb(44, 44, 46), _rgb(235, 235, 240), _rgb(54, 54, 56))
    // Elevated backgrounds (sheets, alerts, menus, popovers, switcher cards) [4.6]: only dark differs.
    readonly property QtObject elevated: QtObject {
        readonly property color background: theme._pick(theme._rgb(255, 255, 255), theme._rgb(28, 28, 30), theme._rgb(255, 255, 255), theme._rgb(36, 36, 38))
        readonly property color secondaryBackground: theme._pick(theme._rgb(242, 242, 247), theme._rgb(44, 44, 46), theme._rgb(235, 235, 240), theme._rgb(54, 54, 56))
        readonly property color tertiaryBackground: theme._pick(theme._rgb(255, 255, 255), theme._rgb(58, 58, 60), theme._rgb(255, 255, 255), theme._rgb(68, 68, 70))
        readonly property color groupedBackground: theme._pick(theme._rgb(242, 242, 247), theme._rgb(28, 28, 30), theme._rgb(235, 235, 240), theme._rgb(36, 36, 38))
        readonly property color secondaryGroupedBackground: theme._pick(theme._rgb(255, 255, 255), theme._rgb(44, 44, 46), theme._rgb(255, 255, 255), theme._rgb(54, 54, 56))
        readonly property color tertiaryGroupedBackground: theme._pick(theme._rgb(242, 242, 247), theme._rgb(58, 58, 60), theme._rgb(235, 235, 240), theme._rgb(68, 68, 70))
    }
    readonly property var backgroundNames: ["background", "secondaryBackground", "tertiaryBackground", "groupedBackground",
                                            "secondaryGroupedBackground", "tertiaryGroupedBackground"]
    // Background by name ("secondaryGrouped" or "secondaryGroupedBackground") and level:
    //   color: Theme.bg("secondaryGrouped", Elevation.elevated)
    function bg(name, isElevated) {
        var n = name.indexOf("ackground") > 0 ? name : (name === "" || name === "system" ? "background" : name + "Background")
        var src = isElevated ? elevated : theme
        return src[n] !== undefined ? src[n] : src.background
    }
    // Fills [4.3] (IC: alpha x1.5)
    readonly property real _fillBoost: increaseContrast ? 1.5 : 1.0
    readonly property color fill: dark ? _rgb(120, 120, 128, 0.36 * _fillBoost) : _rgb(120, 120, 128, 0.20 * _fillBoost)
    readonly property color secondaryFill: dark ? _rgb(120, 120, 128, 0.32 * _fillBoost) : _rgb(120, 120, 128, 0.16 * _fillBoost)
    readonly property color tertiaryFill: dark ? _rgb(118, 118, 128, 0.24 * _fillBoost) : _rgb(118, 118, 128, 0.12 * _fillBoost)
    readonly property color quaternaryFill: dark ? _rgb(118, 118, 128, 0.18 * _fillBoost) : _rgb(116, 116, 128, 0.08 * _fillBoost)
    // Separators [4.5]: always one hairline thick.
    readonly property color separator: _pick(_rgb(60, 60, 67, 0.29), _rgb(84, 84, 88, 0.60), _rgb(60, 60, 67, 0.55), _rgb(84, 84, 88, 0.90))
    readonly property color opaqueSeparator: _pick(_rgb(198, 198, 200), _rgb(56, 56, 58), _rgb(160, 160, 164), _rgb(84, 84, 88))
    // Content that sits on wallpaper/materials in the shell is always light-on-dark [4.8].
    readonly property color onWallpaper: "#FFFFFF"
    readonly property color onWallpaperSecondary: Qt.rgba(1, 1, 1, 0.72)
    // Legibility shadow for text on the wallpaper (lock clock, icon labels).
    component TWallpaperTextShadow: QtObject {
        readonly property color color: Qt.rgba(0, 0, 0, 0.30)
        readonly property real blur: 8
        readonly property real offsetY: 0
    }
    readonly property TWallpaperTextShadow wallpaperTextShadow: TWallpaperTextShadow {}

    // System palette [4.7]
    readonly property color red: _pick(_rgb(255, 56, 60), _rgb(255, 66, 69), _rgb(233, 21, 45), _rgb(255, 97, 101))
    readonly property color orange: _pick(_rgb(255, 141, 40), _rgb(255, 146, 48), _rgb(197, 83, 0), _rgb(255, 160, 86))
    readonly property color yellow: _pick(_rgb(255, 204, 0), _rgb(255, 214, 0), _rgb(161, 106, 0), _rgb(254, 223, 67))
    readonly property color green: _pick(_rgb(52, 199, 89), _rgb(48, 209, 88), _rgb(0, 137, 50), _rgb(74, 217, 104))
    readonly property color mint: _pick(_rgb(0, 200, 179), _rgb(0, 218, 195), _rgb(0, 133, 117), _rgb(84, 223, 203))
    readonly property color teal: _pick(_rgb(0, 195, 208), _rgb(0, 210, 224), _rgb(0, 129, 152), _rgb(59, 221, 236))
    readonly property color cyan: _pick(_rgb(0, 192, 232), _rgb(60, 211, 254), _rgb(0, 126, 174), _rgb(109, 217, 255))
    readonly property color blue: _pick(_rgb(0, 136, 255), _rgb(0, 145, 255), _rgb(30, 110, 244), _rgb(92, 184, 255))
    readonly property color indigo: _pick(_rgb(97, 85, 245), _rgb(109, 124, 255), _rgb(86, 74, 222), _rgb(167, 170, 255))
    readonly property color purple: _pick(_rgb(203, 48, 224), _rgb(219, 52, 242), _rgb(176, 47, 194), _rgb(234, 141, 255))
    readonly property color pink: _pick(_rgb(255, 45, 85), _rgb(255, 55, 95), _rgb(231, 18, 77), _rgb(255, 138, 196))
    readonly property color brown: _pick(_rgb(172, 127, 94), _rgb(183, 138, 102), _rgb(149, 109, 81), _rgb(219, 166, 121))
    readonly property color gray: _pick(_rgb(142, 142, 147), _rgb(142, 142, 147), _rgb(108, 108, 112), _rgb(174, 174, 178))
    readonly property color gray2: _pick(_rgb(174, 174, 178), _rgb(99, 99, 102), _rgb(142, 142, 147), _rgb(124, 124, 128))
    readonly property color gray3: _pick(_rgb(199, 199, 204), _rgb(72, 72, 74), _rgb(174, 174, 178), _rgb(84, 84, 86))
    readonly property color gray4: _pick(_rgb(209, 209, 214), _rgb(58, 58, 60), _rgb(188, 188, 192), _rgb(68, 68, 70))
    readonly property color gray5: _pick(_rgb(229, 229, 234), _rgb(44, 44, 46), _rgb(216, 216, 220), _rgb(54, 54, 56))
    readonly property color gray6: _pick(_rgb(242, 242, 247), _rgb(28, 28, 30), _rgb(235, 235, 240), _rgb(36, 36, 38))
    // Semantic roles. accent follows Settings > Display > Accent (appearance.accent).
    readonly property var accentNames: ["blue", "purple", "pink", "red", "orange", "yellow", "green", "gray"]
    readonly property string accentName: LiveSettings.accent
    readonly property color accent: accentNames.indexOf(accentName) >= 0 ? theme[accentName] : blue
    readonly property color destructive: red
    readonly property color success: green
    readonly property color warning: orange
    // Glyph/text on a filled accent shape: black on the light yellow fill, else white.
    // Read-only by convention. A name starting with "on" + capital is taken for a signal handler,
    // so an initializer here is dropped (the colour stayed the invalid default, #000000): the
    // binding is installed in Component.onCompleted instead.
    property color onAccent
    function _onAccentColor(): string { return accentName === "yellow" && !dark ? "#000000" : "#FFFFFF" }
    Component.onCompleted: onAccent = Qt.binding(_onAccentColor)

    // Control Center / toggles
    readonly property color tileOff: Qt.rgba(1, 1, 1, dark ? 0.12 : 0.16)
    readonly property color tileOn: "#FFFFFF"
    readonly property color tileGlyphOff: "#FFFFFF"
    readonly property color tileGlyphOn: "#000000"
    readonly property color switchOn: green
    readonly property color dimmer: Qt.rgba(0, 0, 0, 0.35)
    // Dimming layers [5.6]
    readonly property QtObject dim: QtObject {
        readonly property color modal: Qt.rgba(0, 0, 0, theme.dark ? 0.48 : 0.20)
        readonly property color menu: Qt.rgba(0, 0, 0, theme.dark ? 0.30 : 0.10)
        readonly property color clearGlass: Qt.rgba(0, 0, 0, 0.35)
        // Pressed app icon: black veil masked to the tile [7.5].
        readonly property color iconPressed: Qt.rgba(0, 0, 0, 0.30)
    }
    // Elevation shadows [6.4] {offsetY, blur, color}; dark adds a hairline rim (shadow.rim) instead.
    component TShadow: QtObject {
        required property bool _dark
        readonly property var card: ({ offsetY: 1, blur: 4, color: Qt.rgba(0, 0, 0, _dark ? 0.45 : 0.06) })
        readonly property var raised: ({ offsetY: 4, blur: 16, color: Qt.rgba(0, 0, 0, _dark ? 0.45 : 0.12) })
        readonly property var menu: ({ offsetY: 8, blur: 32, color: Qt.rgba(0, 0, 0, _dark ? 0.45 : 0.18) })
        readonly property var lifted: ({ offsetY: 16, blur: 40, color: Qt.rgba(0, 0, 0, _dark ? 0.45 : 0.25) })
        readonly property color rim: _dark ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
    }
    readonly property TShadow shadow: TShadow { _dark: theme.dark }

    // ---------------------------------------------------------------- materials [5.2]
    // Used by Material { kind: "regular" }. tint is mixed over the blurred backdrop; fallback is the
    // translucent stand-in on the software renderer; solid is the opaque Reduce Transparency colour.
    // With Increase Contrast tints gain +0.15 alpha (max 0.95) and Material draws a hairline border.
    function _tint(c) { return increaseContrast ? Qt.rgba(c.r, c.g, c.b, Math.min(0.95, c.a + 0.15)) : c }
    readonly property var materials: ({
        "ultraThin": { blur: 0.65, saturation: 0.25, tint: _tint(dark ? Qt.rgba(0.08, 0.08, 0.09, 0.30) : Qt.rgba(1, 1, 1, 0.30)), fallback: dark ? Qt.rgba(0.11, 0.11, 0.12, 0.60) : Qt.rgba(0.95, 0.95, 0.97, 0.60), solid: dark ? _rgb(28, 28, 30) : _rgb(242, 242, 247), darkStyle: dark },
        "thin":      { blur: 0.80, saturation: 0.30, tint: _tint(dark ? Qt.rgba(0.10, 0.10, 0.11, 0.45) : Qt.rgba(1, 1, 1, 0.45)), fallback: dark ? Qt.rgba(0.12, 0.12, 0.13, 0.72) : Qt.rgba(0.96, 0.96, 0.98, 0.72), solid: dark ? _rgb(28, 28, 30) : _rgb(242, 242, 247), darkStyle: dark },
        "regular":   { blur: 1.00, saturation: 0.35, tint: _tint(dark ? Qt.rgba(0.11, 0.11, 0.12, 0.62) : Qt.rgba(0.98, 0.98, 0.99, 0.62)), fallback: dark ? Qt.rgba(0.13, 0.13, 0.14, 0.85) : Qt.rgba(0.97, 0.97, 0.98, 0.85), solid: dark ? _rgb(36, 36, 38) : _rgb(248, 248, 250), darkStyle: dark },
        "thick":     { blur: 1.00, saturation: 0.35, tint: _tint(dark ? Qt.rgba(0.11, 0.11, 0.12, 0.80) : Qt.rgba(0.98, 0.98, 0.99, 0.80)), fallback: dark ? Qt.rgba(0.13, 0.13, 0.14, 0.93) : Qt.rgba(0.97, 0.97, 0.98, 0.93), solid: dark ? _rgb(36, 36, 38) : _rgb(248, 248, 250), darkStyle: dark },
        "chrome":    { blur: 1.00, saturation: 0.40, tint: _tint(dark ? Qt.rgba(0.14, 0.14, 0.15, 0.70) : Qt.rgba(0.96, 0.96, 0.97, 0.70)), fallback: dark ? Qt.rgba(0.15, 0.15, 0.16, 0.90) : Qt.rgba(0.95, 0.95, 0.96, 0.90), solid: dark ? _rgb(30, 30, 32) : _rgb(247, 247, 247), darkStyle: dark },
        // Overlays on top of the whole screen (Control Center, folders, switcher):
        // a dark, strongly blurred veil regardless of appearance.
        "overlay":   { blur: 1.00, saturation: 0.40, tint: _tint(Qt.rgba(0.04, 0.04, 0.06, 0.38)), fallback: Qt.rgba(0.06, 0.06, 0.08, 0.78), solid: _rgb(16, 16, 20), darkStyle: true },
        "dock":      { blur: 1.00, saturation: 0.40, tint: _tint(dark ? Qt.rgba(0.20, 0.20, 0.22, 0.38) : Qt.rgba(1, 1, 1, 0.26)), fallback: dark ? Qt.rgba(0.20, 0.20, 0.22, 0.75) : Qt.rgba(1, 1, 1, 0.55), solid: dark ? _rgb(44, 44, 46) : _rgb(229, 229, 234), darkStyle: dark }
    })
    // Blur range in points (Theme.glass and the materials are tuned against it).
    readonly property real blurMax: 64
    // Blur Quality (Settings > Display & Brightness, LiveSettings.blurQuality). "efficient" (default)
    // captures and blurs at half a pixel per point and snapshots the underlay (re-captured when a
    // veil shows and when the screen behind it changes, never on a timer); "full" is one pixel per
    // point and live captures. The blur radius in points is blurMax either way: efficient runs the
    // MultiEffect on a proxy item blurProxyScale times the size with blurMax scaled by the same
    // factor (the passes' resolution follows the item's size in points, not the capture's texture).
    readonly property bool blurEfficient: LiveSettings.blurQuality !== "full"
    readonly property real blurTexScale: blurEfficient ? 0.5 : 1.0
    // Proxy scale k of the blur passes: the first blur level is blurLevelTexelsPerPoint (1) texel
    // per point (k = 0.36 on the phone at 2.75x, 0.5 at 2x, 1 at 1x). Lower (0.5 per point, k =
    // 0.18 on the phone) leaves a ghosted, readable copy of text behind the veil (seen at 2.75x
    // over the notes app; Kit measured the same, see KitTheme), so 1 per point is the floor.
    readonly property real blurLevelTexelsPerPoint: 1
    readonly property real blurProxyScale: blurEfficient ? Math.min(1, blurLevelTexelsPerPoint / Math.max(1, Screen.devicePixelRatio)) : 1
    // blurMax for a proxy: same radius in points and the same look as full's m. The levels of a
    // smaller proxy spread less per step, hence the gain (fitted against full at 2x and 2.75x).
    readonly property real blurProxyGain: 4 / 3
    function blurProxyMax(m: real): real { return blurProxyScale >= 1 ? m : m * blurProxyScale * blurProxyGain }
    readonly property bool blurSnapshot: blurEfficient
    readonly property int blurSettleMs: 350     // re-capture this long after the underlay last changed
    // Texture size for capturing an item of w x h points that is blurred anyway.
    function blurTexSize(w: real, h: real): size { return Qt.size(Math.max(1, Math.ceil(w * blurTexScale)), Math.max(1, Math.ceil(h * blurTexScale))) }
    // Increase Contrast border of materials (one hairline inside the shape).
    function materialBorder(darkStyle: bool): color { return darkStyle ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(0, 0, 0, 0.20) }

    // Vibrancy [5.3]: labels, fills and separators drawn on a material. Pick the set by the material's
    // appearance: `Theme.vibrantFor(material.darkStyle)`; Theme.vibrant follows the current appearance.
    function _vibrantSet(darkStyle, ic) {
        var w = darkStyle ? 1 : 0
        return {
            label: Qt.rgba(w, w, w, ic ? 1.0 : (darkStyle ? 0.96 : 0.85)),
            secondaryLabel: Qt.rgba(w, w, w, ic ? 0.80 : (darkStyle ? 0.60 : 0.50)),
            tertiaryLabel: Qt.rgba(w, w, w, ic ? 0.60 : (darkStyle ? 0.36 : 0.30)),
            quaternaryLabel: Qt.rgba(w, w, w, darkStyle ? 0.22 : 0.18),     // not on ultraThin/thin
            fill: Qt.rgba(w, w, w, darkStyle ? 0.20 : 0.12),
            secondaryFill: Qt.rgba(w, w, w, darkStyle ? 0.14 : 0.08),
            tertiaryFill: Qt.rgba(w, w, w, darkStyle ? 0.10 : 0.05),
            separator: Qt.rgba(w, w, w, darkStyle ? 0.18 : 0.12)
        }
    }
    readonly property var vibrantDark: _vibrantSet(true, increaseContrast)
    readonly property var vibrantLight: _vibrantSet(false, increaseContrast)
    readonly property var vibrant: dark ? vibrantDark : vibrantLight
    function vibrantFor(darkStyle) { return darkStyle ? vibrantDark : vibrantLight }

    // ---------------------------------------------------------------- Glass [5.4]
    component TGlass: QtObject {
        readonly property real blur: 6                       // backdrop blur, pt
        readonly property real clearBlur: 2
        readonly property real saturation: 0.2
        readonly property real lens: 6                       // max displacement in the rim band, pt
        readonly property real clearLens: 3
        readonly property real rimBand: 10                   // max width of the lensing band, pt
        readonly property color lightTint: Qt.rgba(1, 1, 1, 0.40)
        readonly property color lightTintBusy: Qt.rgba(1, 1, 1, 0.62)
        readonly property color darkTint: Qt.rgba(30 / 255, 30 / 255, 32 / 255, 0.45)
        readonly property color darkTintBusy: Qt.rgba(30 / 255, 30 / 255, 32 / 255, 0.66)
        readonly property color clearTint: Qt.rgba(1, 1, 1, 0.08)
        readonly property color lightContent: Qt.rgba(0, 0, 0, 0.85)
        readonly property color darkContent: Qt.rgba(1, 1, 1, 0.96)
        readonly property real pressScale: 1.06              // elements <= 60 pt
        readonly property real pressScaleBar: 1.02
        readonly property real darkBelow: 0.40               // adaptive flip thresholds (luminance)
        readonly property real lightAbove: 0.55
        readonly property int flipDelay: 120                 // ms below/above the threshold before flipping
        readonly property real adaptiveMaxHeight: 120
        // Software renderer / no blur: near-opaque stand-ins so content stays readable.
        readonly property color lightFallback: Qt.rgba(0.97, 0.97, 0.98, 0.82)
        readonly property color darkFallback: Qt.rgba(30 / 255, 30 / 255, 32 / 255, 0.86)
        readonly property color clearFallback: Qt.rgba(0, 0, 0, 0.25)
        readonly property color rim: Qt.rgba(1, 1, 1, 0.45)         // specular rim (hairline)
        readonly property color clearRim: Qt.rgba(1, 1, 1, 0.35)
        readonly property color glow: Qt.rgba(1, 1, 1, 0.20)        // touch glow
        readonly property real glowRadius: 66                        // 1.5 x a 44 pt finger
        readonly property real shadowOffsetY: 2
        readonly property real shadowBlur: 12
        readonly property color shadow: Qt.rgba(0, 0, 0, 0.08)
        readonly property color clearShadow: Qt.rgba(0, 0, 0, 0.12)
        readonly property real tintedAlpha: 0.85
    }
    readonly property TGlass glass: TGlass {}

    // ---------------------------------------------------------------- shape [6]
    component TRadius: QtObject {
        required property real _displayCornerRadius
        readonly property real small: 8
        readonly property real medium: 12
        readonly property real large: 20
        readonly property real xlarge: 28
        readonly property real tile: 20         // Control Center tiles
        readonly property real widget: 22
        readonly property real banner: 24
        readonly property real groupedCard: 26  // inset-grouped list sections (continuous)
        readonly property real alert: 30
        readonly property real menu: 22         // context menus, action sheet groups
        // Sheets: concentric with the display; 28 floating (8 pt inset), the display radius at the large detent.
        readonly property real sheet: concentric(_displayCornerRadius > 0 ? _displayCornerRadius : 36, 8, 28)
        readonly property real sheetLarge: _displayCornerRadius > 0 ? _displayCornerRadius : 36
        readonly property real dock: concentric(_displayCornerRadius > 0 ? _displayCornerRadius : 36, 8, 26)
        readonly property real folder: 32
        readonly property real card: _displayCornerRadius > 0 ? _displayCornerRadius : 32   // switcher cards
        function icon(size: real): real { return size * 0.225 }
        function capsule(h: real): real { return h / 2 }
        // Nested shapes share a centre: inner = outer - inset, never below `fallback` [6.2].
        function concentric(outerRadius: real, inset: real, fallback: real): real { return Math.max(isNaN(fallback) ? 0 : fallback, outerRadius - inset) }
    }
    readonly property TRadius radius: TRadius { _displayCornerRadius: theme.displayCornerRadius }

    // ---------------------------------------------------------------- spacing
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

    // ---------------------------------------------------------------- icons
    component TIconSize: QtObject {
        readonly property real app: 60          // home screen grid
        readonly property real dock: 60
        readonly property real folderMini: 14
        readonly property real appLibrary: 48
        readonly property real statusBar: 17
        readonly property real tileGlyph: 24
        readonly property real small: 20
        readonly property real medium: 28
        readonly property real large: 44
        readonly property real search: 48
        readonly property real switcherHeader: 32
    }
    readonly property TIconSize iconSize: TIconSize {}
    // Home screen reference grid (homescreen spec 2.2): 4 x 6 cells of 60 pt icons.
    component TGrid: QtObject {
        required property real _displayCornerRadius
        required property TIconSize _iconSize
        required property TRadius _radius
        required property real _screenHeight
        required property real _screenWidth
        required property QtObject _spacing
        readonly property int columns: 4
        // Rows per page: 6 on the reference. A screen too short to hold six rows between the first
        // row and the search pill drops to five, then four (the large widget spans four rows, so
        // never fewer); on those the row pitch shrinks first, down to minRowPitch, before a row goes.
        readonly property int maxRows: 6
        readonly property int minRows: 4
        readonly property real minRowPitch: 84
        readonly property real maxRowPitch: 98
        // Icon top to the bottom of its label, and the room kept between a label and the pill.
        readonly property real cellExtent: _iconSize.app + labelGap + 14
        readonly property real gridBottom: pageControlY - 6
        readonly property int rows: {
            for (let n = maxRows; n > minRows; --n)
                if ((gridBottom - top - cellExtent) / (n - 1) >= minRowPitch)
                    return n
            return minRows
        }
        readonly property int dockSlots: 4
        // 90 pt on the reference width; narrower screens (below ~362 pt) pull the columns together so
        // the outer icons keep a 16 pt margin instead of leaving the screen.
        readonly property real columnPitch: Math.min(90, (_screenWidth - _iconSize.app - 2 * _spacing.l) / (columns - 1))
        readonly property real rowPitch: Math.max(_iconSize.app + labelGap + 14,
                                                  Math.min(maxRowPitch, (gridBottom - top - cellExtent) / (rows - 1)))
        readonly property real firstColumnX: (_screenWidth - 3 * columnPitch - _iconSize.app) / 2   // 31.5 at 393 wide
        readonly property real widgetOverhang: 4
        readonly property real labelGap: 5                       // icon bottom to label top
        readonly property real labelMaxWidth: columnPitch - 10
        // Home screen geometry.
        readonly property real cellGap: _spacing.l                                 // gap between widgets (WidgetFrame)
        readonly property real top: 72                                                  // first icon top
        readonly property real rowHeight: rowPitch
        readonly property real dockHeight: 92                                            // dock platter
        readonly property real dockInset: 12                                             // platter distance to the screen edges
        readonly property real dockY: _screenHeight - dockInset - dockHeight          // 747 on the FP4
        readonly property real dockWidth: _screenWidth - 2 * dockInset
        readonly property real dockRadius: _radius.concentric(_displayCornerRadius, dockInset, 26)
        readonly property real pageControlY: Math.min(700, dockY - 47)               // 700 on the reference height
        readonly property real editBarY: 50
        readonly property real cellWidth: columnPitch
        // Drag-to-flip zone at each screen edge (45 % of a column).
        readonly property real edgeZone: cellWidth * 0.45
        function columnX(col: real): real { return firstColumnX + col * columnPitch }
        function rowY(row: real): real { return top + row * rowPitch }
        // Widget rect for (col, row) spanning (w, h) cells.
        function widgetRect(col: real, row: real, w: real, h: real): rect {
            return Qt.rect(columnX(col) - widgetOverhang, rowY(row),
                           (w - 1) * columnPitch + _iconSize.app + 2 * widgetOverhang,
                           (h - 1) * rowPitch + _iconSize.app)
        }
        // "small" 158 x 158, "medium" 338 x 158, "large" 338 x 354.
        function widgetSize(size: var): var {
            var c = size === "small" ? [2, 2] : size === "large" ? [4, 4] : [4, 2]
            var r = widgetRect(0, 0, c[0], c[1])
            return Qt.size(r.width, r.height)
        }
    }
    readonly property TGrid grid: TGrid { _displayCornerRadius: theme.displayCornerRadius; _iconSize: theme.iconSize; _radius: theme.radius; _screenHeight: theme.screenHeight; _screenWidth: theme.screenWidth; _spacing: theme.spacing }
    component TFolder: QtObject {
        required property TIconSize _iconSize
        required property QtObject _spacing
        readonly property int columns: 3
        readonly property real cellWidth: _iconSize.app + _spacing.xxxl - _spacing.xxs
        readonly property real cellHeight: _iconSize.app + _spacing.xxxl + _spacing.s
        readonly property real padding: _spacing.xl
        readonly property real paddingX: _spacing.xl
        readonly property real paddingTop: _spacing.xl
        readonly property real paddingBottom: _spacing.m
        // Open folder panel (homescreen spec 7.3).
        readonly property real panel: 312
        readonly property real columnPitch: 92
        readonly property real rowPitch: 98
        readonly property real radius: 38
        readonly property int appsPerPage: 9
    }
    readonly property TFolder folder: TFolder { _iconSize: theme.iconSize; _spacing: theme.spacing }
    // Unread-count bubble on app icons.
    component TBadge: QtObject {
        required property color _red
        readonly property real height: 22
        readonly property real padding: 6
        readonly property real borderWidth: 1.5
        readonly property real fontSize: 13
        readonly property color fill: _red
        readonly property color border: Qt.rgba(0, 0, 0, 0.12)
        readonly property color text: "white"
    }
    readonly property TBadge badge: TBadge { _red: theme.red }
    // Translucent cards and pills on the dark veil (notification cards, lock screen).
    component TVeil: QtObject {
        readonly property color card: Qt.rgba(1, 1, 1, 0.16)
        readonly property color cardEdge: Qt.rgba(1, 1, 1, 0.12)
        readonly property color cardPeek: Qt.rgba(1, 1, 1, 0.11)
        readonly property color cardPeekEdge: Qt.rgba(1, 1, 1, 0.08)
        readonly property color pill: Qt.rgba(1, 1, 1, 0.20)
        readonly property color grabber: Qt.rgba(1, 1, 1, 0.55)
        readonly property color onAccent: "white"
        readonly property real appTile: 38
        readonly property real thumbnail: 44
        readonly property real pillHeight: 30
    }
    readonly property TVeil veil: TVeil {}
    // Phone call UI.
    component TCall: QtObject {
        readonly property real buttonSize: 72
        readonly property real avatarSize: 120
        readonly property real avatarGlyph: 56
        readonly property real pillHeight: 56
        readonly property real sliderHeight: 72
    }
    readonly property TCall call: TCall {}
    // Control Center grid (overlays spec 4.3): 68 pt unit, 16 pt gaps.
    component TCc: QtObject {
        required property bool _dark
        required property color _fill
        readonly property real unit: 68
        readonly property real gap: 16
        readonly property real moduleRadius: 34
        readonly property real buttonRadius: 30
        readonly property color controlFill: _fill
        readonly property color thumbShadow: Qt.rgba(0, 0, 0, _dark ? 0.40 : 0.15)
    }
    readonly property TCc cc: TCc { _dark: theme.dark; _fill: theme.fill }
    // Controls shared with the Kit (kit-controls spec 2.1).
    readonly property color controlFill: dark ? Qt.rgba(120 / 255, 120 / 255, 128 / 255, 0.32) : Qt.rgba(120 / 255, 120 / 255, 128 / 255, 0.16)
    readonly property color thumbShadow: Qt.rgba(0, 0, 0, dark ? 0.40 : 0.15)
    // On-screen keyboard (keyboard spec 2.3).
    component TKeyboard: QtObject {
        required property bool _dark
        readonly property color background: _dark ? Qt.rgba(43 / 255, 43 / 255, 43 / 255, 1) : Qt.rgba(209 / 255, 211 / 255, 217 / 255, 1)
        readonly property color key: _dark ? "#404040" : "#FFFFFF"
        readonly property color keyPressed: _dark ? "#6A6A6A" : "#C9CCD2"
        readonly property color functionKey: _dark ? "#2C2C2C" : "#ABB0BA"
        readonly property color keyLabel: _dark ? "#FFFFFF" : "#000000"
        readonly property real keyHeight: 42
        readonly property real keyRadius: 7
    }
    readonly property TKeyboard keyboard: TKeyboard { _dark: theme.dark }
    // Night shift: a warm wash over everything (Display.nightShift).
    readonly property color nightShiftTint: Qt.rgba(1.0, 0.62, 0.2, 0.14)

    // ---------------------------------------------------------------- gestures
    component TEdge: QtObject {
        required property real _statusBarHeight
        readonly property real bottom: 30       // home indicator zone height (gesture spec 2.1: covers the FP4 bezel start)
        readonly property real top: _statusBarHeight
        readonly property real side: 16
        readonly property real dragThreshold: 6
        // Late start above the bottom strip (EdgeSwipeArea.lateZone): extra depth, and the quick
        // upward start a press there needs (lateMinDistance up at lateMinSpeed or faster, sideways
        // at most lateSideRatio of it). Trade-off (gestures-home-bar.md 7.1): the speed gate keeps a
        // list scroll that starts near the bottom of an app with the app; a slower bezel swipe that
        // the panel first reports above the strip stays with the app too.
        readonly property real lateZone: 24
        readonly property real lateMinDistance: 30
        readonly property real lateMinSpeed: 500       // pt/s upward: a bezel swipe, not a scroll flick
        readonly property real lateWindowMs: lateMinDistance * 1000 / lateMinSpeed   // 60 ms
        readonly property real lateSideRatio: 2.75     // 70 degrees off vertical: a thumb swipes at any angle
        // Release rules shared by the bottom-edge sheets (home gesture: SheetGesture; lock screen:
        // UnlockRule; gestures-home-bar.md 7.3 and 7.5). A graze: a light flick from the bezel of at
        // least grazeMinDistance at grazeMinVelocity, no flatter than sideCone (|lateral| <= sideCone x
        // up), goes up. A release flatter than sideCone is "mostly sideways" (2.0: 63 degrees off
        // vertical). Going up needs at least flickMinTravel; moving down faster than backVelocity
        // (pt/s, up positive) always goes back.
        readonly property real grazeMinDistance: 8
        readonly property real grazeMinVelocity: 250
        readonly property real sideCone: 2.0
        readonly property real flickMinTravel: 24
        readonly property real backVelocity: -250
        // A light graze (the finger leaves the glass after a short stroke): from the late zone,
        // lateFastDistance pt up at lateFastSpeed pt/s (measured from the press) is already a bezel swipe.
        // Above a scroll flick's start (300 pt/s), so scrolling near the bottom stays with the app.
        readonly property real lateFastDistance: 12
        readonly property real lateFastSpeed: 400
        // One 60 Hz touch report: the shortest time a stroke is assumed to have taken, and the longest
        // total contact for which distance / time since the press stands in for a missing velocity slope.
        readonly property real reportMs: 16
        readonly property real grazeMaxMs: 100
        // Touch resampling (TouchResampler): finger-following positions are read from the touch
        // reports at (frame time - resampleOffsetMs); false = the newest report. Velocity is unaffected.
        // Off in mock mode (tests, tessera-shot, dev runs): synthetic strokes have no device report
        // timing, and tests assert the exact position under the finger. TESSERA_TOUCH_RESAMPLE=1/0
        // forces it; tests set TouchTune.force = 1 (and back to -1). EdgeSwipeArea.resample
        // overrides it per area.
        readonly property bool resample: TouchTune.resample
        readonly property real resampleOffsetMs: 5
        readonly property real resampleMaxExtrapolationMs: 8
    }
    readonly property TEdge edge: TEdge { _statusBarHeight: theme.statusBarHeight }
}
