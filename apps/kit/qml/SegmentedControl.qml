// SegmentedControl - 2..5 mutually exclusive options with a sliding thumb.
//   SegmentedControl { model: ["Day", "Week", "Month"]; onActivated: (i) => ... }
// Segment items are named "segment<i>".
import QtQuick

Item {
    id: root
    property var model: []
    property int currentIndex: 0
    signal activated(int index)

    implicitWidth: 240
    implicitHeight: Math.max(32, KitTheme.styleFont("footnote", Font.Medium, { maxStep: KitTheme.chromeMaxStep }).pixelSize + 14)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: KitTheme.tertiaryFill
    }
    Rectangle {
        id: thumb
        objectName: "segmentThumb"
        readonly property real segW: (root.width - 4) / Math.max(1, root.model.length)
        width: segW
        height: root.height - 4
        y: 2
        radius: height / 2
        x: 2 + root.currentIndex * segW
        color: KitTheme.dark ? KitTheme.gray2 : KitTheme.background
        border.width: KitTheme.hairline
        border.color: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.0 : 0.06)
        Behavior on x { KitSpringBehavior { preset: KitMotion.snappy } }
    }
    Row {
        anchors.fill: parent
        anchors.margins: 2
        Repeater {
            model: root.model
            delegate: Item {
                required property int index
                required property var modelData
                objectName: "segment" + index
                width: thumb.segW
                height: root.height - 4
                KitText {
                    anchors.centerIn: parent
                    width: parent.width - 8
                    horizontalAlignment: Text.AlignHCenter
                    text: typeof modelData === "string" ? modelData : modelData.text
                    // Footnote size, capped at xxxLarge like other chrome (foundations spec 3.4).
                    font: KitTheme.styleFont("footnote", root.currentIndex === index ? Font.DemiBold : Font.Medium,
                                             { maxStep: KitTheme.chromeMaxStep })
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.currentIndex === index)
                            return
                        root.currentIndex = index
                        KitHaptics.selection()
                        root.activated(index)
                    }
                }
            }
        }
    }
}
