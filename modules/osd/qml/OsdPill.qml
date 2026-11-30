// OsdPill — slim vertical level pill (volume or brightness).
// Level fill follows the value through a spring; the pill itself can be dragged
// 1:1 to change the value. `grown` makes it swell slightly (keys held / repeated).
import QtQuick
import Tessera.Core

Item {
    id: root

    property real level: 0           // 0..1 displayed value
    property string iconName: ""
    property bool grown: false
    readonly property bool dragging: touch.pressed
    // user dragged the pill to this level
    signal userLevel(real value)
    signal interacting(bool active)

    implicitWidth: 48
    implicitHeight: 200
    width: implicitWidth
    height: implicitHeight

    readonly property real pillRadius: width / 2

    SpringValue { id: lvl; preset: Motion.interactive; value: root.level }
    SpringValue { id: grow; preset: Motion.bouncy; value: 1 }
    onLevelChanged: if (!touch.pressed) lvl.animateTo(level)
    onGrownChanged: grow.animateTo(grown || touch.pressed ? 1.12 : 1.0)

    transform: Scale {
        origin.x: root.width / 2
        origin.y: root.height / 2
        xScale: grow.value
        yScale: 1 + (grow.value - 1) * 0.5
    }

    Material {
        anchors.fill: parent
        kind: "thick"
        radius: root.pillRadius
    }
    Rectangle {
        anchors.fill: parent
        radius: root.pillRadius
        color: "transparent"
        border.width: 0.5
        border.color: ShellState.darkMode ? Qt.rgba(1, 1, 1, 0.14) : Theme.separator
    }

    // level fill
    Rectangle {
        id: fill
        objectName: "osdFill"
        width: parent.width
        height: Math.min(parent.height, Math.max(0, lvl.value) * parent.height)
        anchors.bottom: parent.bottom
        visible: height > 0.5
        radius: Math.min(root.pillRadius, height / 2)
        color: ShellState.darkMode ? Qt.rgba(1, 1, 1, 0.88) : Qt.rgba(0.2, 0.2, 0.22, 0.82)
    }

    Icon {
        objectName: "osdIcon"
        name: root.iconName
        size: 20
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.spacing.m
        color: fill.height > root.width * 0.9 ? (ShellState.darkMode ? Qt.rgba(0.1, 0.1, 0.11, 0.9) : Qt.rgba(1, 1, 1, 0.95))
                                              : Theme.label
    }

    MouseArea {
        id: touch
        objectName: "osdPillTouch"
        anchors.fill: parent
        anchors.leftMargin: -Theme.spacing.l
        anchors.rightMargin: -Theme.spacing.l
        property bool atEnd: false
        function setFrom(y) {
            var v = Math.max(0, Math.min(1, 1 - y / root.height))
            lvl.snapTo(v)
            root.userLevel(v)
            var end = v <= 0 || v >= 1
            if (end && !atEnd) Haptics.impact()
            atEnd = end
        }
        function finish() {
            atEnd = false
            grow.animateTo(root.grown ? 1.12 : 1.0)
            lvl.animateTo(root.level)
            root.interacting(false)
        }
        onPressed: (m) => { root.interacting(true); grow.animateTo(1.12); setFrom(m.y) }
        onPositionChanged: (m) => setFrom(m.y)
        onReleased: finish()
        onCanceled: finish()
    }
}
