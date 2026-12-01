pragma Singleton
import QtQuick
import Tessera.Kit

// Phone's own design tokens: values the Kit does not have (yet). Colours follow KitTheme.dark.
// Requested from the Kit owner in docs/core-requests/kit-phone.md; switch over when they land.
QtObject {
    readonly property bool dark: KitTheme.dark

    // ---- keypad (spec 3.2)
    readonly property color keyFill: dark ? "#333335" : "#E5E5EA"
    readonly property color keyPressed: dark ? "#737377" : "#BDBDC2"
    readonly property int keyFadeMs: 400          // colour fade back to rest (colour, not motion)
    readonly property real keySize: 78
    readonly property real keyGapX: 24
    readonly property real keyGapY: 15
    readonly property real keypadBottom: 28       // call button bottom above the tab bar
    readonly property font digitFont: Qt.font({ family: KitTheme.displayFontFamily, pixelSize: 36, weight: Font.Normal })
    readonly property font lettersFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: 10, weight: Font.Bold, letterSpacing: 2 })
    readonly property font plusFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: 16, weight: Font.Normal })
    readonly property font numberFont: Qt.font({ family: KitTheme.displayFontFamily, pixelSize: 40, weight: Font.Light })
    readonly property real numberMinSize: 24
    readonly property real shakeAmplitude: 6

    // ---- avatars (spec 2.2, neutral gradient)
    readonly property color avatarTop: dark ? "#6E7380" : "#A9AFBB"
    readonly property color avatarBottom: dark ? "#555A66" : "#858A96"
    readonly property color avatarInk: "#FFFFFF"

    // ---- plain lists (spec 2.3 / 3.3)
    readonly property real phoneRowHeight: 60
    readonly property real rowAvatar: 40
    readonly property real rowTextX: 68
    readonly property real infoDisc: 28
    readonly property real editShift: 40
    readonly property real minusSize: 22
    readonly property int pressDelayMs: 80
    readonly property real swipeButtonMin: 74
    readonly property font rowTitleFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: KitTheme.body.pixelSize, weight: Font.Medium })
    readonly property font swipeFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: KitTheme.subheadline.pixelSize, weight: Font.DemiBold })
    readonly property font sectionFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: KitTheme.subheadline.pixelSize, weight: Font.DemiBold })
    readonly property font boldBody: Qt.font({ family: KitTheme.fontFamily, pixelSize: KitTheme.body.pixelSize, weight: Font.Bold })
    readonly property font indexFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: KitTheme.caption2.pixelSize, weight: Font.DemiBold })
    readonly property font tabFont: Qt.font({ family: KitTheme.fontFamily, pixelSize: 10, weight: Font.Medium })
    readonly property real sectionHeaderHeight: 28
    readonly property real contactRowHeight: 44
    readonly property real myCardHeight: 84
    readonly property real indexWidth: 16

    // ---- call screen (spec 3.7)
    readonly property color callTop: Qt.darker(KitTheme.indigo, 2.2)
    readonly property color callBottom: Qt.darker(KitTheme.blue, 3.4)
    readonly property color callInk: "#FFFFFF"
    readonly property color swipeInk: "#FFFFFF"      // label on a swipe action button
    readonly property color callSoftInk: Qt.rgba(1, 1, 1, 0.70)
    readonly property color callButtonFill: Qt.rgba(1, 1, 1, 0.18)
    readonly property color callButtonPressed: Qt.rgba(1, 1, 1, 0.30)
    readonly property color callButtonSelected: "#FFFFFF"
    readonly property color callButtonSelectedPressed: Qt.rgba(1, 1, 1, 0.85)
    readonly property color callGlyphSelected: "#1C1C1E"
    readonly property real callButton: 76
    readonly property real callColumnGap: 106     // column centres at width/2 -/+ this
    readonly property real callRowGap: 112        // row 1 centre above row 2
    readonly property real callBottomRow: 92      // row 2 centre above the safe area
    readonly property real callAvatar: 96
    readonly property font callNameFont: KitTheme.title1
    readonly property real callNameMin: 22
    readonly property real returnBanner: 36
    readonly property int endedHoldMs: 1200
    readonly property int crossFadeMs: 200        // reduce motion: fades replace slides

    // ---- contact card (spec 4.3)
    readonly property real cardAvatar: 120
    readonly property real tileHeight: 60
    readonly property real tileGap: 8
    readonly property real fieldMinHeight: 64
}
