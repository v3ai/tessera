// TodayPage - the widget page left of the first home page (swipe right on page 1).
// A search field on top, then the widgets of `layout.today` on the same 4-column grid as the home
// pages (every widget edge lines up with the grid's widgets), scrolling vertically when taller than
// the screen, and an "Edit" capsule below the last widget. Input arrives from the home screen's
// touch layer (hitAt / scrollBegin / scrollTo / scrollEnd), like everything else on the home screen.
import QtQuick
import Tessera.Core
import Tessera.Widgets as W
import "HomeLayout.js" as L

Item {
    id: root
    property var home
    // Today edit mode: widgets jiggle, minus badges, "+" adds from the gallery, "Done" leaves.
    property bool editing: false

    readonly property var items: home.layoutModel.layout.today || []
    readonly property var packed: L.pack(items, 400).slots
    readonly property real searchY: 56
    readonly property real searchH: 36
    readonly property real gridTop: searchY + searchH + 16
    readonly property int usedRows: { let r = 0; for (const s of packed) r = Math.max(r, s.row + s.h); return r }
    readonly property real gridBottom: usedRows > 0 ? gridTop + (usedRows - 1) * home.rowH + home.iconSize : gridTop
    readonly property real footerY: gridBottom + 24
    readonly property real footerH: 32
    readonly property real contentHeight: footerY + footerH + Theme.safeArea.bottom + 24
    readonly property real maxScroll: Math.max(0, contentHeight - height)
    readonly property real scrollY: scroll.value

    // Widget rect (page coordinates, before scrolling) of a packed slot.
    function slotRect(s: var): var {
        const w = home.widgetWidth(s.w), h = home.widgetHeight(s.h)
        return Qt.rect(home.gridX0 + s.col * home.cellW + (s.w * home.cellW - w) / 2, gridTop + s.row * home.rowH, w, h)
    }
    // What is under p (this item's coordinates): {kind: "search"|"widget"|"minus"|"edit"|"add"|"", id}
    function hitAt(p: var): var {
        const y = p.y + scrollY
        if (p.y >= searchY && p.y <= searchY + searchH && p.x >= search.x && p.x <= search.x + search.width)
            return { kind: "search", id: "" }
        if (editing && p.x >= addButton.x && p.x <= addButton.x + addButton.width && y >= footerY && y <= footerY + footerH)
            return { kind: "add", id: "" }
        if (p.x >= editButton.x && p.x <= editButton.x + editButton.width && y >= footerY - 6 && y <= footerY + footerH + 6)
            return { kind: "edit", id: "" }
        for (const s of packed) {
            const r = slotRect(s)
            if (editing && Math.abs(p.x - r.x - 4) <= 22 && Math.abs(y - r.y - 4) <= 22) return { kind: "minus", id: s.item.id }
            if (p.x >= r.x && p.x <= r.x + r.width && y >= r.y && y <= r.y + r.height) return { kind: "widget", id: s.item.id }
        }
        return { kind: "", id: "" }
    }
    function widgetItem(id: var): var {
        for (let i = 0; i < hosts.count; ++i) {
            const h = hosts.itemAt(i)
            if (h && h.itemId === id) return h
        }
        return null
    }

    // ---- vertical scrolling, 1:1 with rubber band at both ends, projected on release
    property real _start: 0
    function scrollBegin(): void { _start = scroll.value; scroll.stop() }
    function scrollTo(dy: var): void {
        let v = _start - dy
        if (v < 0) v = -Motion.rubberBand(-v, height, 0.55)
        else if (v > maxScroll) v = maxScroll + Motion.rubberBand(v - maxScroll, height, 0.55)
        scroll.snapTo(v)
    }
    function scrollEnd(vy: var): void {
        const t = Motion.clamp(Motion.project(scroll.value, -vy, 0.998), 0, maxScroll)
        scroll.animateTo(t, -vy)
    }
    function resetScroll(): void { scroll.snapTo(0) }
    SpringValue { id: scroll; preset: Motion.smooth }
    onMaxScrollChanged: if (scroll.value > maxScroll && !scroll.running) scroll.animateTo(maxScroll)

    // search field (tap opens search)
    Item {
        id: search
        objectName: "todaySearch"
        x: home.gridX0 + (home.cellW - home.iconSize) / 2 - 4
        y: root.searchY
        width: root.width - 2 * x
        height: root.searchH
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Search")
        Material { anchors.fill: parent; kind: "thin"; source: Backdrops.wallpaper; radius: 10 }
        Row {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "system-search-symbolic"; size: 16; color: Theme.onWallpaperSecondary }
            ShellText { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Search"); font: Theme.body; color: Theme.onWallpaperSecondary }
        }
    }

    Item {
        id: scroller
        objectName: "todayContent"
        width: root.width
        height: root.contentHeight
        y: -root.scrollY

        Repeater {
            id: hosts
            model: root.packed
            delegate: Item {
                id: slot
                required property var modelData
                readonly property string itemId: modelData.item.id
                readonly property rect r: root.slotRect(modelData)
                property alias host: host
                x: r.x
                y: r.y
                width: r.width
                height: r.height
                Accessible.role: Accessible.Grouping
                Accessible.name: (W.WidgetCatalog.entry(host.widgetId) || {}).name || ""
                // jiggle in Today edit mode
                property real amp: root.editing && !ShellState.reduceMotion ? 1 : 0
                Behavior on amp { SpringBehavior { preset: Motion.interactive } }
                // The shared JiggleClock drives every widget; each picks its own period and phase.
                readonly property bool jigRunning: root.editing && !ShellState.reduceMotion && root.visible
                property bool _jigHeld: false
                onJigRunningChanged: {
                    if (jigRunning === _jigHeld) return
                    _jigHeld = jigRunning
                    if (jigRunning) JiggleClock.hold(); else JiggleClock.release()
                }
                Component.onCompleted: if (jigRunning) { _jigHeld = true; JiggleClock.hold() }
                Component.onDestruction: if (_jigHeld) JiggleClock.release()
                rotation: amp === 0 ? 0 : amp * 0.7 * JiggleClock.wave((250 + (slot.itemId.length * 13) % 30) / 1000, slot.itemId.length)
                WidgetHost {
                    id: host
                    objectName: "todayWidget"
                    anchors.fill: parent
                    widget: slot.modelData.item.widget
                    size: slot.modelData.item.size
                    enabled: false
                    live: root.visible
                    scale: root.home.pressKey === "today:" + slot.itemId ? 0.97 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                }
                Item {
                    objectName: "todayMinus"
                    x: 4 - width / 2
                    y: 4 - height / 2
                    width: 22; height: 22
                    opacity: root.editing ? 1 : 0
                    scale: root.editing ? 1 : 0.3
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                    Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
                    Material { anchors.fill: parent; kind: "thick"; source: Backdrops.wallpaper; radius: width / 2; live: parent.visible }
                    Rectangle { anchors.centerIn: parent; width: 10; height: 2; radius: 1; color: Theme.label }
                }
            }
        }

        // footer: "+" (edit mode) and Edit / Done
        Item {
            id: addButton
            objectName: "todayAdd"
            x: editButton.x - width - 12
            y: root.footerY
            width: 44
            height: root.footerH
            opacity: root.editing ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Add widget")
            Material { anchors.fill: parent; kind: "dock"; source: Backdrops.wallpaper; radius: height / 2 }
            Icon { anchors.centerIn: parent; name: "list-add-symbolic"; size: 16; color: Theme.onWallpaper }
        }
        Item {
            id: editButton
            objectName: "todayEdit"
            width: Math.max(72, editText.implicitWidth + 32)
            x: (root.width - width) / 2 + (root.editing ? 28 : 0)
            y: root.footerY
            height: root.footerH
            Behavior on x { SpringBehavior { preset: Motion.snappy } }
            Accessible.role: Accessible.Button
            Accessible.name: editText.text
            Material { anchors.fill: parent; kind: "dock"; source: Backdrops.wallpaper; radius: height / 2 }
            ShellText {
                id: editText
                anchors.centerIn: parent
                text: root.editing ? qsTr("Done") : qsTr("Edit")
                font: Theme.headline
                color: Theme.onWallpaper
            }
        }
    }
}
