// OsdPill - vertical level capsule next to the volume keys (volume or brightness).
//
// Two sizes: compact (a slim 10 pt line while keys are pressed) and expanded
// (48 pt wide while a finger is on it). The expansion grows horizontally toward
// the screen centre only; the outer edge stays put. Dragging changes the level
// relative to the touch-down value, 1:1 over the capsule height, and rubber-bands
// past either end. `bumpLimit(up)` plays the key-at-limit stretch.
import QtQuick
import Tessera.Core

Item {
    id: root

    property real level: 0           // 0..1 displayed value
    property string iconName: ""
    property bool silent: false      // ringer silenced: red badge at the top (expanded)
    property string side: "right"    // which screen edge the capsule hugs
    property Item sharedBackdrop: null  // Osd's MaterialBackdrop (null: a plain Material)
    readonly property bool dragging: touch.pressed
    readonly property bool expanded: touch.pressed
    // 0 compact .. 1 expanded
    readonly property real expansion: ex.value

    // Geometry (spec 7.2): compact 10 x 148 r5 inset 6; expanded 48 x 180 r24 inset 12.
    readonly property real compactWidth: 10
    readonly property real compactHeight: 148
    readonly property real expandedWidth: 48
    readonly property real expandedHeight: 180
    readonly property real compactInset: 6
    readonly property real expandedInset: 12
    readonly property real inset: Motion.mix(compactInset, expandedInset, ex.value)
    readonly property real capsuleWidth: Motion.mix(compactWidth, expandedWidth, ex.value)
    readonly property real capsuleHeight: Motion.mix(compactHeight, expandedHeight, ex.value)

    // Local spring tokens until core has them (core-request C-2).
    readonly property var pressPreset: ({ response: 0.25, dampingFraction: 0.75 })
    readonly property var releasePreset: ({ response: 0.30, dampingFraction: 0.60 })

    // user dragged the pill to this level
    signal userLevel(real value)
    signal interacting(bool active)
    // a horizontal flick toward the edge: hide now
    signal flungAway()

    // The item spans from the screen edge across the expanded footprint, so the
    // touch area never moves; the owner puts its outer edge on the screen edge.
    width: expandedWidth + expandedInset
    height: expandedHeight

    SpringValue { id: lvl; preset: Motion.snappy; value: root.level }
    SpringValue { id: ex; preset: root.pressPreset; value: 0 }
    onLevelChanged: if (!touch.pressed) lvl.animateTo(level)
    // stretch along the long axis (fraction of the height); sign = direction
    SpringValue { id: stretch; preset: root.releasePreset; value: 0 }
    property bool _stretchFromBottom: true

    function bumpLimit(up: var): void {
        _stretchFromBottom = !up
        stretch.snapTo(0.06)
        stretch.animateTo(0)
    }

    Item {
        id: capsule
        objectName: "osdCapsule"
        width: root.capsuleWidth
        height: root.capsuleHeight
        anchors.verticalCenter: parent.verticalCenter
        // outer edge `inset` away from the screen edge; grows toward the centre
        x: root.side === "left" ? root.inset : root.width - root.inset - width
        readonly property real r: width / 2

        transform: Scale {
            origin.x: capsule.width / 2
            origin.y: root._stretchFromBottom ? capsule.height : 0
            yScale: 1 + Math.abs(stretch.value)
            xScale: 1 - 0.25 * Math.abs(stretch.value)
        }

        Material {
            anchors.fill: parent
            backdrop: root.sharedBackdrop
            kind: "thin"
            radius: capsule.r
        }
        // dark glass track
        Rectangle {
            objectName: "osdTrack"
            anchors.fill: parent
            radius: capsule.r
            color: Qt.rgba(0, 0, 0, 0.35)
        }

        // level fill
        Rectangle {
            id: fill
            objectName: "osdFill"
            width: parent.width
            height: Math.min(parent.height, Math.max(0, lvl.value) * parent.height)
            anchors.bottom: parent.bottom
            visible: height > 0.5
            radius: Math.min(capsule.r, height / 2)
            color: Qt.rgba(1, 1, 1, 0.92)
        }

        Icon {
            objectName: "osdSilentBadge"
            visible: root.silent
            opacity: ex.value
            name: "notifications-disabled-symbolic"
            size: 14
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Theme.spacing.m
            color: Theme.red
        }

        Icon {
            objectName: "osdIcon"
            name: root.iconName
            size: 16
            opacity: Motion.map(ex.value, 0.4, 1, 0, 1)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            color: fill.height > 12 + 8 ? Qt.rgba(0.1, 0.1, 0.11, 0.9) : Qt.rgba(1, 1, 1, 0.95)
        }
    }

    MouseArea {
        id: touch
        objectName: "osdPillTouch"
        anchors.fill: parent
        anchors.leftMargin: -Theme.spacing.s
        anchors.rightMargin: -Theme.spacing.s
        preventStealing: true
        property bool atEnd: false
        property real startY: 0
        property real startX: 0
        property real startLevel: 0
        property real lastX: 0
        property real lastT: 0
        property real vx: 0
        function setFrom(y: var): void {
            var raw = startLevel - (y - startY) / root.expandedHeight
            var over = raw > 1 ? raw - 1 : (raw < 0 ? raw : 0)
            if (over !== 0) {
                root._stretchFromBottom = over < 0
                stretch.snapTo(0.12 * Motion.rubberBand(Math.abs(over) * root.expandedHeight, root.expandedHeight, 0.55) / root.expandedHeight)
            } else {
                stretch.snapTo(0)
            }
            var v = Motion.clamp(raw, 0, 1)
            lvl.snapTo(v)
            root.userLevel(v)
            var end = v <= 0 || v >= 1
            if (end && !atEnd)
                Haptics.impact(Haptics.Rigid)
            atEnd = end
        }
        function finish(): void {
            atEnd = false
            stretch.animateTo(0)
            ex.animateTo(0)
            lvl.animateTo(root.level)
            root.interacting(false)
        }
        onPressed: (m) => {
            root.interacting(true)
            ex.animateTo(1)
            startY = m.y; startX = m.x; lastX = m.x; lastT = Date.now(); vx = 0
            startLevel = root.level
            atEnd = startLevel <= 0 || startLevel >= 1
        }
        onPositionChanged: (m) => {
            var now = Date.now(), dt = (now - lastT) / 1000
            if (dt > 0.002) { vx = 0.6 * (m.x - lastX) / dt + 0.4 * vx; lastX = m.x; lastT = now }
            setFrom(m.y)
        }
        onReleased: (m) => {
            var outward = root.side === "left" ? -vx : vx
            var dx = root.side === "left" ? startX - m.x : m.x - startX
            var rest = Date.now() - lastT > 80
            finish()
            if (!rest && outward > 400 && dx > 12 && Math.abs(dx) > Math.abs(m.y - startY))
                root.flungAway()
        }
        onCanceled: finish()
    }
}
