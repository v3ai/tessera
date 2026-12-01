import QtQuick
import Tessera.Kit

// A short confirmation pill near the bottom ("Opening in another app"), optionally with one action
// ("Moved “x” to the Trash   Undo"): show(message, actionText, ms) and handle `action()`.
Item {
    id: root
    property real bottomOffset: KitTheme.safeBottom + 24
    property bool shown: false
    property string actionText: ""
    signal action()
    function show(message, actionText, ms) {
        label.text = message
        root.actionText = actionText || ""
        hideTimer.interval = ms || 2200
        shown = true
        hideTimer.restart()
    }
    function hide() { shown = false }

    z: 50
    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    y: (parent ? parent.height : 0) - bottomOffset - height
    readonly property real _actionRoom: actionText !== "" ? actionLabel.implicitWidth + KitTheme.spacing.xl : 0
    width: Math.min(label.implicitWidth + _actionRoom + 2 * KitTheme.spacing.xl, (parent ? parent.width : 320) - 2 * KitTheme.margin)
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
        x: root.actionText !== "" ? KitTheme.spacing.xl : (parent.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, parent.width - 2 * KitTheme.spacing.l - root._actionRoom)
        color: "#FFFFFF"
        font: KitTheme.subheadline
        horizontalAlignment: Text.AlignHCenter
    }
    KitText {
        id: actionLabel
        objectName: "undoButton"
        visible: root.actionText !== ""
        anchors.right: parent.right
        anchors.rightMargin: KitTheme.spacing.xl
        anchors.verticalCenter: parent.verticalCenter
        text: root.actionText
        color: "#5AA2FF"
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Button
        Accessible.name: text
        MouseArea {
            anchors.fill: parent
            anchors.margins: -KitTheme.spacing.m
            enabled: root.shown
            onClicked: { root.shown = false; root.action() }
        }
    }
}
