// Popover - an anchored card: the shared base of button menus, the compact date editor and the
// anchored action sheet. It grows out of the control that opened it and shrinks back into it;
// no dim; a tap outside closes it (and is swallowed); Escape closes it.
//
//   Popover { id: pop; anchors.fill: parent; preferredWidth: 250
//             Column { width: pop.cardWidth; ... } }       // content = children, scrolls when too tall
//   pop.open(button)          // or pop.openAt(Qt.rect(x, y, w, h)) in popover coordinates
//
// Placement: below the source with an 8 pt gap if the whole card fits, else above, else on the
// side with more room (clamped, scrolling). Horizontally: aligned with the source's leading edge
// when its centre is in the leading third of the window, trailing edges in the trailing third,
// centred otherwise; 8 pt window margins. `above` tells content to reverse its order when it
// wants the first item nearest the finger.
import QtQuick
import QtQuick.Window

Overlay {
    id: root
    property real preferredWidth: 250
    property real gap: 8
    property real margin: 8
    property real radius: KitTheme.panelRadius
    property bool closeOnOutsideTap: true
    property bool material: true                 // false: the content draws its own background
    // Outside an AppWindow, cover the whole window while open (so a popover declared inside a
    // small control still places itself and catches outside taps). Inside one it uses the overlay.
    property bool coverWindow: false
    readonly property Item sourceItem: _source
    default property alias content: body.data
    readonly property real cardWidth: card.width
    readonly property bool presented: _shown
    readonly property bool above: _above
    readonly property real availableHeight: _avail
    readonly property alias card: card
    readonly property alias flickable: flick
    signal opened()
    signal closed()                              // fully gone
    signal dismissedOutside()                    // tap outside / Escape

    property bool _shown: false
    property Item _source: null
    property bool _above: false
    property real _avail: height
    property rect _src: Qt.rect(width / 2, height / 2, 0, 0)
    visible: _shown || spring.running || spring.value > 0.001 || fade.running

    readonly property real _contentH: body.childrenRect.height

    KitSpring { id: spring; epsilon: 0.0005; preset: KitMotion.popIn; value: 0 }
    // Reduce motion: an opacity cross-fade in place instead of the zoom.
    property real _fadeValue: 0
    NumberAnimation { id: fade; target: root; property: "_fadeValue"; duration: KitMotion.crossFade }
    Connections {
        target: spring
        function onSettled() { if (!root._shown && spring.value < 0.01) root.closed() }
    }
    Connections {
        target: fade
        function onFinished() { if (!root._shown) root.closed() }
    }

    function _cover() {
        _attach()
        if (!coverWindow || !Window.window)
            return
        const host = Window.window.overlay ? Window.window.overlay : Window.window.contentItem
        if (parent !== host) {
            parent = host
            anchors.fill = host
        }
    }
    function open(source) {
        _cover()
        _source = source || null
        const r = source ? source.mapToItem(root, 0, 0, source.width, source.height) : Qt.rect(width / 2, height / 2, 0, 0)
        openAt(r)
    }
    function openAt(rect) {
        _cover()
        _src = rect
        _place()
        _shown = true
        if (KitMotion.reduced) {
            spring.snapTo(1)
            fade.from = _fadeValue
            fade.to = 1
            fade.restart()
        } else {
            _fadeValue = 1
            spring.preset = KitMotion.popIn
            spring.animateTo(1, 0)
        }
        keys.forceActiveFocus()
        opened()
    }
    function close() {
        if (!_shown)
            return
        _shown = false
        _source = null
        if (KitMotion.reduced) {
            spring.snapTo(0)
            fade.from = _fadeValue
            fade.to = 0
            fade.restart()
        } else {
            spring.preset = KitMotion.popOut
            spring.animateTo(0, 0)
        }
    }
    // Re-run placement (e.g. after the content changed height while open).
    function reposition() { _place() }

    function _place() {
        const h = Math.max(0, height), w = Math.max(0, width)
        const want = _contentH
        const bottomLimit = h - KitTheme.safeBottom - margin
        // Never above the status bar of an edge-to-edge window.
        const topLimit = root.KitSafeArea.top + margin
        const belowTop = _src.y + _src.height + gap
        const aboveBottom = _src.y - gap
        let top, avail
        if (belowTop + want <= bottomLimit) {
            _above = false
            top = belowTop
            avail = bottomLimit - belowTop
        } else if (aboveBottom - want >= topLimit) {
            _above = true
            top = aboveBottom - want
            avail = aboveBottom - topLimit
        } else if (bottomLimit - belowTop >= aboveBottom - topLimit) {
            _above = false
            top = belowTop
            avail = Math.max(44, bottomLimit - belowTop)
        } else {
            _above = true
            avail = Math.max(44, aboveBottom - topLimit)
            top = aboveBottom - Math.min(want, avail)
        }
        _avail = avail
        card.y = Math.max(topLimit, top)
        // horizontal
        const cw = Math.min(preferredWidth, w - 2 * margin)
        const cx = _src.x + _src.width / 2
        let x
        if (cx < w / 3)
            x = _src.x
        else if (cx > 2 * w / 3)
            x = _src.x + _src.width - cw
        else
            x = cx - cw / 2
        card.x = KitMotion.clamp(x, margin, w - margin - cw)
    }

    Item {
        id: keys
        focus: true
        Keys.onEscapePressed: { root.close(); root.dismissedOutside() }
    }

    // Outside taps close the card and never reach the content below.
    MouseArea {
        anchors.fill: parent
        enabled: root._shown
        onPressed: (m) => {
            if (root.closeOnOutsideTap) {
                root.close()
                root.dismissedOutside()
            }
        }
    }

    Item {
        id: card
        objectName: "popoverCard"
        width: Math.min(root.preferredWidth, root.width - 2 * root.margin)
        height: Math.min(root._contentH, root._avail)
        readonly property real progress: KitMotion.clamp(spring.value, 0, 1.2)
        // Grow from the corner nearest the source centre.
        readonly property real originX: KitMotion.clamp(root._src.x + root._src.width / 2 - x, 0, width)
        readonly property real originY: root._above ? height : 0
        opacity: KitMotion.reduced ? root._fadeValue
                 : (root._shown ? KitMotion.clamp(spring.value / 0.4, 0, 1) : KitMotion.clamp(spring.value / 0.6, 0, 1))
        transform: Scale {
            origin.x: card.originX
            origin.y: card.originY
            xScale: KitMotion.reduced ? 1 : 0.2 + 0.8 * card.progress
            yScale: KitMotion.reduced ? 1 : 0.2 + 0.8 * card.progress
        }
        // Swallow taps on the card itself (they must not close it).
        MouseArea { anchors.fill: parent; enabled: root._shown }

        KitShadow { anchors.fill: parent; radius: root.radius; kind: "panel"; visible: root.material }
        KitMaterial {
            anchors.fill: parent
            visible: root.material
            radius: root.radius
            source: root.windowContent
            syncKey: spring.value + card.x + card.y
        }
        Flickable {
            id: flick
            anchors.fill: parent
            contentHeight: root._contentH
            interactive: contentHeight > height + 0.5
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Item {
                id: body
                width: card.width
                height: root._contentH
            }
        }
    }
}
