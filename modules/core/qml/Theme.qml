// Theme — design tokens for the whole shell. OWNED BY CORE.
// All sizes are logical points (1pt = Session.device.scale physical px; FP4 = 2.75).
pragma Singleton
import QtQuick

QtObject {
    id: theme

    readonly property bool dark: ShellState.darkMode

    // ---------------------------------------------------------------- device
    readonly property var device: Session.device
    readonly property real screenWidth: device.logicalWidth || 393
    readonly property real screenHeight: device.logicalHeight || 851
    readonly property real displayCornerRadius: device.cornerRadius || 0
    // Rect of the camera cutout in screen coordinates (zero-size when none).
    readonly property rect cutout: device.cutout ? Qt.rect(device.cutout.x, device.cutout.y, device.cutout.width, device.cutout.height)
                                                 : Qt.rect(0, 0, 0, 0)
    readonly property real statusBarHeight: device.statusBarHeight || 44
    readonly property real homeIndicatorHeight: device.homeIndicatorHeight || 21
    // Regions UI must keep interactive content out of.
    readonly property QtObject safeArea: QtObject {
        readonly property real top: theme.statusBarHeight
        readonly property real bottom: theme.homeIndicatorHeight
        readonly property real left: 0
        readonly property real right: 0
    }
    // Where app windows are placed (below the status bar, above the home indicator zone).
    readonly property rect appArea: Qt.rect(0, statusBarHeight, screenWidth, screenHeight - statusBarHeight)

    // ---------------------------------------------------------------- typography
    // Settings > Display & Brightness > Text Size and Accessibility > Bold Text, live (LiveSettings).
    readonly property real textScale: LiveSettings.textScale
    readonly property bool boldText: LiveSettings.boldText
    readonly property string fontFamily: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "sans-serif"
    readonly property string displayFontFamily: Qt.fontFamilies().indexOf("Inter Display") >= 0 ? "Inter Display" : fontFamily

    function _font(size, weight, family, spacing) {
        return Qt.font({ family: family || fontFamily, pixelSize: Math.round(size * textScale),
                         weight: boldText && weight < Font.DemiBold ? Font.DemiBold : weight,
                         letterSpacing: spacing === undefined ? 0 : spacing })
    }
    // Text styles (size/weight follow the common mobile type ramp).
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
    readonly property font iconLabel: _font(12, Font.Medium, undefined, 0)
    readonly property font statusBar: _font(16, Font.DemiBold, undefined, -0.2)
    readonly property font lockClock: _font(96, Font.DemiBold, displayFontFamily, -1.5)
    readonly property font lockDate: _font(20, Font.DemiBold)

    // ---------------------------------------------------------------- colors
    // Label hierarchy
    readonly property color label: dark ? "#FFFFFF" : "#000000"
    readonly property color secondaryLabel: dark ? Qt.rgba(0.92, 0.92, 0.96, 0.60) : Qt.rgba(0.24, 0.24, 0.26, 0.60)
    readonly property color tertiaryLabel: dark ? Qt.rgba(0.92, 0.92, 0.96, 0.30) : Qt.rgba(0.24, 0.24, 0.26, 0.30)
    readonly property color quaternaryLabel: dark ? Qt.rgba(0.92, 0.92, 0.96, 0.16) : Qt.rgba(0.24, 0.24, 0.26, 0.18)
    // Backgrounds
    readonly property color background: dark ? "#000000" : "#FFFFFF"
    readonly property color secondaryBackground: dark ? "#1C1C1E" : "#F2F2F7"
    readonly property color tertiaryBackground: dark ? "#2C2C2E" : "#FFFFFF"
    readonly property color groupedBackground: dark ? "#000000" : "#F2F2F7"
    // Fills (for controls on materials)
    readonly property color fill: dark ? Qt.rgba(0.47, 0.47, 0.50, 0.36) : Qt.rgba(0.47, 0.47, 0.50, 0.20)
    readonly property color secondaryFill: dark ? Qt.rgba(0.47, 0.47, 0.50, 0.32) : Qt.rgba(0.47, 0.47, 0.50, 0.16)
    readonly property color tertiaryFill: dark ? Qt.rgba(0.46, 0.46, 0.50, 0.24) : Qt.rgba(0.46, 0.46, 0.50, 0.12)
    readonly property color separator: dark ? Qt.rgba(0.33, 0.33, 0.35, 0.65) : Qt.rgba(0.24, 0.24, 0.26, 0.29)
    // Content that sits on wallpaper/materials in the shell is always light-on-dark.
    readonly property color onWallpaper: "#FFFFFF"
    readonly property color onWallpaperSecondary: Qt.rgba(1, 1, 1, 0.72)

    // Accent + system palette (Tessera's own values)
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

    // Control Center / toggles
    readonly property color tileOff: Qt.rgba(1, 1, 1, dark ? 0.12 : 0.16)
    readonly property color tileOn: "#FFFFFF"
    readonly property color tileGlyphOff: "#FFFFFF"
    readonly property color tileGlyphOn: "#000000"
    readonly property color switchOn: green
    readonly property color dimmer: Qt.rgba(0, 0, 0, 0.35)

    // ---------------------------------------------------------------- materials
    // Used by Material { kind: "regular" }. tint is mixed over the blurred backdrop.
    readonly property var materials: ({
        "ultraThin": { blur: 0.65, saturation: 0.25, tint: dark ? Qt.rgba(0.08, 0.08, 0.09, 0.30) : Qt.rgba(1, 1, 1, 0.30), fallback: dark ? Qt.rgba(0.11, 0.11, 0.12, 0.60) : Qt.rgba(0.95, 0.95, 0.97, 0.60) },
        "thin":      { blur: 0.80, saturation: 0.30, tint: dark ? Qt.rgba(0.10, 0.10, 0.11, 0.45) : Qt.rgba(1, 1, 1, 0.45), fallback: dark ? Qt.rgba(0.12, 0.12, 0.13, 0.72) : Qt.rgba(0.96, 0.96, 0.98, 0.72) },
        "regular":   { blur: 1.00, saturation: 0.35, tint: dark ? Qt.rgba(0.11, 0.11, 0.12, 0.62) : Qt.rgba(0.98, 0.98, 0.99, 0.62), fallback: dark ? Qt.rgba(0.13, 0.13, 0.14, 0.85) : Qt.rgba(0.97, 0.97, 0.98, 0.85) },
        "thick":     { blur: 1.00, saturation: 0.35, tint: dark ? Qt.rgba(0.11, 0.11, 0.12, 0.80) : Qt.rgba(0.98, 0.98, 0.99, 0.80), fallback: dark ? Qt.rgba(0.13, 0.13, 0.14, 0.93) : Qt.rgba(0.97, 0.97, 0.98, 0.93) },
        "chrome":    { blur: 1.00, saturation: 0.40, tint: dark ? Qt.rgba(0.14, 0.14, 0.15, 0.70) : Qt.rgba(0.96, 0.96, 0.97, 0.70), fallback: dark ? Qt.rgba(0.15, 0.15, 0.16, 0.90) : Qt.rgba(0.95, 0.95, 0.96, 0.90) },
        // Overlays on top of the whole screen (Control Center, folders, switcher):
        // a dark, strongly blurred veil regardless of appearance.
        "overlay":   { blur: 1.00, saturation: 0.40, tint: Qt.rgba(0.04, 0.04, 0.06, 0.38), fallback: Qt.rgba(0.06, 0.06, 0.08, 0.78) },
        "dock":      { blur: 1.00, saturation: 0.40, tint: dark ? Qt.rgba(0.20, 0.20, 0.22, 0.38) : Qt.rgba(1, 1, 1, 0.26), fallback: dark ? Qt.rgba(0.20, 0.20, 0.22, 0.75) : Qt.rgba(1, 1, 1, 0.55) }
    })
    readonly property real blurMax: 64

    // ---------------------------------------------------------------- shape
    readonly property QtObject radius: QtObject {
        readonly property real small: 8
        readonly property real medium: 12
        readonly property real large: 20
        readonly property real xlarge: 28
        readonly property real tile: 20         // Control Center tiles
        readonly property real widget: 22
        readonly property real banner: 22
        readonly property real sheet: 12
        readonly property real dock: 30
        readonly property real folder: 32
        readonly property real card: theme.displayCornerRadius > 0 ? theme.displayCornerRadius : 32   // switcher cards
        function icon(size) { return size * 0.225 }
    }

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
    readonly property real margin: 16          // standard screen side margin

    // ---------------------------------------------------------------- icons
    readonly property QtObject iconSize: QtObject {
        readonly property real app: 62          // home screen grid
        readonly property real dock: 62
        readonly property real folderMini: 14
        readonly property real appLibrary: 48
        readonly property real statusBar: 17
        readonly property real tileGlyph: 24
        readonly property real small: 20
        readonly property real medium: 28
        readonly property real large: 44
    }
    readonly property QtObject grid: QtObject {
        readonly property int columns: 4
        readonly property int rows: 6
        readonly property int dockSlots: 4
        // Home screen geometry (what the home screen used to derive locally).
        readonly property real cellGap: theme.spacing.l                                 // gap between widgets (WidgetFrame)
        readonly property real top: theme.safeArea.top + theme.spacing.xxxl             // first row below the status bar
        readonly property real rowHeight: theme.iconSize.app + theme.spacing.xxxl + theme.spacing.xxs
        readonly property real dockHeight: theme.iconSize.dock + theme.spacing.xxl + theme.spacing.xs
        readonly property real dockInset: theme.spacing.s                                // dock distance to the screen bottom
        readonly property real cellWidth: (theme.screenWidth - 2 * theme.spacing.xl) / columns
        // Drag-to-flip zone at each screen edge (45 % of a column).
        readonly property real edgeZone: cellWidth * 0.45
    }
    readonly property QtObject folder: QtObject {
        readonly property int columns: 3
        readonly property real cellWidth: theme.iconSize.app + theme.spacing.xxxl - theme.spacing.xxs
        readonly property real cellHeight: theme.iconSize.app + theme.spacing.xxxl + theme.spacing.s
        readonly property real padding: theme.spacing.xl
        readonly property real paddingX: theme.spacing.xl
        readonly property real paddingTop: theme.spacing.xl
        readonly property real paddingBottom: theme.spacing.m
    }
    // Unread-count bubble on app icons.
    readonly property QtObject badge: QtObject {
        readonly property real height: 22
        readonly property real padding: 6
        readonly property real borderWidth: 1.5
        readonly property real fontSize: 13
        readonly property color fill: theme.red
        readonly property color border: Qt.rgba(0, 0, 0, 0.12)
        readonly property color text: "white"
    }
    // Translucent cards and pills on the dark veil (notification cards, lock screen).
    readonly property QtObject veil: QtObject {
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
    // Phone call UI.
    readonly property QtObject call: QtObject {
        readonly property real buttonSize: 72
        readonly property real avatarSize: 120
        readonly property real avatarGlyph: 56
        readonly property real pillHeight: 56
        readonly property real sliderHeight: 72
    }
    // Night shift: a warm wash over everything (Display.nightShift).
    readonly property color nightShiftTint: Qt.rgba(1.0, 0.62, 0.2, 0.14)

    // ---------------------------------------------------------------- gestures
    readonly property QtObject edge: QtObject {
        readonly property real bottom: 24       // home indicator zone height
        readonly property real top: theme.statusBarHeight
        readonly property real side: 16
        readonly property real dragThreshold: 6
    }
}
