import QtQuick
import Tessera.Kit

// Action tile of the contact card (spec 4.3): glyph over a lower-case label, accent; disabled
// tiles draw both in tertiaryLabel and take no taps.
Item {
    id: root
    property string text
    property string iconName
    property string iconPath
    property bool enabled: true
    readonly property bool pressed: area.pressed
    readonly property color tint: enabled ? KitTheme.accent : KitTheme.tertiaryLabel
    signal clicked()

    implicitHeight: ContactsTokens.tileHeight
    height: implicitHeight
    Accessible.role: Accessible.Button
    Accessible.name: text

    Rectangle {
        anchors.fill: parent
        radius: ContactsTokens.tileRadius
        color: root.pressed ? KitTheme.pressedFill : KitTheme.groupedRowBackground
    }
    Column {
        anchors.centerIn: parent
        spacing: 6
        KitIcon {
            objectName: "tileGlyph"
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.iconName
            path: root.iconPath
            size: 22
            color: root.tint
        }
        KitText {
            objectName: "tileLabel"
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.text
            font: KitTheme.caption1
            color: root.tint
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: { KitHaptics.selection(); root.clicked() }
    }
}
