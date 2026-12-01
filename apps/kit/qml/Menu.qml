// Menu - a button menu (pull-down / pop-up) on an anchored Popover card.
//
//   KitButton { text: "Sort"; style: "gray"; menu: sortMenu }
//   Menu { id: sortMenu
//          items: [{ text: "Name", checked: true }, { text: "Date", checked: false },
//                  { inline: true, children: [{ text: "Show hidden", checked: false, keepsOpen: true }] },
//                  { text: "More", children: [{ text: "Size" }, { text: "Kind" }] },
//                  { text: "Delete all", icon: "trash", destructive: true }]
//          onTriggered: (item, index) => console.log(item.text) }
//
// Item fields: text, subtitle, icon, destructive, disabled (shown, not tappable), checked,
// keepsOpen, id, children (a submenu, or a section with inline: true). Rows are numbered
// depth-first in declaration order ("menuItem<i>", the index triggered() reports); submenu rows
// are numbered within the submenu ("submenuItem<i>").
// open(source) shows it below / above the source (above: rows reversed so the first item stays
// nearest the finger, unless preserveOrder). Choosing a row starts the close, then emits
// triggered(item, index); keepsOpen rows stay open. A submenu opens on top of the menu (offset
// 8 pt, the parent dims and recedes) with a back row. Buttons drive scrubbing through
// scrubMove / scrubRelease (scene coordinates). Tap outside / Escape closes without choosing.
import QtQuick

Popover {
    id: menu
    property var items: []
    property string title
    property bool preserveOrder: false
    readonly property bool submenuOpen: _sub !== null
    readonly property var submenuItem: _sub
    readonly property alias panel: panel
    signal triggered(var item, int index)

    coverWindow: true
    preferredWidth: panel.implicitWidth
    Accessible.role: Accessible.PopupMenu

    property var _sub: null
    onClosed: _sub = null
    on_SubChanged: if (presented) Qt.callLater(reposition)

    // depth-first flat numbering, as MenuPanel uses
    function itemAt(rows, index) {
        let flat = 0
        for (const r of rows) {
            if (r && r.inline && r.children) {
                for (const c of r.children)
                    if (flat++ === index)
                        return c
            } else if (flat++ === index) {
                return r
            }
        }
        return null
    }

    function _choose(item, index) {
        if (!item || item.disabled)
            return
        if (item.children && !item.inline) {
            _sub = item
            subPanel.highlighted = -1
            return
        }
        if (!item.keepsOpen)
            close()
        triggered(item, index)
    }
    function closeSubmenu() { _sub = null }

    // ---- scrubbing, driven by the button that opened the menu (scene coordinates)
    function _activePanel() { return _sub ? subPanel : panel }
    function scrubMove(sceneX, sceneY) {
        const p = _activePanel()
        const q = p.mapFromItem(null, sceneX, sceneY)
        if (p.highlightAt(q.x, q.y) && p.highlighted >= 0)
            KitHaptics.selection(menu)
        dwell.restart()
    }
    function scrubRelease(sceneX, sceneY) {
        dwell.stop()
        const p = _activePanel()
        const q = p.mapFromItem(null, sceneX, sceneY)
        const inside = q.x >= 0 && q.y >= 0 && q.x <= p.width && q.y <= p.height
        const i = inside ? p.indexAt(q.x, q.y) : -1
        p.highlighted = -1
        if (_sub && !inside) {
            const b = backRow.mapFromItem(null, sceneX, sceneY)
            if (b.x >= 0 && b.y >= 0 && b.x <= backRow.width && b.y <= backRow.height)
                closeSubmenu()
            return
        }
        if (i >= 0)
            _choose(itemAt(_sub ? _sub.children : items, i), i)
    }
    // Resting on a submenu row while scrubbing opens it.
    Timer {
        id: dwell
        interval: 400
        onTriggered: {
            if (menu._sub || panel.highlighted < 0)
                return
            const it = menu.itemAt(menu.items, panel.highlighted)
            if (it && it.children && !it.inline)
                menu._choose(it, panel.highlighted)
        }
    }

    Item {
        width: menu.cardWidth
        height: Math.max(panel.height, sub.visible ? sub.y + sub.height + 8 : 0)
        MenuPanel {
            id: panel
            width: parent.width
            maxWidth: Math.max(180, menu.width - 2 * menu.margin)
            rows: menu.items
            title: menu.title
            reversed: menu.above && !menu.preserveOrder
            onPicked: (index) => menu._choose(menu.itemAt(menu.items, index), index)
            opacity: menu._sub ? 0.6 : 1
            scale: menu._sub && !KitMotion.reduced ? 0.97 : 1
            Behavior on opacity { enabled: !KitMotion.reduced; KitSpringBehavior { preset: KitMotion.popIn } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.popIn } }
            enabled: !menu._sub
        }
        // ---- submenu card, on top of the menu
        Item {
            id: sub
            objectName: "submenu"
            visible: menu._sub !== null
            x: 8
            y: 8
            width: parent.width - 16
            height: backRow.height + subPanel.height
            KitShadow { anchors.fill: parent; radius: KitTheme.panelRadius - 6; kind: "panel" }
            Rectangle {
                anchors.fill: parent
                radius: KitTheme.panelRadius - 6       // concentric with the menu card (8 pt inset)
                color: KitTheme.materialFallback
            }
            Item {
                id: backRow
                objectName: "submenuBack"
                width: parent.width
                height: 44
                KitIcon {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-left"
                    size: 15
                    strokeWidth: 2.6
                    color: KitTheme.accent
                }
                KitText {
                    x: 36
                    width: parent.width - 52
                    anchors.verticalCenter: parent.verticalCenter
                    text: menu._sub ? String(menu._sub.text || "") : ""
                    font: KitTheme.headline
                    elide: Text.ElideRight
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: KitTheme.hairline
                    color: KitTheme.separator
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: menu.closeSubmenu()
                }
            }
            MenuPanel {
                id: subPanel
                objectName: "submenuPanel"
                y: backRow.height
                width: parent.width
                maxWidth: parent.width
                rows: menu._sub && menu._sub.children ? menu._sub.children : []
                rowPrefix: "submenuItem"
                onPicked: (index) => menu._choose(menu.itemAt(rows, index), index)
            }
        }
    }
}
