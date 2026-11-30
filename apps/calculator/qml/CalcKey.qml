import QtQuick
import Tessera.Kit

// One calculator key. kind: "digit" (dark gray), "func" (light gray), "op" (accent),
// "sci" (scientific panel, translucent). It fires on touch down, like a hardware key.
Item {
    id: root
    property string label
    property string kind: "digit"
    property bool selected: false          // an operator waiting for its operand
    property real fontScale: 0.42          // label size relative to the key height
    property bool alignLeft: false         // wide zero key keeps its label left
    readonly property bool pressed: area.pressed
    signal activated()

    readonly property bool _dark: KitTheme.dark
    readonly property color fillColor: {
        switch (kind) {
        case "op": return selected ? (_dark ? "#FFFFFF" : KitTheme.groupedRowBackground) : KitTheme.orange
        case "func": return _dark ? "#A6A6AB" : "#D2D2D8"
        case "sci": return _dark ? "#262628" : "#E4E4E9"
        default: return _dark ? "#333336" : KitTheme.groupedRowBackground
        }
    }
    readonly property color textColor: {
        switch (kind) {
        case "op": return selected ? KitTheme.orange : "#FFFFFF"
        case "func": return "#000000"
        default: return KitTheme.label
        }
    }

    Rectangle {
        id: face
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: root.fillColor
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }

        // touch feedback: a spring-driven wash that lifts as the finger lands
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.kind === "op" ? Qt.rgba(1, 1, 1, 0.28) : (root._dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.12))
            opacity: wash
            property real wash: root.pressed ? 1 : 0
            Behavior on wash { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
        }
    }

    KitText {
        anchors.verticalCenter: parent.verticalCenter
        x: root.alignLeft ? root.height * 0.38 : (parent.width - width) / 2
        text: root.label
        color: root.textColor
        elide: Text.ElideNone
        font.family: KitTheme.fontFamily
        font.pixelSize: Math.round(root.height * root.fontScale)
        font.weight: root.kind === "sci" ? Font.Medium : Font.Normal
    }

    MouseArea {
        id: area
        anchors.fill: parent
        onPressed: {
            KitHaptics.selection()
            root.activated()
        }
    }
}
