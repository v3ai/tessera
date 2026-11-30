// Toast - a short message that slides in from the top and leaves by itself.
//   toast.show("Link copied")
import QtQuick
import Tessera.Kit

Item {
    id: root
    property string text: ""
    property bool shown: false
    property int duration: 2200
    readonly property real amount: spring.value

    function show(message) {
        text = message
        shown = true
        spring.animateTo(1, 0)
        hide.restart()
        KitHaptics.notification(KitHaptics.Success)
    }

    width: pill.width
    height: pill.height
    visible: spring.value > 0.001 || spring.running
    z: 5000

    KitSpring {
        id: spring
        preset: KitMotion.snappy
        epsilon: 0.0005
    }
    Timer {
        id: hide
        interval: root.duration
        onTriggered: { root.shown = false; spring.animateTo(0, 0) }
    }

    Rectangle {
        id: pill
        objectName: "toast"
        width: label.implicitWidth + 2 * KitTheme.spacing.xl
        height: 40
        radius: 20
        y: -height - 8 + (height + 8 + KitTheme.spacing.m) * root.amount
        opacity: KitMotion.clamp(root.amount * 1.5, 0, 1)
        color: KitTheme.dark ? "#3A3A3C" : "#1C1C1E"
        KitText {
            id: label
            objectName: "toastText"
            anchors.centerIn: parent
            text: root.text
            color: "#FFFFFF"
            font.family: KitTheme.fontFamily
            font.pixelSize: 15
            font.weight: Font.Medium
            elide: Text.ElideNone
        }
    }
}
