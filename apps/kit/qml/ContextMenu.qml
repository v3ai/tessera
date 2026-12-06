// ContextMenu - a menu over a blurred page, with or without a lifted preview of the content.
//
//   ListRow { title: "Note"; contextMenu: menu; contextMenuItems: [{ text: "Pin" }, ...] }
//       // press and hold 0.5 s: the row squeezes, lifts out as a preview, the menu grows next to
//       // it; keep the finger down and slide onto a row to choose it
//   ContextMenu { id: menu; anchors.fill: parent
//       items: [{ text: "Copy", icon: "copy" }, { text: "Delete", icon: "trash", destructive: true }]
//       onTriggered: (index) => ... }
//
//   menu.popupFor(item, rows)          // preview of `item` + menu (what ListRow.contextMenu uses)
//   menu.popupFrom(item, x, y, rows)   // menu at a point of `item`, no preview
//   menu.popupAt(x, y, rows)           // menu at a point of the overlay, no preview
//
// Rows: see MenuPanel (text, subtitle, icon, destructive, disabled, checked, inline sections).
// Context menus hide disabled rows and list destructive rows last; triggered(index) and the row
// objectNames ("menuItem<i>") use the declared index. `title` adds a header. While the finger
// that opened the menu is still down, scrubMove / scrubRelease (scene coordinates) highlight and
// choose rows; ListRow forwards them by itself, also for apps that open the menu from
// onLongPressed with popupFrom(row, ...). Inside an AppWindow the menu moves into the overlay
// layer and blurs the window content; set `backdropSource` (a sibling, never an ancestor) to blur
// something else. Software renderer: a plain dim. Only one menu at a time.
import QtQuick
import QtQuick.Effects

Overlay {
    id: root
    property var items: []
    property string title
    property Item backdropSource: null
    property Component previewComponent: null     // replaces the live snapshot of the source
    property real previewRadius: 13
    property color previewColor: KitTheme.groupedRowBackground   // behind a transparent source
    readonly property bool presented: _shown
    readonly property Item source: _source
    readonly property bool previewShown: _source !== null
    signal triggered(int index)
    signal dismissed()
    signal previewActivated()

    // Rows of the menu that is open now: `items`, or the list given to a popup call.
    property var _active: items
    readonly property Item _blurSource: backdropSource ? backdropSource : windowContent
    property bool _shown: false
    property Item _source: null
    property bool _hiding: false          // the source is hidden while its preview is out
    property bool _choosing: false
    property real _px: width / 2
    property real _py: height / 2
    property rect _srcRect: Qt.rect(0, 0, 0, 0)
    // The backdrop, preview and menu are built at the first popup and kept: apps declare several
    // menus per screen and open few, and until then each costs only this item.
    property bool _built: false
    readonly property MenuPanel _panel: chrome.item ? chrome.item.panel : null
    readonly property Item _previewItem: chrome.item ? chrome.item.previewItem : null
    visible: _shown || lift.running || menuSpring.running || out.running || menuSpring.value > 0.001

    readonly property real _margin: 16
    readonly property real _gap: 12
    // Highest a preview or menu may go: below the status bar of an edge-to-edge window.
    readonly property real _topLimit: root.KitSafeArea.top + _margin

    KitSpring { id: lift; value: 0; epsilon: 0.0005; preset: KitMotion.popIn }
    KitSpring { id: menuSpring; value: 0; epsilon: 0.0005; preset: KitMotion.popIn }
    KitSpring {
        id: out
        value: 1
        epsilon: 0.0005
        preset: KitMotion.popOut
    }
    Connections {
        target: lift
        function onSettled() { root._maybeFinish() }
    }
    Connections {
        target: menuSpring
        function onSettled() { root._maybeFinish() }
    }
    Connections {
        target: out
        function onSettled() { root._maybeFinish() }
    }
    function _maybeFinish() {
        if (_shown || lift.running || menuSpring.running || out.running)
            return
        _hiding = false
        _source = null
        _choosing = false
        out.snapTo(1)
    }

    // ---------------------------------------------------------------- opening
    function popupFrom(item, x, y, rows) {
        _attach()
        const p = item.mapToItem(root, x, y)
        popupAt(p.x, p.y, rows)
        _claimScrub(item)
    }
    function popupAt(x, y, rows) {
        _attach()
        if (_shown)
            return
        _active = rows !== undefined ? rows : items
        _source = null
        _px = x
        _py = y
        _open()
    }
    function popupFor(item, rows) {
        _attach()
        if (_shown || !item)
            return
        _active = rows !== undefined ? rows : items
        _srcRect = item.mapToItem(root, 0, 0, item.width, item.height)
        _source = item
        _hiding = previewComponent === null
        _open()
        _claimScrub(item)
    }
    function _open() {
        _built = true
        _shown = true
        _choosing = false
        _panel.highlighted = -1
        KitHaptics.impact(KitHaptics.Medium)
        out.snapTo(1)
        lift.snapTo(0)
        menuSpring.snapTo(0)
        lift.preset = KitMotion.popIn
        menuSpring.preset = KitMotion.popIn
        lift.animateTo(1, 0)
        menuSpring.animateTo(1, 0)
        keys.forceActiveFocus()
    }
    // Let the row that opened the menu forward its finger (see ListRow).
    function _claimScrub(item) {
        for (let it = item; it; it = it.parent) {
            if (it._scrubMenu !== undefined) {
                it._scrubMenu = root
                if (it._beginScrub)
                    it._beginScrub()
                return
            }
        }
    }

    // ---------------------------------------------------------------- closing
    function dismiss() {
        if (!_shown)
            return
        _shown = false
        _panel.highlighted = -1
        lift.preset = KitMotion.popOut
        menuSpring.preset = KitMotion.popOut
        lift.animateTo(0, 0)            // the preview flies back to the source
        menuSpring.animateTo(0, 0)
        dismissed()
    }
    function _choose(index) {
        if (!_shown)
            return
        _shown = false
        _choosing = true
        _panel.highlighted = -1
        // menu and preview fade out together where they are, then the source re-appears
        menuSpring.preset = KitMotion.popOut
        menuSpring.animateTo(0, 0)
        out.preset = KitMotion.popOut
        out.animateTo(0, 0)
        lift.stop()
        triggered(index)
    }

    // ---------------------------------------------------------------- scrub (finger still down)
    function scrubMove(sceneX, sceneY) {
        if (!_shown)
            return
        const p = _panel.mapFromItem(null, sceneX, sceneY)
        if (_panel.highlightAt(p.x, p.y) && _panel.highlighted >= 0)
            KitHaptics.selection(root)
    }
    function scrubRelease(sceneX, sceneY) {
        if (!_shown)
            return
        const p = _panel.mapFromItem(null, sceneX, sceneY)
        const i = (p.x >= 0 && p.y >= 0 && p.x <= _panel.width && p.y <= _panel.height) ? _panel.indexAt(p.x, p.y) : -1
        _panel.highlighted = -1
        if (i >= 0)
            _choose(i)
    }

    Item {
        id: keys
        focus: true
        Keys.onEscapePressed: root.dismiss()
    }

    // ---------------------------------------------------------------- layout
    readonly property real _avail: height - KitTheme.safeBottom - _margin - _topLimit
    readonly property real _menuW: _panel ? _panel.width : 0
    readonly property real _menuFullH: _panel ? _panel.contentHeight : 0
    // preview size before any scaling
    readonly property real _pw: _previewItem ? Math.min(_previewItem.implicitWidth, width - 32) : _srcRect.width
    readonly property real _ph: _previewItem ? Math.min(_previewItem.implicitHeight, height * 0.6) : _srcRect.height
    readonly property var _layout: {
        const H = height, W = width, m = _margin, g = _gap
        const bottomLimit = H - KitTheme.safeBottom - m
        const mh = _menuFullH
        let py = _srcRect.y, scale = 1, below = true, menuH = mh
        if (_srcRect.y + _ph + g + mh <= bottomLimit) {
            below = true
        } else if (_srcRect.y - g - mh >= _topLimit) {
            below = false
        } else if (_ph + g + mh <= _avail) {
            below = true
            py = KitMotion.clamp(_srcRect.y, _topLimit, bottomLimit - mh - g - _ph)
        } else {
            below = true
            py = _topLimit
            scale = Math.max(0.5, (_avail - g - mh) / Math.max(1, _ph))
            menuH = Math.min(mh, _avail - g - _ph * scale)
        }
        const px = _previewItem ? KitMotion.clamp(_srcRect.x + (_srcRect.width - _pw) / 2, m, W - m - _pw) : _srcRect.x
        const pw = _pw * scale, ph = _ph * scale
        const leading = px + pw / 2 < W / 2
        const mx = KitMotion.clamp(leading ? px : px + pw - _menuW, m, W - m - _menuW)
        const my = below ? py + ph + g : py - g - menuH
        return { px: px, py: py, scale: scale, below: below, mx: mx, my: my, menuH: menuH, leading: leading }
    }

    Loader {
        id: chrome
        anchors.fill: parent
        active: root._built
        sourceComponent: Item {
            property alias panel: panel
            property alias previewItem: previewLoader.item

            // ---------------------------------------------------------------- background
            Item {
                anchors.fill: parent
                opacity: KitMotion.clamp((root._source ? lift.value : menuSpring.value) * out.value, 0, 1)
                Backdrop {
                    objectName: "contextMenuBackdrop"
                    anchors.fill: parent
                    source: root._blurSource
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: root._shown
                    onClicked: root.dismiss()
                }
            }

            // ---------------------------------------------------------------- preview
            Item {
                id: previewBox
                objectName: "contextPreview"
                visible: root._source !== null
                readonly property real t: lift.value
                readonly property real fromX: root._srcRect.x + (root._srcRect.width - root._pw) / 2
                readonly property real fromY: root._srcRect.y + (root._srcRect.height - root._ph) / 2
                x: KitMotion.mix(fromX, root._layout.px, t)
                y: KitMotion.mix(fromY, root._layout.py, t)
                width: root._pw
                height: root._ph
                transformOrigin: Item.TopLeft
                scale: KitMotion.mix(1, root._layout.scale, KitMotion.clamp(t, 0, 1.2)) + 0.03 * Math.sin(Math.PI * KitMotion.clamp(t, 0, 1))
                opacity: out.value
                KitShadow {
                    anchors.fill: parent
                    radius: root.previewRadius
                    kind: "panel"
                    opacity: KitMotion.clamp(lift.value, 0, 1)
                }
                // the preview is opaque even when the source draws no background of its own
                Rectangle {
                    anchors.fill: parent
                    radius: root.previewRadius
                    color: root.previewColor
                    visible: root.previewComponent === null
                }
                // live snapshot of the source, rounded on GL
                ShaderEffectSource {
                    id: snap
                    anchors.fill: parent
                    visible: root.previewComponent === null && !previewMask.visible
                    sourceItem: root.previewComponent === null ? root._source : null
                    hideSource: root._hiding
                    live: true
                }
                MultiEffect {
                    id: previewMask
                    anchors.fill: parent
                    visible: GraphicsInfo.api !== GraphicsInfo.Software && root.previewComponent === null && root._source !== null
                    source: snap
                    maskEnabled: true
                    maskSource: maskShape
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }
                Rectangle {
                    id: maskShape
                    anchors.fill: parent
                    radius: root.previewRadius
                    visible: false
                    layer.enabled: previewMask.visible
                }
                Loader {
                    id: previewLoader
                    anchors.fill: parent
                    active: root.previewComponent !== null && root._source !== null
                    sourceComponent: root.previewComponent
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: root._shown
                    onClicked: {
                        root.previewActivated()
                        root.dismiss()
                    }
                }
            }

            // ---------------------------------------------------------------- menu
            Item {
                id: menu
                objectName: "contextMenuCard"
                width: panel.width
                height: panel.height
                // point mode: below the touch point when there is room, else above
                readonly property bool pointBelow: root._py + height + 16 < root.height - KitTheme.safeBottom
                x: root._source ? root._layout.mx
                                : KitMotion.clamp(root._px - width / 2, root._margin, root.width - width - root._margin)
                y: root._source ? root._layout.my
                                : (pointBelow ? root._py + root._gap : Math.max(root._topLimit, root._py - height - root._gap))
                readonly property bool opensDown: root._source ? root._layout.below : pointBelow
                opacity: KitMotion.clamp(menuSpring.value / 0.4, 0, 1) * out.value
                transform: Scale {
                    origin.x: root._source ? (root._layout.leading ? 0 : menu.width) : menu.width / 2
                    origin.y: menu.opensDown ? 0 : menu.height
                    // Reduce motion: fade only, no bloom.
                    xScale: KitMotion.reduced ? 1 : 0.2 + 0.8 * KitMotion.clamp(menuSpring.value, 0, 1.2)
                    yScale: KitMotion.reduced ? 1 : 0.2 + 0.8 * KitMotion.clamp(menuSpring.value, 0, 1.2)
                }
                MouseArea { anchors.fill: parent; enabled: root._shown }      // never closes the menu
                KitShadow { anchors.fill: parent; radius: KitTheme.panelRadius; kind: "panel" }
                KitMaterial {
                    anchors.fill: parent
                    radius: KitTheme.panelRadius
                    source: root._blurSource
                    syncKey: menu.x + menu.y + menuSpring.value
                }
                Item {
                    anchors.fill: parent
                    clip: true
                    MenuPanel {
                        id: panel
                        rows: root._active
                        title: root.title
                        hideDisabled: true
                        destructiveLast: true
                        maxWidth: Math.min(280, root.width - 2 * root._margin)
                        maxHeight: root._source ? root._layout.menuH : root._avail
                        onPicked: (i) => root._choose(i)
                    }
                }
            }
        }
    }
}
