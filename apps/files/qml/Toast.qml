import QtQuick
import Tessera.Kit

// A short confirmation pill near the bottom ("Opening in another app").
Item {
    id: root
    property real bottomOffset: KitTheme.safeBottom + 24
    property bool shown: false
    function show(message) {
        label.text = message
        shown = true
        hideTimer.restart()
    }

    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    y: (parent ? parent.height : 0) - bottomOffset - height
    width: Math.min(label.implicitWidth + 2 * KitTheme.spacing.xl, (parent ? parent.width : 320) - 2 * KitTheme.margin)
    height: 40
    opacity: shown ? 1 : 0
    visible: opacity > 0.01
    scale: shown ? 1 : 0.92
    Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
    Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }

    Timer { id: hideTimer; interval: 2200; onTriggered: root.shown = false }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: KitTheme.dark ? "#3A3A3C" : "#2C2C2E"
    }
    KitText {
        id: label
        objectName: "toastText"
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 2 * KitTheme.spacing.l)
        color: "#FFFFFF"
        font: KitTheme.subheadline
        horizontalAlignment: Text.AlignHCenter
    }
}
