// KitButton - filled / tinted / plain button.
//   KitButton { text: "Continue"; style: "filled"; onClicked: ... }
import QtQuick

Item {
    id: root
    property string text
    property string iconName
    property string style: "filled"       // "filled" | "tinted" | "plain"
    property bool destructive: false
    property bool compact: false
    property color tint: destructive ? KitTheme.red : KitTheme.accent
    property bool enabled: true
    readonly property bool pressed: mouse.pressed
    signal clicked()

    implicitWidth: Math.max(compact || style === "plain" ? 0 : 120, row.implicitWidth + (style === "plain" ? 0 : (compact ? 24 : 32)))
    implicitHeight: style === "plain" ? (compact ? 32 : 44) : (compact ? 32 : 50)
    opacity: enabled ? (pressed ? 0.6 : 1.0) : 0.4
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    Rectangle {
        anchors.fill: parent
        radius: root.compact ? KitTheme.radius.medium - 2 : KitTheme.radius.button
        visible: root.style !== "plain"
        color: root.style === "filled" ? root.tint : Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.14)
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: KitTheme.spacing.s
        KitIcon {
            visible: root.iconName !== ""
            name: root.iconName
            size: 20
            anchors.verticalCenter: parent.verticalCenter
            color: label.color
        }
        KitText {
            id: label
            text: root.text
            font: root.style === "plain" ? KitTheme.body : KitTheme.headline
            color: root.style === "filled" ? KitTheme.accentForeground : root.tint
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()     // a fast second tap must count too
    }
}
