import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// Painted preview of a built-in wallpaper (see Wallpapers.js), with Home / Lock tags.
Item {
    id: thumb
    property var entry
    property bool isHome: false
    property bool isLock: false
    readonly property bool solid: entry ? entry.solid === true : false
    readonly property var colors: entry && !solid ? (KitTheme.dark ? entry.dark : entry.light) : ["#000", "#000", "#000", "#000"]
    readonly property color plain: entry && solid ? (KitTheme.dark ? entry.dark : entry.light) : "#000000"
    signal clicked()

    Rectangle {
        id: art
        anchors.fill: parent
        radius: 14
        clip: true
        color: thumb.plain
        gradient: thumb.solid ? null : gradientArt
        Gradient {
            id: gradientArt
            GradientStop { position: 0.0; color: thumb.colors[0] }
            GradientStop { position: 0.55; color: thumb.colors[1] }
            GradientStop { position: 1.0; color: thumb.colors[2] }
        }
        Rectangle { visible: !thumb.solid; x: parent.width * 0.32; y: parent.height * 0.5; width: parent.width * 0.58; height: width; radius: width / 2; color: thumb.colors[3]; opacity: 0.55 }
        Rectangle { visible: !thumb.solid; x: parent.width * 0.08; y: parent.height * 0.24; width: parent.width * 0.5; height: width; radius: width / 2; color: thumb.colors[2]; opacity: 0.4 }
        // A hint of lock-screen furniture so the preview reads as a phone screen.
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.12; width: parent.width * 0.5; height: 6; radius: 3; color: "#FFFFFF"; opacity: 0.85 }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.12 + 14; width: parent.width * 0.3; height: 4; radius: 2; color: "#FFFFFF"; opacity: 0.5 }
    }
    Rectangle {
        anchors.fill: art
        radius: art.radius
        color: "transparent"
        border.width: 2.5
        border.color: KitTheme.accent
        // The selection ring fades and settles in with a spring instead of snapping.
        readonly property bool on: thumb.isHome || thumb.isLock
        opacity: on ? 1 : 0
        scale: on ? 1 : 1.04
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
    }
    Row {
        anchors.bottom: art.bottom
        anchors.bottomMargin: 8
        anchors.horizontalCenter: art.horizontalCenter
        spacing: 4
        Repeater {
            model: [thumb.isHome ? "Home" : "", thumb.isLock ? "Lock" : ""].filter(t => t !== "")
            delegate: Rectangle {
                required property string modelData
                width: tag.implicitWidth + 12
                height: 18
                radius: 9
                color: KitTheme.accent
                KitText { id: tag; anchors.centerIn: parent; text: modelData; font.pixelSize: KitTheme.caption2.pixelSize; font.weight: Font.DemiBold; color: "#FFFFFF" }
            }
        }
    }
    KitText {
        anchors.top: art.bottom
        anchors.topMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        text: thumb.entry ? thumb.entry.name : ""
        font: KitTheme.footnote
        color: KitTheme.secondaryLabel
    }
    MouseArea {
        anchors.fill: parent
        onClicked: { KitHaptics.selection(); thumb.clicked() }
    }
}
