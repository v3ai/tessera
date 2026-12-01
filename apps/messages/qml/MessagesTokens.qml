pragma Singleton
import QtQuick
import Tessera.Kit

// App-local tokens the Kit does not have yet (requested in docs/core-requests/kit-messages.md).
QtObject {
    // Text and glyphs on accent / green / red fills: white in both appearances (request 11).
    readonly property color onAccent: "#FFFFFF"
    // Bubbles (spec 5.3). Outgoing is the carrier SMS green; accent blue stays reserved.
    readonly property color outgoingBubble: KitTheme.green
    readonly property color incomingBubble: KitTheme.dark ? "#262628" : "#E9E9EB"
    // Neutral avatar gradient for unknown numbers (2.2).
    readonly property color avatarTop: KitTheme.dark ? "#6E7380" : "#A9AFBB"
    readonly property color avatarBottom: KitTheme.dark ? "#555A66" : "#858A96"
    readonly property real bubbleRadius: 18
    readonly property real bubbleMaxWidthRatio: 0.72
    readonly property real bubbleSideMargin: 12
    readonly property real bubblePadH: 12
    readonly property real bubblePadV: 7
    readonly property real tailWidth: 6
    readonly property real tailHeight: 10
    readonly property real tailJoinRadius: 4
    readonly property real runGap: 2
    readonly property real runSpacing: 10
    readonly property real emojiSize: 48
    // Swipe-to-reveal times.
    readonly property real revealDistance: 64
    // Thread header (custom bar content).
    readonly property real threadHeaderHeight: 88
    readonly property real threadAvatar: 44
    // Conversation list (5.2).
    readonly property real rowHeight: 76
    readonly property real rowAvatar: 44
    readonly property real rowTextX: 76
    readonly property real unreadDot: 10
    readonly property real pinnedCell: 120
    readonly property real pinnedAvatarLarge: 84
    readonly property real pinnedAvatarSmall: 72
    readonly property real pinnedDot: 14
    // Input bar (5.3).
    readonly property real fieldMinHeight: 36
    readonly property real sendButton: 28
    readonly property real attachButton: 34
    readonly property real fieldTextRightPad: 40
    readonly property int fieldMaxLines: 6
    // Swipe actions (2.4).
    readonly property real swipeButtonWidth: 74
    // Compose tokens (5.4).
    readonly property real tokenHeight: 28
    // Row highlight delay so flicks do not flash rows (2.3).
    readonly property int pressDelay: 80
    // Search hit highlight fade (a colour change, so a duration).
    readonly property int flashDuration: 800
    // "New message" pill.
    readonly property real pillHeight: 32
}
