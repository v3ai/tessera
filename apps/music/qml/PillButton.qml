import QtQuick
import Tessera.Kit

// Tinted button with one of the app glyphs ("play", "shuffle", ...). KitButton only knows Kit icons.
Item {
    id: root
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: root.clicked()
    property string text
    property string glyph
    property color tint: KitTheme.pink
    readonly property bool pressed: mouse.pressed
    signal clicked()

    implicitWidth: 140
    implicitHeight: 50
    opacity: enabled ? (pressed ? 0.6 : 1.0) : 0.4
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    scale: pressed ? 0.97 : 1
    Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Qt.rgba(root.tint.r, root.tint.g, root.tint.b, KitTheme.dark ? 0.22 : 0.14)
    }
    Row {
        anchors.centerIn: parent
        spacing: KitTheme.spacing.s
        Glyph {
            anchors.verticalCenter: parent.verticalCenter
            glyph: root.glyph
            size: 20
            color: root.tint
        }
        KitText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            font: KitTheme.headline
            color: root.tint
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()
    }
}
