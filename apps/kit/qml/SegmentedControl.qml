// SegmentedControl - 2..5 mutually exclusive options with a sliding thumb.
//   SegmentedControl { model: ["Day", "Week", "Month"]; onActivated: (i) => ... }
//   model entries: "Text" or { text, icon } (icon-only when text is empty)
// Segment items are named "segment<i>", the thumb "segmentThumb".
//
// One input handler covers the whole control:
//  * tap an unselected segment: its label dims while pressed, the press follows the finger, and
//    the release selects the segment under it;
//  * press the selected segment: the thumb is picked up (shrinks a little) and jumps segment by
//    segment under the finger; the release commits once;
//  * `momentary: true`: no thumb, the pressed segment highlights and fires on release.
// Programmatic `currentIndex` changes animate without haptic or signal.
import QtQuick

Item {
    id: root
    property var model: []
    property int currentIndex: 0
    property bool momentary: false
    property bool large: false
    property string cornerStyle: "capsule"       // "capsule" | "rounded" (classic radius 9 / 7)
    property bool apportionsByContent: false
    readonly property int count: model ? model.length : 0
    readonly property bool pressed: area.pressed
    signal activated(int index)

    implicitWidth: 240
    implicitHeight: Math.max(large ? 36 : 32,
                             KitTheme.styleFont("footnote", Font.Medium, { maxStep: KitTheme.chromeMaxStep }).pixelSize + 14)
    opacity: enabled ? 1 : 0.4

    Accessible.role: Accessible.PageTabList
    Accessible.name: "Segmented control"

    // ---- geometry (inset 2 pt for the thumb)
    readonly property real _inner: Math.max(0, width - 4)
    FontMetrics { id: fm; font: KitTheme.styleFont("footnote", Font.DemiBold, { maxStep: KitTheme.chromeMaxStep }) }
    function _label(i) {
        const m = model[i]
        return typeof m === "string" ? m : (m && m.text !== undefined ? m.text : "")
    }
    function _icon(i) {
        const m = model[i]
        return typeof m === "object" && m && m.icon !== undefined ? m.icon : ""
    }
    readonly property var _widths: {
        const n = count
        const out = []
        if (n === 0)
            return out
        if (!apportionsByContent) {
            for (let i = 0; i < n; ++i)
                out.push(_inner / n)
            return out
        }
        let total = 0
        for (let i = 0; i < n; ++i) {
            const w = fm.advanceWidth(_label(i)) + (_icon(i) !== "" ? 21 : 0) + 24
            out.push(w)
            total += w
        }
        for (let i = 0; i < n; ++i)
            out[i] = out[i] / Math.max(1, total) * _inner
        return out
    }
    function _segX(i) {
        let x = 2
        for (let k = 0; k < i && k < _widths.length; ++k)
            x += _widths[k]
        return x
    }
    function _segW(i) { return i >= 0 && i < _widths.length ? _widths[i] : 0 }
    function _indexAt(x) {
        if (count === 0)
            return -1
        for (let i = 0; i < count; ++i)
            if (x < _segX(i) + _segW(i))
                return i
        return count - 1
    }

    // ---- state of the current touch
    property int _pressedIndex: -1       // press following the finger (unselected start / momentary)
    property int _dragIndex: -1          // thumb picked up: segment under the finger
    readonly property int _thumbIndex: _dragIndex >= 0 ? _dragIndex : currentIndex

    // Thumb motion: `segment` after a tap, `thumb` while dragged segment by segment.
    property bool _dragMove: false
    property bool _thumbPicked: false

    Rectangle {
        anchors.fill: parent
        radius: root.cornerStyle === "rounded" ? 9 : height / 2
        color: KitTheme.controlFill
    }

    // Dividers between two unselected neighbours; they fade out next to the thumb.
    Repeater {
        model: Math.max(0, root.count - 1)
        delegate: Rectangle {
            required property int index
            readonly property real dx: root._segX(index + 1)
            readonly property real dist: Math.abs(dx - (thumbBox.x + root._segW(root._thumbIndex) / 2))
            x: dx - width / 2
            y: (root.height - height) / 2
            width: 1
            height: 16
            color: KitTheme.separator
            opacity: root.momentary ? 1 : KitMotion.clamp((dist - root._segW(root._thumbIndex) / 2) / (root._segW(root._thumbIndex) / 2 + 0.01), 0, 1)
        }
    }

    Item {
        id: thumbBox
        objectName: "segmentThumb"
        visible: !root.momentary && root.count > 0 && root.currentIndex >= 0
        x: root._segX(root._thumbIndex)
        Behavior on x { KitSpringBehavior { preset: root._dragMove ? KitMotion.thumb : KitMotion.segment } }
        y: 2
        width: root._segW(root._thumbIndex)
        height: root.height - 4
        scale: root._thumbPicked ? 0.95 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.press; epsilon: 0.002 } }
        KitShadow {
            anchors.fill: parent
            radius: thumb.radius
            visible: !KitTheme.dark
        }
        Rectangle {
            id: thumb
            anchors.fill: parent
            radius: root.cornerStyle === "rounded" ? 7 : height / 2
            color: KitTheme.segmentThumb
            antialiasing: true
        }
    }

    Repeater {
        model: root.model
        delegate: Item {
            id: seg
            required property int index
            objectName: "segment" + index
            x: root._segX(index)
            y: 2
            width: root._segW(index)
            height: root.height - 4
            readonly property bool selected: !root.momentary && root._thumbIndex === index
            readonly property bool pressedHere: root._pressedIndex === index
            Accessible.role: Accessible.RadioButton
            Accessible.name: root._label(index)
            Accessible.checkable: true
            Accessible.checked: root.currentIndex === index

            Rectangle {   // momentary highlight
                anchors.fill: parent
                visible: root.momentary
                radius: root.cornerStyle === "rounded" ? 7 : height / 2
                color: KitTheme.pressedFill
                opacity: seg.pressedHere ? 1 : 0
            }
            Row {
                anchors.centerIn: parent
                spacing: 4
                opacity: seg.pressedHere && !seg.selected && !root.momentary ? 0.5 : 1
                KitIcon {
                    visible: root._icon(seg.index) !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: visible ? root._icon(seg.index) : "info"
                    size: 17
                    color: KitTheme.label
                }
                KitText {
                    visible: text !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, seg.width - 12 - (root._icon(seg.index) !== "" ? 21 : 0))
                    horizontalAlignment: Text.AlignHCenter
                    text: root._label(seg.index)
                    // Footnote size, capped at xxxLarge like other chrome (foundations spec 3.4).
                    font: KitTheme.styleFont("footnote", seg.selected ? Font.DemiBold : Font.Medium,
                                             { maxStep: KitTheme.chromeMaxStep })
                    color: KitTheme.label
                }
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        // hit area padded to 44 pt tall
        anchors.topMargin: -Math.max(0, (KitTheme.minHit - root.height) / 2)
        anchors.bottomMargin: anchors.topMargin
        enabled: root.enabled && root.count > 0
        property int startIndex: -1
        property real pressX: 0
        // Inside the control plus slack (2.3): a release outside cancels the press.
        function inside(m) {
            const slack = KitTheme.hysteresis + 70
            return m.x >= -slack && m.x <= width + slack && m.y >= -slack && m.y <= height + slack
        }
        onPressed: (m) => {
            const i = root._indexAt(m.x)
            startIndex = i
            pressX = m.x
            root._dragMove = false
            if (!root.momentary && i === root.currentIndex) {
                root._dragIndex = i           // picked up
                root._thumbPicked = true
                preventStealing = true
            } else {
                root._pressedIndex = i
            }
        }
        onPositionChanged: (m) => {
            const i = inside(m) ? root._indexAt(m.x) : -1
            if (root._dragIndex >= 0) {
                if (i >= 0 && i !== root._dragIndex) {
                    root._dragMove = true
                    root._dragIndex = i
                    KitHaptics.selection(root)
                }
            } else {
                root._pressedIndex = i
            }
        }
        onReleased: (m) => {
            const over = inside(m) ? root._indexAt(m.x) : -1
            if (root._dragIndex >= 0) {
                const target = over >= 0 ? root._dragIndex : startIndex
                root._dragMove = false
                if (target !== root.currentIndex) {
                    root.currentIndex = target
                    root._dragIndex = -1
                    root.activated(target)
                } else {
                    root._dragIndex = -1
                }
            } else if (over >= 0 && root._pressedIndex === over) {
                if (root.momentary) {
                    KitHaptics.selection(root)
                    root.activated(over)
                } else if (over !== root.currentIndex) {
                    root.currentIndex = over
                    KitHaptics.selection(root)
                    root.activated(over)
                }
            }
            reset()
        }
        onCanceled: {
            root._dragIndex = -1
            reset()
        }
        function reset() {
            root._pressedIndex = -1
            root._dragMove = false
            preventStealing = false
            root._thumbPicked = false
        }
    }
}
