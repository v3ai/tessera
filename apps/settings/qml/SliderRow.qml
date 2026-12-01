import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// A grouped-list row holding a Slider with a small mark on the left and a large one on the right.
//   SliderRow { leftGlyph: "sound"; rightGlyph: "sound"; value: 0.5; onMoved: ... }
// leftText / rightText replace the glyphs (text size row: small and large "A").
Item {
    id: row
    property real value: 0
    property real from: 0
    property real to: 1
    property real stepSize: 0
    property string leftGlyph
    property string rightGlyph
    property string leftText
    property string rightText
    property bool isLast: false          // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    readonly property alias slider: slider
    signal moved(real value)
    signal released(real value)      // the finger lifted: persist here, not on every move

    width: parent ? parent.width : 320
    height: 52

    Item {
        id: left
        x: KitTheme.margin
        width: 22
        height: parent.height
        KitIcon { visible: row.leftGlyph !== ""; anchors.centerIn: parent; path: Glyphs.path(row.leftGlyph); size: 16; color: KitTheme.secondaryLabel }
        KitText { visible: row.leftText !== ""; anchors.centerIn: parent; text: row.leftText; font.pixelSize: KitTheme.footnote.pixelSize; color: KitTheme.secondaryLabel }
    }
    Item {
        id: right
        x: parent.width - width - KitTheme.margin
        width: 26
        height: parent.height
        KitIcon { visible: row.rightGlyph !== ""; anchors.centerIn: parent; path: Glyphs.path(row.rightGlyph); size: 24; color: KitTheme.secondaryLabel }
        KitText { visible: row.rightText !== ""; anchors.centerIn: parent; text: row.rightText; font.pixelSize: KitTheme.title2.pixelSize; color: KitTheme.secondaryLabel }
    }
    Slider {
        id: slider
        objectName: "slider"
        x: left.x + left.width + KitTheme.spacing.m
        width: right.x - KitTheme.spacing.m - x
        anchors.verticalCenter: parent.verticalCenter
        from: row.from
        to: row.to
        stepSize: row.stepSize
        onMoved: { row.value = value; row.moved(value) }
        onPressedChanged: if (!pressed) row.released(value)
        Binding { target: slider; property: "value"; value: row.value }
    }
    Rectangle {
        visible: !row.isLast
        x: KitTheme.margin
        width: parent.width - x
        y: parent.height - height
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
