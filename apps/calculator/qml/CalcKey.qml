import QtQuick
import Tessera.Kit

// One calculator key. kind: "digit" (dark gray), "func" (light gray), "op" (orange),
// "sci" (scientific panel, translucent).
// Feedback: the key lights up the moment the finger lands; it fires when the finger lifts on
// the key or within `tolerance` pt around it. Sliding further off removes the highlight and
// cancels (sliding back restores it). After the lift the highlight fades out over 300 ms; it
// is a colour change, so it is the one eased animation here.
Item {
    id: root
    property string label
    property string glyph: ""              // optional 24 x 24 SVG path drawn instead of the label
    property string kind: "digit"
    property bool selected: false          // an operator waiting for its operand
    property real fontScale: 0.42          // label size relative to the key height
    property real tolerance: 12            // extra slide-off margin around the key
    readonly property bool pressed: area.pressed && area.inside
    signal activated()

    property color accent: KitTheme.orange    // the calculator's operator colour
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
    // pressed colours: digits lighten to a mid gray, functions to a near white, operators to a
    // pale orange
    readonly property color highlightColor: {
        switch (kind) {
        case "op": return Qt.tint(accent, Qt.rgba(1, 1, 1, 0.45))
        case "func": return Qt.tint(_funcFill, Qt.rgba(1, 1, 1, 0.55))
        case "sci": return Qt.tint(KitTheme.fill, Qt.rgba(0.5, 0.5, 0.5, 0.35))
        default: return Qt.tint(_digitFill, Qt.rgba(1, 1, 1, 0.3))
        }
    }

    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.description: selected ? "selected" : ""
    Accessible.onPressAction: root.activated()

    Rectangle {
        id: face
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: root.fillColor
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }

        Rectangle {
            id: highlight
            objectName: "keyHighlight"
            anchors.fill: parent
            radius: parent.radius
            color: root.highlightColor
            opacity: 0
            states: State {
                name: "down"
                when: root.pressed
                PropertyChanges { highlight.opacity: 1 }
            }
            transitions: [
                // instant on touch down
                Transition { to: "down"; PropertyAction { property: "opacity" } },
                Transition {
                    from: "down"
                    NumberAnimation { property: "opacity"; duration: KitMotion.reduced ? 0 : 300; easing.type: Easing.OutQuad }
                }
            ]
        }
    }

    KitText {
        visible: root.glyph === ""
        anchors.centerIn: parent
        text: root.label
        color: root.textColor
        elide: Text.ElideNone
        font.family: KitTheme.fontFamily
        font.pixelSize: Math.round(root.height * root.fontScale)
        font.weight: root.kind === "sci" ? Font.Medium : Font.Normal
    }
    KitIcon {
        visible: root.glyph !== ""
        anchors.centerIn: parent
        path: root.glyph
        size: Math.round(Math.min(root.width, root.height) * 0.42)
        strokeWidth: 1.8
        color: root.textColor
    }

    MouseArea {
        id: area
        objectName: "keyArea"
        anchors.fill: parent
        preventStealing: true
        property bool inside: true
        function within(x, y) {
            const t = root.tolerance
            return x >= -t && y >= -t && x <= width + t && y <= height + t
        }
        onPressed: mouse => {
            inside = true
            KitHaptics.impact(KitHaptics.Light)
        }
        onPositionChanged: mouse => inside = within(mouse.x, mouse.y)
        onReleased: mouse => {
            const fire = within(mouse.x, mouse.y)
            inside = false
            if (fire)
                root.activated()
        }
        onCanceled: inside = false
    }
}
