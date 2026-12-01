// KitTheme - design tokens for Tessera apps. Light/dark follows the shell.
//
// The block between the @shared-tokens markers is a verbatim copy of lines of
// modules/core/qml/Theme.qml (apps must not link the compositor core). The ctest
// kit.token_sync fails when the two drift apart: change tokens in Theme.qml
// first, then copy the line here.
pragma Singleton
import QtQuick

QtObject {
    id: theme

    readonly property bool dark: KitSettings.dark
    // Text Size / Bold Text from Settings (settings.json), followed live like dark mode.
    readonly property real textScale: KitSettings.textScale
    readonly property bool boldText: KitSettings.boldText

    // @shared-tokens begin modules/core/qml/Theme.qml  (ctest kit.token_sync keeps these lines identical)
    // ---- colors
    readonly property color label: dark ? "#FFFFFF" : "#000000"
    readonly property color secondaryLabel: dark ? Qt.rgba(0.92, 0.92, 0.96, 0.60) : Qt.rgba(0.24, 0.24, 0.26, 0.60)
    readonly property color tertiaryLabel: dark ? Qt.rgba(0.92, 0.92, 0.96, 0.30) : Qt.rgba(0.24, 0.24, 0.26, 0.30)
    readonly property color quaternaryLabel: dark ? Qt.rgba(0.92, 0.92, 0.96, 0.16) : Qt.rgba(0.24, 0.24, 0.26, 0.18)
    readonly property color background: dark ? "#000000" : "#FFFFFF"
    readonly property color secondaryBackground: dark ? "#1C1C1E" : "#F2F2F7"
    readonly property color tertiaryBackground: dark ? "#2C2C2E" : "#FFFFFF"
    readonly property color groupedBackground: dark ? "#000000" : "#F2F2F7"
    readonly property color fill: dark ? Qt.rgba(0.47, 0.47, 0.50, 0.36) : Qt.rgba(0.47, 0.47, 0.50, 0.20)
    readonly property color secondaryFill: dark ? Qt.rgba(0.47, 0.47, 0.50, 0.32) : Qt.rgba(0.47, 0.47, 0.50, 0.16)
    readonly property color tertiaryFill: dark ? Qt.rgba(0.46, 0.46, 0.50, 0.24) : Qt.rgba(0.46, 0.46, 0.50, 0.12)
    readonly property color separator: dark ? Qt.rgba(0.33, 0.33, 0.35, 0.65) : Qt.rgba(0.24, 0.24, 0.26, 0.29)
    readonly property color accent: blue
    readonly property color blue: dark ? "#3B8CFF" : "#2F7BF6"
    readonly property color green: dark ? "#3BD16F" : "#30C25A"
    readonly property color red: dark ? "#FF5147" : "#F43D35"
    readonly property color orange: dark ? "#FFA21A" : "#FF9300"
    readonly property color yellow: dark ? "#FFD60F" : "#FFCB00"
    readonly property color teal: dark ? "#45C8E0" : "#2FB0CC"
    readonly property color indigo: dark ? "#6C68FF" : "#5753D9"
    readonly property color purple: dark ? "#C25CF2" : "#A64BDA"
    readonly property color pink: dark ? "#FF4069" : "#F52C5A"
    readonly property color gray: "#8E8E93"
    readonly property color dimmer: Qt.rgba(0, 0, 0, 0.35)
    // ---- typography
    readonly property string fontFamily: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "sans-serif"
    readonly property string displayFontFamily: Qt.fontFamilies().indexOf("Inter Display") >= 0 ? "Inter Display" : fontFamily

    function _font(size, weight, family, spacing) {
    return Qt.font({ family: family || fontFamily, pixelSize: Math.round(size * textScale),
    weight: boldText && weight < Font.DemiBold ? Font.DemiBold : weight,
    letterSpacing: spacing === undefined ? 0 : spacing })
    }
    readonly property font largeTitle: _font(34, Font.Bold, displayFontFamily, 0.2)
    readonly property font title1: _font(28, Font.Bold, displayFontFamily, 0.2)
    readonly property font title2: _font(22, Font.Bold, displayFontFamily, 0.1)
    readonly property font title3: _font(20, Font.DemiBold)
    readonly property font headline: _font(17, Font.DemiBold, undefined, -0.3)
    readonly property font body: _font(17, Font.Normal, undefined, -0.3)
    readonly property font callout: _font(16, Font.Normal, undefined, -0.2)
    readonly property font subheadline: _font(15, Font.Normal, undefined, -0.2)
    readonly property font footnote: _font(13, Font.Normal, undefined, -0.1)
    readonly property font caption1: _font(12, Font.Normal)
    readonly property font caption2: _font(11, Font.Normal, undefined, 0.05)
    // ---- shape and spacing
    readonly property QtObject radius: QtObject {
        readonly property real small: 8
        readonly property real medium: 12
        readonly property real large: 20
        readonly property real xlarge: 28
        readonly property real sheet: 12
    }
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

    // ---- Kit-only metrics (not part of the shared block)
    readonly property real screenWidth: 393
    readonly property real navBarHeight: 44
    readonly property real largeTitleHeight: 52
    readonly property real rowHeight: 44
    readonly property real tabBarHeight: 49
    // The home indicator overlaps the bottom of the app window; keep content clear of it.
    readonly property real safeBottom: 21
    readonly property real insetMargin: 16          // side margin of inset grouped sections
    readonly property real iconTile: 29             // coloured settings-style icon tile in rows
    readonly property color switchOn: green
    readonly property color groupedRowBackground: dark ? "#1C1C1E" : "#FFFFFF"
    readonly property color shadow: Qt.rgba(0, 0, 0, dark ? 0.55 : 0.20)
    readonly property color chromeFill: dark ? Qt.rgba(0.11, 0.11, 0.12, 0.94) : Qt.rgba(0.98, 0.98, 0.99, 0.94)
    readonly property color pressedFill: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.07)
    readonly property real hairline: 0.5

    // ---- Controls, menus, overlays (kit-controls spec, section 2.1)
    readonly property color controlFill: secondaryFill            // unselected track, segmented background, stepper
    readonly property color thumbColor: "#FFFFFF"                  // switch knob, slider thumb at rest
    readonly property color accentForeground: "#FFFFFF"                    // text and glyphs on a solid accent fill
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
    readonly property real alertRadius: 34
    readonly property real sheetRadius: 32         // floating sheet corners
    readonly property real sheetRadiusLarge: 12    // top corners at the large detent
    // Reserved for Increase Contrast (not wired yet): borders on thumbs, stronger separators.
    readonly property bool highContrast: false
    // The older 51 x 31 switch with a round knob (Toggle.classic follows it).
    readonly property bool classicSwitch: false
}
