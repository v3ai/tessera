pragma Singleton
import QtQuick
import Tessera.Kit

// App-local tokens the Kit does not have yet (requested in docs/core-requests/kit-contacts.md).
QtObject {
    // Text and glyphs on accent / red / green fills: white in both appearances.
    readonly property color onAccent: "#FFFFFF"
    // Avatar sizes of the spec (2.2).
    readonly property real avatarCard: 120
    readonly property real avatarMyCard: 60
    // Contact card action tiles (4.3).
    readonly property real tileHeight: 60
    readonly property real tileGap: 8
    // Contact list (4.2).
    readonly property real myCardRowHeight: 84
    readonly property real sectionHeaderHeight: 28
    readonly property real indexWidth: 16
    readonly property real indexMaxPitch: 14
    readonly property int indexMinContacts: 12
    // Edit form (4.4).
    readonly property real formLabelWidth: 80
    readonly property real deleteRevealWidth: 74
    readonly property real formDisc: 22
    // Detail value rows (4.3).
    readonly property real valueRowMinHeight: 64
}
