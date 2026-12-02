// WheelPicker - one snapping wheel of text values.
//   WheelPicker { model: ["00", "01", ...]; value: 7; onMoved: (i) => ... }
// `value` is the selected index in `model`; `wrap` loops past the ends. The row in the middle
// is the selection; rows fade and shrink with their distance from it. Flicks settle on a row
// and tick a haptic per row.
import QtQuick
import Tessera.Kit

Item {
    id: root
    // Spoken as an adjustable value: "min: 05"; increase / decrease step one row.
    Accessible.role: Accessible.SpinBox
    Accessible.name: (unit !== "" ? unit + ": " : "") + (count > 0 ? String(model[((value % count) + count) % count]) : "")
    Accessible.onIncreaseAction: root.setValue(root.value + 1)
    Accessible.onDecreaseAction: root.setValue(root.value - 1)
    property var model: []
    property int value: 0
    property bool wrap: true
    property real itemHeight: 40
    property int rows: 5
    property real fontSize: 23
    property string unit                         // small label next to the selection ("min")
    property real textWidth: width               // width of the value column (unit label sits after it)
    property real unitInset: 6
    property int alignment: Text.AlignHCenter
    signal moved(int index)

    readonly property int count: model.length
    readonly property int cycles: wrap ? 400 : 1
    readonly property real centerOffset: (height - itemHeight) / 2
    property bool _internal: false
    property int _target: 0

    implicitWidth: 80
    implicitHeight: itemHeight * rows
    clip: true

    function setValue(i) {
        if (count === 0)
            return
        const target = ((i % count) + count) % count
        if (_target % count === target && root.value === target) {
            return
        }
        const cur = _target
        let base = cur - (cur % count)
        if (!wrap)
            base = 0
        _internal = true
        _target = base + target
        _place()
        root.value = target
    }
    function _place() {
        _internal = true
        view.currentIndex = _target
        view.contentY = _target * itemHeight - centerOffset
        _internal = false
    }
    onValueChanged: {
        if (!_internal && view.currentIndex % Math.max(1, count) !== value)
            setValue(value)
    }
    onVisibleChanged: if (visible) Qt.callLater(root._place)
    onHeightChanged: Qt.callLater(root._place)
    onCountChanged: Qt.callLater(function () {
        // The model changed (24 h <-> 12 h): the list restarted, put the selection back.
        if (root.count === 0)
            return
        root.value = Math.min(root.value, root.count - 1)
        root._target = root.wrap ? root.count * Math.floor(root.cycles / 2) + root.value : root.value
        root._place()
    })

    ListView {
        id: view
        objectName: "wheelView"
        anchors.fill: parent
        model: root.count * root.cycles
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: root.centerOffset
        preferredHighlightEnd: root.centerOffset + root.itemHeight
        highlightMoveDuration: 0
        flickDeceleration: 2600
        maximumFlickVelocity: 6000
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: root.itemHeight * 6

        Component.onCompleted: {
            _internal = true
            root._target = root.wrap ? root.count * Math.floor(root.cycles / 2) + root.value : root.value
            root._place()
            _internal = false
            Qt.callLater(root._place)
        }
        onCurrentIndexChanged: {
            if (root._internal || root.count === 0 || !moving)
                return
            const v = currentIndex % root.count
            root._target = currentIndex
            if (v !== root.value) {
                root.value = v
                KitHaptics.selection()
                root.moved(v)
            }
        }

        delegate: Item {
            id: cell
            required property int index
            width: root.textWidth
            height: root.itemHeight
            // distance from the selection in rows
            readonly property real dist: Math.abs((y + height / 2) - (view.contentY + root.centerOffset + root.itemHeight / 2)) / root.itemHeight
            opacity: Math.max(0.12, 1 - dist * 0.36)
            KitText {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                horizontalAlignment: root.alignment
                text: root.model[cell.index % root.count]
                font.family: KitTheme.displayFontFamily
                font.pixelSize: root.fontSize
                font.weight: cell.dist < 0.5 ? Font.DemiBold : Font.Normal
                scale: Math.max(0.74, 1 - cell.dist * 0.1)
                color: KitTheme.label
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.setValue(cell.index % root.count)
            }
        }
    }

    KitText {
        visible: root.unit !== ""
        x: root.textWidth + root.unitInset
        y: root.centerOffset + (root.itemHeight - height) / 2
        text: root.unit
        font: KitTheme.callout
        color: KitTheme.label
        elide: Text.ElideNone
    }
}
