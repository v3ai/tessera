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
    property bool silent: false      // ringer is silenced: shows a small badge at the top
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
    // rubber-band stretch when the finger is past either end (fraction of height)
    SpringValue { id: stretch; preset: Motion.interactive; value: 0 }
    property bool _stretchFromBottom: true
    onGrownChanged: grow.animateTo(grown || touch.pressed ? 1.12 : 1.0)

    // Grow only horizontally so the vertical finger mapping stays exact.
    transform: [
        Scale {
            origin.x: root.width / 2
            origin.y: root.height / 2
            xScale: grow.value
        },
        Scale {
            origin.x: root.width / 2
            origin.y: root._stretchFromBottom ? root.height : 0
            yScale: 1 + Math.abs(stretch.value)
        }
    ]

    Material {
        anchors.fill: parent
        kind: "thick"
        radius: root.pillRadius
    }
    // neutral track tint so the specular wash of the material reads as a calm track
    Rectangle {
        anchors.fill: parent
        radius: root.pillRadius
        color: ShellState.darkMode ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(0.45, 0.45, 0.5, 0.28)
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
        objectName: "osdSilentBadge"
        visible: root.silent
        name: "notifications-disabled-symbolic"
        size: 14
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.spacing.m
        color: Theme.secondaryLabel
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
            var raw = 1 - y / root.height
            var over = raw > 1 ? raw - 1 : (raw < 0 ? raw : 0)
            if (over !== 0) root._stretchFromBottom = over < 0
            stretch.snapTo(over === 0 ? 0 : Math.min(0.08, Math.abs(over) * 0.25))
            var v = Math.max(0, Math.min(1, raw))
            lvl.snapTo(v)
            root.userLevel(v)
            var end = v <= 0 || v >= 1
            if (end && !atEnd) Haptics.impact()
            atEnd = end
        }
        function finish() {
            atEnd = false
            stretch.animateTo(0)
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
