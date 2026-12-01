// Stepper - minus / plus pill. Objects "stepperMinus" and "stepperPlus" take the taps.
//   Stepper { from: 0; to: 10; value: 3; onValueModified: ... }
import QtQuick

Item {
    id: root
    property int from: 0
    property int to: 100
    property int value: 0
    property int step: 1
    signal valueModified()

    implicitWidth: 94
    implicitHeight: 32

    function _change(delta) {
        const v = KitMotion.clamp(value + delta, from, to)
        if (v === value)
            return
        value = v
        KitHaptics.selection()
        valueModified()
    }

    Rectangle {
        anchors.fill: parent
        radius: KitTheme.radius.medium
        color: KitTheme.tertiaryFill
    }
    Rectangle {
        anchors.centerIn: parent
        width: KitTheme.hairline * 2
        height: 16
        color: KitTheme.separator
    }
    Repeater {
        model: [{ n: "stepperMinus", icon: "minus", d: -1 }, { n: "stepperPlus", icon: "plus", d: 1 }]
        delegate: Item {
            required property int index
            required property var modelData
            objectName: modelData.n
            x: index * root.width / 2
            width: root.width / 2
            height: root.height
            readonly property bool atLimit: modelData.d < 0 ? root.value <= root.from : root.value >= root.to
            Rectangle {
                anchors.fill: parent
                radius: KitTheme.radius.medium
                color: KitTheme.pressedFill
                opacity: area.pressed && !parent.atLimit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
            }
            KitIcon {
                anchors.centerIn: parent
                name: modelData.icon
                size: 16
                strokeWidth: 2.4
                color: parent.atLimit ? KitTheme.tertiaryLabel : KitTheme.label
            }
            MouseArea {
                id: area
                anchors.fill: parent
                onClicked: root._change(modelData.d * root.step)
                onDoubleClicked: root._change(modelData.d * root.step)   // fast taps
            }
        }
    }
}
