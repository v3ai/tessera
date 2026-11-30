// WheelColumn - one snapping picker wheel.
//   WheelColumn { count: 24; modulo: 24; labelAt: (i) => pad(i); value: 9; onPicked: (v) => ... }
// `value` is the logical value (0 .. modulo-1, or the index when modulo is 0). With a modulo the wheel
// repeats endlessly. `picked` fires live while the user turns the wheel (with a selection tick).
import QtQuick
import Tessera.Kit

Item {
    id: root
    property int count: 0                       // list length (before repetition)
    property int modulo: 0                      // > 0: wrap around
    property var labelAt: function (i) { return String(i) }
    property int value: 0
    property real itemHeight: 36
    property int alignment: Text.AlignHCenter
    signal picked(int v)

    implicitWidth: 72
    implicitHeight: itemHeight * 5

    readonly property int _repeats: modulo > 0 ? 80 : 1
    readonly property int _total: modulo > 0 ? modulo * _repeats : count
    readonly property int current: lv.currentIndex >= 0 ? _valueFor(lv.currentIndex) : value
    property bool _internal: false
    property int _lastIndex: -1

    function _indexFor(v) { return modulo > 0 ? modulo * (_repeats / 2) + v : v }
    function _valueFor(i) { return modulo > 0 ? i % modulo : i }
    function _apply(force) {
        const idx = _indexFor(value)
        if (lv.count === 0 || (!force && lv.currentIndex === idx))
            return
        _internal = true
        lv.positionViewAtIndex(idx, ListView.Center)
        lv.currentIndex = idx
        _internal = false
    }
    onValueChanged: if (!lv.moving && !lv.dragging) _apply()
    onModuloChanged: _apply()
    Component.onCompleted: Qt.callLater(_apply, true)

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root.itemHeight
        radius: KitTheme.radius.small
        color: KitTheme.tertiaryFill
    }
    ListView {
        id: lv
        objectName: "wheelList"
        anchors.fill: parent
        clip: true
        model: root._total
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: (height - root.itemHeight) / 2
        preferredHighlightEnd: (height + root.itemHeight) / 2
        onCountChanged: Qt.callLater(root._apply, true)
        highlightMoveDuration: KitMotion.normal
        flickDeceleration: 2600
        maximumFlickVelocity: 3500
        boundsBehavior: Flickable.StopAtBounds
        onCurrentIndexChanged: {
            if (root._internal || currentIndex < 0)
                return
            if (moving || dragging) {
                root._lastIndex = currentIndex
                KitHaptics.selection()
                root.picked(root._valueFor(currentIndex))
            }
        }
        delegate: Item {
            required property int index
            width: lv.width
            height: root.itemHeight
            readonly property real dist: Math.abs(y + height / 2 - lv.contentY - lv.height / 2) / (lv.height / 2)
            KitText {
                anchors.fill: parent
                anchors.leftMargin: KitTheme.spacing.s
                anchors.rightMargin: KitTheme.spacing.s
                horizontalAlignment: root.alignment
                verticalAlignment: Text.AlignVCenter
                text: root.labelAt(root._valueFor(index))
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.title3.pixelSize
                font.weight: dist < 0.2 ? Font.DemiBold : Font.Normal
                opacity: Math.max(0.12, 1 - dist * 0.95)
                scale: 1 - Math.min(0.2, dist * 0.18)
            }
        }
    }
}
