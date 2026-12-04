// ContextMenu - the long-press quick actions of a home screen item. The home screen keeps the
// item itself lifted and sharp above its blurred content; this draws only the menu, which springs
// out of the corner nearest the item, and catches taps outside it.
//
// Rows are given nearest-first ([{id, label, icon, destructive}] or a size row
// {id: "sizes", type: "sizes", sizes: [...], current}). Below the item they read top-down, above
// it bottom-up, so the first row always sits next to the item and destructive rows farthest away.
import QtQuick
import Tessera.Core

Item {
    id: root

    // Rect of the lifted item, in this item's coordinates.
    property rect itemRect: Qt.rect(0, 0, 0, 0)
    // "left": leading edge on the item's leading edge (columns 0-1), "right": trailing edges
    // aligned (columns 2-3), "center": full-width widgets.
    property string anchor: "left"
    property var rows: []
    property bool open: false
    // 0..1, spring driven; the home screen blurs/dims with it.
    readonly property real shown: prog.value
    // Row under a sliding finger (-1 none), in display order.
    property int hoverIndex: -1
    property string hoverSize: ""

    signal triggered(string actionId, string arg)
    signal dismissed()
    // A tap on the lifted item itself (closes the menu and activates the item).
    signal liftedTapped()

    readonly property real menuWidth: 250
    readonly property real rowHeight: 44
    readonly property real gap: 10
    readonly property real cornerRadius: 14
    readonly property real sideMargin: 16
    readonly property var displayRows: below ? rows : rows.slice().reverse()
    readonly property real menuHeight: rows.length * rowHeight
    // Below the item when its centre is in the upper half of the screen, else above.
    readonly property bool below: itemRect.y + itemRect.height / 2 < height / 2
    readonly property real menuX: Motion.clamp(anchor === "right" ? itemRect.x + itemRect.width - menuWidth
                                               : anchor === "center" ? itemRect.x + (itemRect.width - menuWidth) / 2
                                               : itemRect.x,
                                               sideMargin, width - menuWidth - sideMargin)
    readonly property real menuY: below ? itemRect.y + itemRect.height + gap : itemRect.y - gap - menuHeight
    // Glyphs on the trailing side for menus anchored left (and centred), leading for right.
    readonly property bool glyphLeading: anchor === "right"

    visible: prog.value > 0.002 || open
    enabled: open

    readonly property var openSpring: ({ response: 0.35, dampingFraction: 0.8 })
    readonly property var closeSpring: ({ response: 0.25, dampingFraction: 1.0 })
    onOpenChanged: {
        hoverIndex = -1
        prog.preset = open ? openSpring : closeSpring
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
    }
    SpringValue { id: prog; preset: root.openSpring }

    function _onMenu(p: var): bool { return p.x >= menu.x && p.x <= menu.x + menu.width && p.y >= menu.y && p.y <= menu.y + menu.height }
    function _onItem(p: var): bool { const r = itemRect; return p.x >= r.x && p.x <= r.x + r.width && p.y >= r.y && p.y <= r.y + r.height }
    // Scrim (input only; the home screen dims and blurs its own content).
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point) => {
            if (root._onMenu(point.position)) return
            if (root._onItem(point.position)) root.liftedTapped()
            else root.dismissed()
        }
    }
    DragHandler {   // a drag that starts outside the menu also dismisses
        target: null
        onActiveChanged: if (active && root.open && !root._onMenu(centroid.pressPosition)) root.dismissed()
    }

    Item {
        id: menu
        objectName: "contextMenuPanel"
        x: root.menuX
        y: root.menuY
        width: root.menuWidth
        height: root.menuHeight
        opacity: Math.min(1, root.shown * 1.6)
        // grows from the corner nearest the item: 0.3 -> 1 open, -> 0.6 on close
        scale: root.open ? 0.3 + 0.7 * root.shown : 0.6 + 0.4 * root.shown
        transformOrigin: root.anchor === "center" ? (root.below ? Item.Top : Item.Bottom)
                       : root.anchor === "right" ? (root.below ? Item.TopRight : Item.BottomRight)
                       : (root.below ? Item.TopLeft : Item.BottomLeft)

        Material {
            anchors.fill: parent
            kind: "thick"
            source: Backdrops.wallpaper
            radius: root.cornerRadius
        }
        Rectangle {   // the Material only blurs the wallpaper: veil the (already blurred) home screen below
            anchors.fill: parent
            radius: root.cornerRadius
            color: Theme.dark ? Qt.rgba(0.12, 0.12, 0.13, 0.6) : Qt.rgba(0.97, 0.97, 0.98, 0.6)
        }
        Column {
            anchors.fill: parent
            Repeater {
                model: root.displayRows
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool isSizes: modelData.type === "sizes"
                    readonly property color ink: modelData.destructive ? Theme.red : Theme.label
                    objectName: "menuAction_" + modelData.id
                    width: menu.width
                    height: root.rowHeight
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: modelData.label || ""
                    Accessible.onPressAction: if (!isSizes) root.triggered(modelData.id, "")

                    Rectangle {   // highlight under the finger
                        anchors.fill: parent
                        color: Theme.fill
                        visible: !row.isSizes && root.hoverIndex === row.index
                        topLeftRadius: row.index === 0 ? root.cornerRadius : 0
                        topRightRadius: row.index === 0 ? root.cornerRadius : 0
                        bottomLeftRadius: row.index === root.displayRows.length - 1 ? root.cornerRadius : 0
                        bottomRightRadius: row.index === root.displayRows.length - 1 ? root.cornerRadius : 0
                    }
                    Rectangle {
                        visible: row.index > 0
                        anchors.top: parent.top
                        width: parent.width
                        height: 0.5
                        color: Theme.separator
                    }
                    ShellText {
                        visible: !row.isSizes
                        anchors.left: parent.left
                        anchors.leftMargin: root.glyphLeading ? 44 : 16
                        anchors.right: parent.right
                        anchors.rightMargin: root.glyphLeading ? 16 : 44
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: root.glyphLeading ? Text.AlignRight : Text.AlignLeft
                        text: row.modelData.label || ""
                        font: Theme.body
                        color: row.ink
                    }
                    Icon {
                        visible: !row.isSizes
                        x: root.glyphLeading ? 22 - width / 2 : parent.width - 22 - width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.modelData.icon || ""
                        size: 20
                        color: row.ink
                    }
                    // Size choices: one row of glyph buttons, the current size highlighted.
                    Row {
                        visible: row.isSizes
                        anchors.fill: parent
                        Repeater {
                            model: row.isSizes ? row.modelData.sizes : []
                            Item {
                                id: sizeCell
                                required property string modelData
                                objectName: "menuSize_" + modelData
                                readonly property bool current: row.modelData.current === modelData
                                width: menu.width / Math.max(1, row.modelData.sizes.length)
                                height: root.rowHeight
                                Accessible.role: Accessible.Button
                                Accessible.name: modelData
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: Theme.radius.small
                                    color: Theme.fill
                                    visible: sizeCell.current || root.hoverSize === sizeCell.modelData
                                }
                                // own glyph: the widget's footprint as an outline (2x2, 4x2, 4x4)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: sizeCell.modelData === "small" ? 12 : 22
                                    height: sizeCell.modelData === "large" ? 22 : 12
                                    radius: 3
                                    color: "transparent"
                                    border.width: 1.5
                                    border.color: Theme.label
                                }
                            }
                        }
                    }
                }
            }
        }
        // Press, slide across rows (haptic per row), act on lift.
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            function track(m: var): void {
                const i = Math.floor(m.y / root.rowHeight)
                const inside = m.x >= 0 && m.x <= width && i >= 0 && i < root.displayRows.length
                const idx = inside ? i : -1
                let sz = ""
                if (inside && root.displayRows[i].type === "sizes") {
                    const s = root.displayRows[i].sizes
                    sz = s[Math.min(s.length - 1, Math.floor(m.x / (width / s.length)))]
                }
                if (idx !== root.hoverIndex || sz !== root.hoverSize) {
                    if (root.hoverIndex !== -1 || root.hoverSize !== "") Haptics.selection()
                    root.hoverIndex = idx
                    root.hoverSize = sz
                }
            }
            onPressed: (m) => track(m)
            onPositionChanged: (m) => track(m)
            onReleased: (m) => {
                track(m)
                const i = root.hoverIndex, sz = root.hoverSize
                root.hoverIndex = -1
                root.hoverSize = ""
                if (i < 0) return
                const r = root.displayRows[i]
                if (r.type === "sizes") { if (sz !== "") root.triggered("size", sz) }
                else root.triggered(r.id, "")
            }
            onCanceled: { root.hoverIndex = -1; root.hoverSize = "" }
        }
    }
}
