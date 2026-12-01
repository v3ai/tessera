// CCWideToggle - a 2x1 Control Center toggle (overlays spec 4.4): a 44 pt glyph
// circle with a title and a value ("On", "Off", "Until 7:00") to its right.
// Off: CC glass with a dim glyph circle and white text. On: white fill, the
// glyph in the control's tint, dark text.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string icon
    property string title
    property string value
    property bool active: false
    property color tint: Theme.indigo
    property real reveal: 1
    readonly property bool pressed: tap.pressed

    signal clicked()
    signal longPressed()

    opacity: reveal
    scale: tap.pressed ? CCStyle.pressScaleDown : 1
    Behavior on scale { SpringBehavior { preset: tap.pressed ? CCStyle.pressPreset : CCStyle.releasePreset } }

    Rectangle {
        objectName: "wideToggleFill"
        anchors.fill: parent
        radius: height / 2
        color: root.active ? Theme.tileOn : Theme.tileOff
        border.width: CCStyle.glassStroke
        border.color: CCStyle.hairline
        Behavior on color { ColorAnimation { duration: CCStyle.fillFadeMs } }
    }

    Rectangle {
        id: glyphCircle
        objectName: "wideToggleCircle"
        x: (root.height - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        width: CCStyle.wideGlyphCircle
        height: width
        radius: width / 2
        color: root.active ? "transparent" : Theme.dimmer
        CCGlyph {
            id: glyph
            anchors.centerIn: parent
            name: root.icon
            color: root.active ? root.tint : Theme.tileGlyphOff
            // glyph swaps with a short scale-through
            scale: swap.value
        }
        SpringValue { id: swap; preset: Motion.snappy }
    }
    onActiveChanged: { swap.snapTo(CCStyle.glyphSwapFrom); swap.animateTo(1) }
    Component.onCompleted: swap.snapTo(1)

    Column {
        anchors.left: glyphCircle.right
        anchors.leftMargin: Theme.spacing.s
        anchors.right: parent.right
        anchors.rightMargin: CCStyle.wideTextRight
        anchors.verticalCenter: parent.verticalCenter
        ShellText {
            objectName: "wideToggleTitle"
            width: parent.width
            text: root.title
            wrapMode: Text.WordWrap         // "Do Not Disturb" takes two lines in 152 pt
            maximumLineCount: 2
            lineHeight: 0.95
            elide: Text.ElideRight
            font.family: Theme.subheadline.family
            font.pixelSize: Theme.subheadline.pixelSize
            font.weight: Font.DemiBold
            color: root.active ? CCStyle.textOnWhite : Theme.onWallpaper
        }
        ShellText {
            objectName: "wideToggleValue"
            width: parent.width
            text: root.value
            elide: Text.ElideRight
            font: Theme.footnote
            color: root.active ? CCStyle.textOnWhiteSecondary : Theme.onWallpaperSecondary
        }
    }

    TapHandler {
        id: tap
        gesturePolicy: TapHandler.DragThreshold
        longPressThreshold: CCStyle.longPressSeconds
        onTapped: {
            Haptics.selection()
            root.clicked()
        }
        onLongPressed: {
            Haptics.impact(Haptics.Medium)
            root.longPressed()
        }
    }
}
