// DigitsText - text with fixed-width digit cells, so a running counter never jitters.
//   DigitsText { text: "00:07.43"; pixelSize: 72; weight: Font.Thin }
import QtQuick
import Tessera.Kit

Row {
    id: root
    property string text
    property real pixelSize: 40
    property int weight: Font.Light
    property color color: KitTheme.label
    property real digitWidth: pixelSize * 0.6
    property real separatorWidth: pixelSize * 0.3
    readonly property alias metrics: probe

    TextMetrics {
        id: probe
        font.family: KitTheme.displayFontFamily
        font.pixelSize: root.pixelSize
        font.weight: root.weight
        text: "0"
    }

    Repeater {
        model: root.text.length
        delegate: Item {
            id: cell
            required property int index
            readonly property string ch: root.text.charAt(index)
            readonly property bool digit: ch >= "0" && ch <= "9"
            width: digit ? Math.max(root.digitWidth, probe.width) : root.separatorWidth
            height: label.implicitHeight
            KitText {
                id: label
                anchors.horizontalCenter: parent.horizontalCenter
                text: cell.ch
                font.family: KitTheme.displayFontFamily
                font.pixelSize: root.pixelSize
                font.weight: root.weight
                color: root.color
                elide: Text.ElideNone
            }
        }
    }
}
