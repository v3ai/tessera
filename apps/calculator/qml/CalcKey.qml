import QtQuick
import Tessera.Kit

// One calculator key. kind: "digit" (dark gray), "func" (light gray), "op" (accent),
// "sci" (scientific panel, translucent). It fires when the finger lifts inside the key; sliding off cancels.
Item {
    id: root
    property string label
    property string kind: "digit"
    property bool selected: false          // an operator waiting for its operand
    property real fontScale: 0.42          // label size relative to the key height
    property bool alignLeft: false         // wide zero key keeps its label left
    readonly property bool pressed: area.pressed
    signal activated()

    property color accent: KitTheme.indigo    // the calculator's own accent (operators, fx, 2nd)
    readonly property bool _dark: KitTheme.dark
    // dark-gray digits in both schemes, light-gray functions, translucent scientific keys; all
    // derived from theme tokens
    readonly property color _digitFill: Qt.darker(KitTheme.gray, _dark ? 2.6 : 2.2)
    readonly property color _funcFill: Qt.lighter(KitTheme.gray, _dark ? 1.17 : 1.4)
    readonly property color _onDark: _dark ? KitTheme.label : KitTheme.background       // white
    readonly property color _onLight: _dark ? KitTheme.background : KitTheme.label      // black
    readonly property color fillColor: {
        switch (kind) {
        case "op": return selected ? _onDark : accent
        case "func": return _funcFill
        case "sci": return KitTheme.fill
        default: return _digitFill
        }
    }
    readonly property color textColor: {
        switch (kind) {
        case "op": return selected ? accent : _onDark
        case "func": return _onLight
        case "sci": return KitTheme.label
        default: return _onDark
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
            color: Qt.alpha(root.textColor, 0.22)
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
        onPressed: KitHaptics.selection()
        onClicked: root.activated()
    }
}
