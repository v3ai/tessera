// KitLoupe - magnifier capsule shown while the caret or a selection handle is dragged.
// Lives in a layer covering the window (the text fields host it in the AppWindow overlay):
//
//   KitLoupe { id: loupe; anchors.fill: parent }
//   loupe.show(editor, caretX, caretTop, caretHeight)   // point in `editor` coordinates
//   loupe.follow(editor, caretX, caretTop, caretHeight) // while dragging
//   loupe.hide()
//
// It magnifies a live copy of `source` around the point, over `background`. objectName "loupe".
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property Item source: null
    property color background: KitTheme.background
    readonly property bool shown: _shown

    // Local tokens (spec 2.18).
    readonly property QtObject metrics: QtObject {
        readonly property real width: 120
        readonly property real height: 44
        readonly property real magnification: 1.25
        readonly property real gap: 10
        readonly property real inset: 8
        readonly property var appear: ({ response: 0.25, dampingFraction: 0.8 })
    }

    property bool _shown: false
    property real _cx: 0          // caret centre in source coordinates
    property real _cy: 0
    property real _ax: 0          // anchor (caret top centre) in our coordinates
    property real _ay: 0
    visible: _shown || fade.running

    KitSpring { id: grow; value: 0; epsilon: 0.0005; preset: root.metrics.appear }
    KitSpring { id: followX; epsilon: 0.05; preset: KitMotion.interactive }
    property real _fade: 1
    NumberAnimation { id: fade; target: root; property: "_fade"; to: 0; duration: KitMotion.fast }

    function _place(item, x, top, height) {
        source = item
        _cx = x
        _cy = top + height / 2
        var p = item.mapToItem(root, x, top)
        _ax = p.x
        _ay = p.y
    }
    function show(item, x, top, height) {
        _place(item, x, top, height)
        followX.snapTo(_lensX())
        fade.stop()
        _fade = 1
        _shown = true
        if (KitMotion.reduced) {
            grow.snapTo(1)
        } else {
            grow.snapTo(0)
            grow.animateTo(1, 0)
        }
    }
    function follow(item, x, top, height) {
        if (!_shown)
            return show(item, x, top, height)
        _place(item, x, top, height)
        followX.animateTo(_lensX(), 0)
    }
    function hide() {
        if (!_shown)
            return
        _shown = false
        grow.stop()
        fade.from = _fade
        fade.start()
    }
    function _lensX() {
        return Math.max(metrics.inset, Math.min(width - metrics.inset - metrics.width, _ax - metrics.width / 2))
    }

    Item {
        id: lens
        objectName: "loupe"
        width: root.metrics.width
        height: root.metrics.height
        x: followX.value
        y: Math.max(root.metrics.inset, root._ay - root.metrics.gap - height)
        opacity: (KitMotion.reduced ? 1 : Math.min(1, Math.max(0, grow.value))) * root._fade
        scale: KitMotion.reduced ? 1 : 0.4 + 0.6 * grow.value
        // Grows out of (and shrinks back to) the caret point.
        transform: Translate {
            x: (1 - Math.min(1, grow.value)) * (root._ax - lens.x - lens.width / 2)
            y: (1 - Math.min(1, grow.value)) * (root._ay - lens.y - lens.height / 2)
        }

        Rectangle {
            id: capsule
            anchors.fill: parent
            radius: height / 2
            color: root.background
            border.width: KitTheme.hairline
            border.color: KitTheme.separator
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: KitTheme.shadow
                shadowVerticalOffset: 4
                shadowBlur: 0.7
            }
        }
        Item {
            anchors.fill: parent
            anchors.margins: 1
            clip: true
            ShaderEffectSource {
                id: copy
                width: parent.width
                height: parent.height
                live: true
                hideSource: false
                sourceItem: root._shown || fade.running ? root.source : null
                readonly property real sw: width / root.metrics.magnification
                readonly property real sh: height / root.metrics.magnification
                sourceRect: Qt.rect(root._cx - sw / 2, root._cy - sh / 2, sw, sh)
            }
        }
    }
}
