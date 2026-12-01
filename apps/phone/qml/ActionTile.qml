import QtQuick
import Tessera.Kit

// An action tile of the contact card (spec 4.3): message / call / video / mail. Disabled tiles
// are drawn in tertiaryLabel and do nothing.
Item {
    id: tile
    property string text
    property string glyph
    property bool enabled: true
    readonly property bool pressed: area.pressed
    signal clicked()

    height: PhoneTokens.tileHeight
    Accessible.role: Accessible.Button
    Accessible.name: text

    Rectangle {
        anchors.fill: parent
        radius: KitTheme.radius.medium
        color: KitTheme.groupedRowBackground
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: KitTheme.pressedFill
            opacity: tile.pressed ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: tile.pressed ? 0 : KitMotion.slow } }
        }
    }
    Column {
        anchors.centerIn: parent
        spacing: 6
        KitIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            path: tile.glyph
            size: 22
            color: tile.enabled ? KitTheme.accent : KitTheme.tertiaryLabel
        }
        KitText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: tile.text
            font: KitTheme.caption1
            color: tile.enabled ? KitTheme.accent : KitTheme.tertiaryLabel
            elide: Text.ElideNone
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: tile.enabled
        onClicked: { KitHaptics.selection(); tile.clicked() }
    }
}
