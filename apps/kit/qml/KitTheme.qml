// KitTheme - design tokens for Tessera apps. Light/dark follows the shell.
//
// The block between the @shared-tokens markers is a verbatim copy of lines of
// modules/core/qml/Theme.qml (apps must not link the compositor core). The ctest
// kit.token_sync fails when the two drift apart: change tokens in Theme.qml
// first, then copy the line here.
//
// The block holds the foundations colour set (Increase Contrast, elevated backgrounds, accent),
// the Inter type ramp helpers and font tokens, and spacing. Below it: the Kit's text-size table
// access (KitSettings), text styles, shape tokens and Kit-only metrics.
pragma Singleton
import QtQuick

QtObject {
    id: theme

    readonly property bool dark: KitSettings.dark
    // Accessibility display options (settings.json, live).
    readonly property bool increaseContrast: KitSettings.increaseContrast
    readonly property bool reduceTransparency: KitSettings.reduceTransparency
    // display.blurQuality: "efficient" (default) or "full". Efficient blur captures and blurs at
    // blurTextureScale texels per point, with the same visual radius as full.
    readonly property string blurQuality: KitSettings.blurQuality
    readonly property bool blurEfficient: blurQuality !== "full"
    readonly property real blurTextureScale: 0.5
    // The blur passes themselves run on a proxy item blurProxyScale(dpr) times the panel's size
    // (scaled back up): its first blur level is blurLevelTexelsPerPoint (1) texel per point, i.e. a
    // proxy of 0.36 x the size on the phone (dpr 2.75), 0.5 x at dpr 2: 7x / 4x fewer texels per
    // blur level than full. Going lower (0.5 per point) makes MultiEffect leave a ghosted, readable
    // copy of text behind the blur whatever blurMax is (measured on scenes/Blur.qml and the context
    // menu), so 1 per point is the floor. Full uses blurMaxFull (48); with the proxy at scale k
    // the blurMax that gives the same radius in points and the same look is 64 k (RMSE vs full
    // 0.004 at dpr 2; 28 / 32 at dpr 1 / 2 were the swept optima).
    readonly property int blurMaxFull: 48
    readonly property real blurLevelTexelsPerPoint: 1
    function blurProxyMax(k) { return k >= 1 ? blurMaxFull : 64 * k }
    function blurProxyScale(dpr) { return Math.min(1, blurLevelTexelsPerPoint / Math.max(1, dpr)) }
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
    // ---- colours: one value per appearance and contrast (light, dark, IC light, IC dark)
    function _pick(light, darkV, icLight, icDark) {
        return increaseContrast ? (dark ? icDark : icLight) : (dark ? darkV : light)
    }
    function _rgb(r, g, b, a) { return Qt.rgba(r / 255, g / 255, b / 255, a === undefined ? 1 : a) }
    // labels (spec 4.2)
    readonly property color label: dark ? "#FFFFFF" : "#000000"
    readonly property color secondaryLabel: _pick(_rgb(60, 60, 67, 0.60), _rgb(235, 235, 245, 0.60), _rgb(60, 60, 67, 0.76), _rgb(235, 235, 245, 0.76))
    readonly property color tertiaryLabel: _pick(_rgb(60, 60, 67, 0.30), _rgb(235, 235, 245, 0.30), _rgb(60, 60, 67, 0.50), _rgb(235, 235, 245, 0.50))
    readonly property color quaternaryLabel: _pick(_rgb(60, 60, 67, 0.18), _rgb(235, 235, 245, 0.16), _rgb(60, 60, 67, 0.30), _rgb(235, 235, 245, 0.28))
    readonly property color placeholderText: tertiaryLabel
    readonly property color link: accent
    // backgrounds (4.4), base level; elevated: bg(name, true) or elevated.*
    readonly property color background: dark ? "#000000" : "#FFFFFF"
    readonly property color secondaryBackground: _pick(_rgb(242, 242, 247), _rgb(28, 28, 30), _rgb(235, 235, 240), _rgb(36, 36, 38))
    readonly property color tertiaryBackground: _pick(_rgb(255, 255, 255), _rgb(44, 44, 46), _rgb(255, 255, 255), _rgb(54, 54, 56))
    readonly property color groupedBackground: _pick(_rgb(242, 242, 247), _rgb(0, 0, 0), _rgb(235, 235, 240), _rgb(0, 0, 0))
    readonly property color secondaryGroupedBackground: _pick(_rgb(255, 255, 255), _rgb(28, 28, 30), _rgb(255, 255, 255), _rgb(36, 36, 38))
    readonly property color tertiaryGroupedBackground: _pick(_rgb(242, 242, 247), _rgb(44, 44, 46), _rgb(235, 235, 240), _rgb(54, 54, 56))
    readonly property QtObject elevated: QtObject {
        readonly property color background: theme._pick(theme._rgb(255, 255, 255), theme._rgb(28, 28, 30), theme._rgb(255, 255, 255), theme._rgb(36, 36, 38))
        readonly property color secondaryBackground: theme._pick(theme._rgb(242, 242, 247), theme._rgb(44, 44, 46), theme._rgb(235, 235, 240), theme._rgb(54, 54, 56))
        readonly property color tertiaryBackground: theme._pick(theme._rgb(255, 255, 255), theme._rgb(58, 58, 60), theme._rgb(255, 255, 255), theme._rgb(68, 68, 70))
        readonly property color groupedBackground: theme._pick(theme._rgb(242, 242, 247), theme._rgb(28, 28, 30), theme._rgb(235, 235, 240), theme._rgb(36, 36, 38))
        readonly property color secondaryGroupedBackground: theme._pick(theme._rgb(255, 255, 255), theme._rgb(44, 44, 46), theme._rgb(255, 255, 255), theme._rgb(54, 54, 56))
        readonly property color tertiaryGroupedBackground: theme._pick(theme._rgb(242, 242, 247), theme._rgb(58, 58, 60), theme._rgb(235, 235, 240), theme._rgb(68, 68, 70))
    }
    // Background by name ("secondaryGrouped" or "secondaryGroupedBackground") and level:
    //   color: KitTheme.bg("secondaryGrouped", Elevation.elevated)
    function bg(name, isElevated) {
        var n = name.indexOf("ackground") > 0 ? name : (name === "" || name === "system" ? "background" : name + "Background")
        var src = isElevated ? elevated : theme
        return src[n] !== undefined ? src[n] : src.background
    }
    // fills (4.3; Increase Contrast: alpha x1.5) and separators (4.5)
    readonly property real _fillBoost: increaseContrast ? 1.5 : 1.0
    readonly property color fill: dark ? _rgb(120, 120, 128, 0.36 * _fillBoost) : _rgb(120, 120, 128, 0.20 * _fillBoost)
    readonly property color secondaryFill: dark ? _rgb(120, 120, 128, 0.32 * _fillBoost) : _rgb(120, 120, 128, 0.16 * _fillBoost)
    readonly property color tertiaryFill: dark ? _rgb(118, 118, 128, 0.24 * _fillBoost) : _rgb(118, 118, 128, 0.12 * _fillBoost)
    readonly property color quaternaryFill: dark ? _rgb(118, 118, 128, 0.18 * _fillBoost) : _rgb(116, 116, 128, 0.08 * _fillBoost)
    readonly property color separator: _pick(_rgb(60, 60, 67, 0.29), _rgb(84, 84, 88, 0.60), _rgb(60, 60, 67, 0.55), _rgb(84, 84, 88, 0.90))
    readonly property color opaqueSeparator: _pick(_rgb(198, 198, 200), _rgb(56, 56, 58), _rgb(160, 160, 164), _rgb(84, 84, 88))
    // system palette (4.7)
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
    // semantic roles; accent follows Settings > Display > Accent (accentName below)
    readonly property var accentNames: ["blue", "purple", "pink", "red", "orange", "yellow", "green", "gray"]
    readonly property color accent: accentNames.indexOf(accentName) >= 0 ? theme[accentName] : blue
    readonly property color destructive: red
    readonly property color success: green
    readonly property color warning: orange
    readonly property color switchOn: green
    readonly property color dimmer: Qt.rgba(0, 0, 0, 0.35)
    readonly property QtObject dim: QtObject {
        readonly property color modal: Qt.rgba(0, 0, 0, theme.dark ? 0.48 : 0.20)
        readonly property color menu: Qt.rgba(0, 0, 0, theme.dark ? 0.30 : 0.10)
    }
    // ---- typography
    readonly property string fontFamily: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "sans-serif"
    readonly property string displayFontFamily: Qt.fontFamilies().indexOf("Inter Display") >= 0 ? "Inter Display" : fontFamily
    readonly property bool hasDisplayCut: displayFontFamily !== fontFamily
    readonly property var tabularFeatures: ({ "tnum": 1 })
    function weight(w) {
        if (!boldText)
            return w
        if (w < Font.Normal) return w + 100
        if (w < Font.Medium) return Font.DemiBold
        if (w < Font.Bold) return Font.Bold
        if (w < Font.ExtraBold) return Font.ExtraBold
        return Font.Black
    }
    function tracking(size, displayCut) {
        var em = -0.0223 + 0.185 * Math.exp(-0.1745 * size)
        return em * size * (displayCut ? 0.5 : 1)
    }
    function _spacing(v) { return Math.round(v * 64) / 64 }
    function familyFor(size) { return size >= 20 ? displayFontFamily : fontFamily }
    readonly property var _styleWeights: ({
        "largeTitle": [Font.Normal, Font.Bold], "title1": [Font.Normal, Font.Bold], "title2": [Font.Normal, Font.Bold],
        "title3": [Font.Normal, Font.DemiBold], "headline": [Font.DemiBold, Font.DemiBold], "body": [Font.Normal, Font.DemiBold],
        "callout": [Font.Normal, Font.DemiBold], "subheadline": [Font.Normal, Font.DemiBold], "footnote": [Font.Normal, Font.DemiBold],
        "caption1": [Font.Normal, Font.DemiBold], "caption2": [Font.Normal, Font.DemiBold]
    })
    function _style(name, emphasized) { return _makeFont(textSize(name, textStep), _styleWeights[name][emphasized ? 1 : 0]) }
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
    readonly property font largeTitleRegular: _style("largeTitle", false)
    readonly property font title1Regular: _style("title1", false)
    readonly property font title2Regular: _style("title2", false)
    readonly property font title3Regular: _style("title3", false)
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
    // Settings > Display > Accent (appearance.accent; `accent` in the shared block resolves it).
    readonly property string accentName: KitSettings.accent
    // Glyph / text on a filled accent shape (the spec's "onAccent"; QML reserves on* names).
    // foregroundOn(c) picks black on the light fills (yellow, mint, cyan, teal in light
    // appearance) where white would not be legible.
    readonly property color accentForeground: "#FFFFFF"
    function foregroundOn(c) {
        const lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        return lum > 0.62 ? "#000000" : "#FFFFFF"
    }

    // ================================================================ typography (spec 3)
    // The Display cut serves sizes >= 20 pt when it is installed.
    function _family(size) { return familyFor(size) }
    // Size / leading of a style at a step (default: the current step), from the text-size table.
    function textSize(style, step) { return KitSettings.styleSize(style, step === undefined ? textStep : step) }
    function textLeading(style, step) { return KitSettings.styleLeading(style, step === undefined ? textStep : step) }
    function _makeFont(size, w, extra) {
        const fam = _family(size)
        const f = { family: fam, pixelSize: size, weight: weight(w),
                    letterSpacing: _spacing(tracking(size, fam !== fontFamily)) }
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
    // textStyle(name, { emphasized }) shared by every KitText with that style: built once per
    // text size step and Bold Text setting instead of once per text item (a list row has two or
    // three). Also carries the font's pixelSize / weight / family so KitText can tell whether
    // its font is still the style's without reading three font properties back.
    property var _styleCache: ({})
    // Measures swipe action labels (SwipeActions), one for the whole app instead of one per row.
    readonly property FontMetrics _actionMetrics: FontMetrics { font: theme.styleFont("subheadline", Font.Medium) }
    function _sharedStyle(name, emphasized) {
        const gen = textStep * 2 + (boldText ? 1 : 0)       // reading both makes them dependencies
        const key = emphasized ? name + "!" : name
        let c = _styleCache[key]
        if (c === undefined || c.gen !== gen) {
            c = textStyle(name, { emphasized: emphasized })
            c.gen = gen
            c.pixelSize = c.font.pixelSize
            c.weight = c.font.weight
            c.family = c.font.family
            _styleCache[key] = c
        }
        return c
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
    // Safe-area insets of the window (spec 2.3; KitSettings.safeArea, from the shell): the status
    // bar over the top of an edge-to-edge window, the home indicator and its breathing room (34
    // without a shell) at the bottom, 0 at the bottom while the keyboard is up. Components inside
    // a sheet or another inset container read the attached KitSafeArea instead (AppWindow sets it).
    readonly property real safeTop: KitSettings.safeArea.top
    readonly property real safeBottom: KitSettings.safeArea.bottom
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
