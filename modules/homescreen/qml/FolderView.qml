// FolderView - an open folder: a fixed 312 x 312 panel that grows out of the folder tile, the
// folder name above it, and the apps in 3 x 3 pages that page horizontally (dots when there is
// more than one page). One spring (`shown`) drives the zoom, so opening and closing can be
// reversed at any moment; a second spring (`pagePosition`) drives the folder pages.
import QtQuick
import Tessera.Core

Item {
    id: root

    property var home
    property string folderId: ""
    property string name: ""
    property var apps: []
    // Scene rect of the folder icon the panel grows out of.
    property rect originRect: Qt.rect(0, 0, 0, 0)
    property bool open: false

    readonly property real shown: prog.value
    readonly property bool active: open || prog.value > 0.002 || prog.running
    // The app currently dragged inside the panel ("" if none).
    property string dragApp: ""
    property var order: apps

    signal launchRequested(string appId, rect origin)
    signal closeRequested()
    signal renamed(string name)
    signal removeRequested(string appId)
    signal reordered(string appId, int index)

    // Panel metrics (spec 7.3; local until core has Theme.folder.panel and pitches).
    readonly property real panelSize: 312
    readonly property real cellW: 92
    readonly property real cellH: 98
    readonly property real iconSize: 60
    readonly property int perPage: 9
    readonly property real gridX0: (panelSize - 3 * cellW) / 2
    readonly property real gridY0: 14
    readonly property real panelRadius: 38
    readonly property real panelW: panelSize
    readonly property real panelH: panelSize
    readonly property real panelX: (width - panelSize) / 2
    // vertical centre at 45 % of the screen height
    readonly property real panelY: height * 0.45 - panelSize / 2
    readonly property real _s0: originRect.width > 0 ? originRect.width / panelSize : 0.2
    readonly property rect panelRect: Qt.rect(panelX, panelY, panelW, panelH)
    readonly property int pageCount: Math.max(1, Math.ceil(order.length / perPage))
    readonly property int currentPage: Math.round(fpos.value)
    readonly property real pagePosition: fpos.value

    visible: active || dragOutActive
    // stays enabled while a dragged app has left the panel (the finger is still ours)
    property bool dragOutActive: false
    enabled: open || dragOutActive

    readonly property var openSpring: ({ response: 0.45, dampingFraction: 0.85 })
    readonly property var closeSpring: ({ response: 0.4, dampingFraction: 1.0 })
    readonly property var pageSpring: ({ response: 0.36, dampingFraction: 1.0 })
    onOpenChanged: {
        if (open) { order = apps; fpos.snapTo(0) }
        prog.preset = open ? openSpring : closeSpring
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
        if (!open) { dragApp = ""; titleField.focus = false }
    }
    onAppsChanged: if (dragApp === "") order = apps
    onPageCountChanged: if (fpos.value > pageCount - 1) goToPage(pageCount - 1)
    SpringValue { id: prog; preset: root.openSpring }
    SpringValue { id: fpos; preset: root.pageSpring }

    // Release rule of the home pager, mirrored for both directions: a flick of 250 pt/s that moved
    // 10 pt its way goes one page that way; slower, the projected rest point decides (no tie bias).
    // start/p in pages, v in pages/s; at most one page from the start.
    function releaseTarget(start: var, p: var, v: var): var {
        const base = Math.round(start)
        const movedPt = (p - start) * panelW, vPt = v * panelW
        let t
        if (Math.abs(vPt) >= 250 && movedPt * Math.sign(vPt) >= 10)
            t = vPt > 0 ? Math.floor(p + 1e-6) + 1 : Math.ceil(p - 1e-6) - 1
        else {
            const d = Motion.project(p, v, 0.998) - base
            t = base + Math.sign(d) * Math.round(Math.abs(d))
        }
        return Motion.clamp(t, base - 1, base + 1)
    }
    function goToPage(p: var): void {
        p = Motion.clamp(p, 0, pageCount - 1)
        if (ShellState.reduceMotion) fpos.snapTo(p)
        else fpos.animateTo(p)
    }
    // Rename: the title becomes an editable field.
    function beginRename(): void {
        titleField.forceActiveFocus()
        titleField.selectAll()
    }

    // Icon rect of one of the folder's apps (scene), for the launch zoom.
    function iconRectOf(appId: var): var {
        for (let i = 0; i < cells.count; ++i) {
            const c = cells.itemAt(i)
            if (c && c.appId === appId && c.onPage)
                return c.iconBox.mapToItem(null, 0, 0, c.iconBox.width, c.iconBox.height)
        }
        return Qt.rect(0, 0, 0, 0)
    }
    // Order index for a point in panel coordinates on the current page, clamped to existing cells.
    function cellIndexAt(local: var): real {
        const col = Motion.clamp(Math.floor((local.x - gridX0) / cellW), 0, 2)
        const row = Motion.clamp(Math.floor((local.y - gridY0) / cellH), 0, 2)
        return Math.min(order.length - 1, currentPage * perPage + row * 3 + col)
    }

    // Scrim: tapping outside the panel closes.
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point) => {
            const p = point.position
            const pr = root.panelRect
            if (p.x < pr.x || p.x > pr.x + pr.width || p.y < pr.y - 80 || p.y > pr.y + pr.height)
                root.closeRequested()
        }
    }

    // Folder name: plain title, an editable rounded field in edit mode / while renaming.
    Item {
        id: titleBox
        readonly property bool editable: ShellState.editMode || titleField.activeFocus
        width: root.panelW - 32
        height: 44
        x: root.panelX + 16
        // baseline 20 pt above the panel
        y: root.panelY - 20 - titleField.baselineOffset - (height - titleField.height) / 2
        opacity: Motion.clamp((root.shown - 0.5) * 2, 0, 1)
        visible: opacity > 0.01
        Material {
            anchors.fill: parent
            kind: "thin"
            source: Backdrops.wallpaper
            radius: 10
            opacity: titleBox.editable ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
        TextInput {
            id: titleField
            objectName: "homeFolderTitle"
            anchors.verticalCenter: parent.verticalCenter
            x: 12
            width: parent.width - 24 - (clearTitle.visible ? clearTitle.width : 0)
            horizontalAlignment: TextInput.AlignHCenter
            text: root.name
            font: Theme.title1
            color: HomeInk.primary
            clip: true
            selectByMouse: false
            inputMethodHints: Qt.ImhNoPredictiveText
            onEditingFinished: {
                focus = false
                if (text.trim().length > 0 && text !== root.name) root.renamed(text.trim())
                else text = root.name
            }
            Keys.onReturnPressed: editingFinished()
        }
        Icon {
            id: clearTitle
            visible: titleField.activeFocus && titleField.text.length > 0
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            name: "edit-clear-symbolic"
            size: 18
            color: HomeInk.secondary
            TapHandler { onTapped: titleField.text = "" }
        }
        // Tapping the title edits it (the folder stays open under the keyboard).
        TapHandler {
            enabled: titleBox.editable && !titleField.activeFocus
            onTapped: root.beginRename()
        }
    }

    Item {
        id: zoom
        objectName: "folderPanel"
        x: root.panelX + (root.originRect.x + root.originRect.width / 2 - (root.panelX + root.panelW / 2)) * (1 - root.shown)
        y: root.panelY + (root.originRect.y + root.originRect.height / 2 - (root.panelY + root.panelH / 2)) * (1 - root.shown)
        width: root.panelW
        height: root.panelH
        scale: Motion.mix(root._s0, 1, root.shown)
        opacity: Math.min(1, root.shown * 2.2)
        transformOrigin: Item.Center

        // The blurred home with a light veil in light mode, a dark one in dark mode (spec 7.3). The veil
        // is the material's own tint: laid over the "regular" kind's 62 % near-white tint it turned the
        // light panel almost opaque white, and the white app labels on it unreadable. Without blur
        // (software renderer, Reduce Transparency) the overlay kind's dark stand-ins keep them legible.
        Material {
            id: panelMaterial
            objectName: "folderPanelMaterial"
            anchors.fill: parent
            kind: "overlay"
            source: Backdrops.wallpaper
            radius: root.panelRadius
            tint: panelMaterial.effectsAvailable ? (Theme.dark ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(1, 1, 1, 0.3)) : undefined
        }

        // folder pages (clipped to the panel)
        Item {
            id: pagesClip
            anchors.fill: parent
            clip: true
            Repeater {
                id: cells
                model: root.apps
                delegate: Item {
                    id: cell
                    required property string modelData
                    readonly property string appId: modelData
                    readonly property int idx: root.order.indexOf(appId)
                    readonly property int cellPage: Math.floor(Math.max(0, idx) / root.perPage)
                    readonly property int slotIdx: Math.max(0, idx) % root.perPage
                    readonly property bool dragging: root.dragApp === appId
                    readonly property bool editing: ShellState.editMode
                    readonly property bool onPage: cellPage === root.currentPage
                    property alias iconBox: iconBox
                    property point dragPos: Qt.point(0, 0)
                    visible: idx >= 0 && (dragging || Math.abs(cellPage - fpos.value) < 1)
                    width: root.cellW
                    height: root.cellH
                    readonly property real restX: (cellPage - fpos.value) * root.panelW + slotX
                    x: dragging ? dragPos.x : restX + dropX.value
                    y: dragging ? dragPos.y : slotY + dropY.value
                    // a dropped app springs from the finger into its slot
                    SpringValue { id: dropX; preset: Motion.bouncy }
                    SpringValue { id: dropY; preset: Motion.bouncy }
                    onDraggingChanged: if (!dragging) {
                        dropX.snapTo(dragPos.x - restX); dropX.animateTo(0)
                        dropY.snapTo(dragPos.y - slotY); dropY.animateTo(0)
                    }
                    z: dragging ? 10 : 0
                    scale: dragging ? 1.15 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Accessible.role: Accessible.Button
                    Accessible.name: AppModel.app(cell.appId).name || ""
                    // slot changes spring; paging moves with the pager directly
                    property real slotX: root.gridX0 + (slotIdx % 3) * root.cellW
                    property real slotY: root.gridY0 + Math.floor(slotIdx / 3) * root.cellH
                    Behavior on slotX { SpringBehavior { preset: Motion.snappy } }
                    Behavior on slotY { SpringBehavior { preset: Motion.snappy } }

                    Item {
                        id: wiggle
                        anchors.fill: parent
                        readonly property bool jiggling: cell.editing && !cell.dragging && !ShellState.reduceMotion && root.active
                        property real amp: jiggling ? 1 : 0
                        Behavior on amp { SpringBehavior { preset: Motion.interactive } }
                        property real phase: 0
                        NumberAnimation on phase {
                            running: wiggle.jiggling
                            from: 0; to: 2 * Math.PI
                            loops: Animation.Infinite
                            duration: 240 + (cell.appId.length * 7) % 40
                        }
                        rotation: amp * 1.8 * Math.sin(phase + cell.appId.length)
                        Item {
                            id: iconBox
                            objectName: "folderIcon"
                            width: root.iconSize
                            height: root.iconSize
                            x: (parent.width - width) / 2
                            AppIcon { anchors.fill: parent; appId: cell.appId; size: parent.width }
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.radius.icon(width)
                                color: Qt.rgba(0, 0, 0, 0.2)
                                opacity: cell.pressedDown ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                            }
                        }
                        ShellText {
                            anchors.top: iconBox.bottom
                            anchors.topMargin: 5
                            width: parent.width - 8
                            x: 4
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: AppModel.app(cell.appId).name || ""
                            font: Theme.iconLabel
                            color: HomeInk.primary
                            style: Text.Raised
                            styleColor: HomeInk.shadow
                            // labels fade in during the last 40 % of the zoom
                            opacity: cell.dragging ? 0 : Motion.clamp((root.shown - 0.6) / 0.4, 0, 1)
                        }
                        Item {
                            id: minus
                            objectName: "folderMinus"
                            x: iconBox.x + 4 - width / 2
                            y: 4 - height / 2
                            width: 22
                            height: 22
                            opacity: cell.editing && !cell.dragging ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                            Material { anchors.fill: parent; kind: "thick"; source: Backdrops.wallpaper; radius: width / 2; live: minus.visible }
                            Rectangle { anchors.centerIn: parent; width: 10; height: 2; radius: 1; color: Theme.label }
                        }
                    }
                    property bool pressedDown: false
                }
            }
        }

        // page dots (7 pt, white), 12 pt above the bottom edge when there is more than one page
        Row {
            objectName: "folderDots"
            visible: root.pageCount > 1
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - 12 - 7
            spacing: 9
            Repeater {
                model: root.pageCount
                Rectangle {
                    required property int index
                    width: 7; height: 7; radius: 3.5
                    color: HomeInk.primary
                    opacity: 0.35 + 0.65 * Math.max(0, 1 - Math.abs(fpos.value - index))
                }
            }
        }

        // ---- input inside the panel
        property string pressApp: ""
        function cellAt(p: var): var {   // p in panel coordinates -> appId or ""
            for (let i = 0; i < cells.count; ++i) {
                const c = cells.itemAt(i)
                if (c && c.visible && c.onPage && p.x >= c.x && p.x <= c.x + c.width && p.y >= c.y && p.y <= c.y + c.height)
                    return c.appId
            }
            return ""
        }
        function cellItem(appId: var): var {
            for (let i = 0; i < cells.count; ++i)
                if (cells.itemAt(i) && cells.itemAt(i).appId === appId) return cells.itemAt(i)
            return null
        }
        property bool armed: false
        TapHandler {
            id: tap
            longPressThreshold: 0.5
            onPressedChanged: {
                if (pressed) {
                    pageV.reset()
                    pageV.addSample(point.scenePosition.x)
                    if (fpos.running) fpos.stop()
                    zoom.pressApp = zoom.cellAt(point.pressPosition)
                    const c = zoom.cellItem(zoom.pressApp)
                    if (c) c.pressedDown = true
                } else {
                    const c = zoom.cellItem(zoom.pressApp)
                    if (c) c.pressedDown = false
                    if (!zoom.paging && Math.abs(fpos.value - Math.round(fpos.value)) > 0.001) root.goToPage(Math.round(fpos.value))
                }
            }
            onTapped: (point) => {
                const app = zoom.cellAt(point.position)
                if (app === "") return
                const c = zoom.cellItem(app)
                if (ShellState.editMode) {
                    // minus badge area (44 x 44 around the badge)
                    const m = c.mapFromItem(zoom, point.position.x, point.position.y)
                    if (m.x < c.iconBox.x + 26 && m.y < 26) root.removeRequested(app)
                    return
                }
                root.launchRequested(app, root.iconRectOf(app))
            }
            // moves before the drag threshold count for the flick velocity too (a quick flick may
            // cross it only on its last frame)
            onPointChanged: if (pressed) pageV.addSample(point.scenePosition.x)
            onLongPressed: {
                if (zoom.pressApp !== "" && !ShellState.editMode) {
                    Haptics.impact(Haptics.Medium)
                    ShellState.editMode = true
                    zoom.armed = true
                }
            }
        }
        property bool paging: false
        property real pageStart: 0
        // Folder paging velocity from the press on: event clock, the 1-3 pt a lifting thumb rolls
        // back keeps the flick (as the home pager; it read Qt's per-point velocity, which does not
        // decay while the finger rests, and timed the rest on handler time).
        VelocityTracker {
            id: pageV
            eventTime: true
            reversalThreshold: 4
            minSamples: 3
            axis: VelocityTracker.XAxis
        }
        DragHandler {
            id: drag
            target: null
            onActiveChanged: {
                if (active) {
                    pageV.addSample(centroid.scenePosition.x)
                    const app = zoom.cellAt(centroid.pressPosition)
                    if (app !== "" && (ShellState.editMode || zoom.armed)) {
                        if (!ShellState.editMode) ShellState.editMode = true
                        const c = zoom.cellItem(app)
                        c.pressedDown = false
                        c.dragPos = Qt.point(c.x, c.y)
                        zoom._grab = Qt.point(centroid.pressPosition.x - c.x, centroid.pressPosition.y - c.y)
                        root.dragApp = app
                        Haptics.impact(Haptics.Light)
                    } else if (Math.abs(translation.x) >= Math.abs(translation.y)) {
                        zoom.paging = true
                        zoom.pageStart = fpos.value
                        fpos.stop()
                    }
                } else {
                    zoom.armed = false
                    if (zoom.paging) {
                        zoom.paging = false
                        const sp = pageV.eventPointPosition(centroid.id)
                        if (sp !== undefined) pageV.addSample(sp.x)
                        const v = -pageV.releaseVelocity().x / root.panelW
                        root.goToPage(root.releaseTarget(zoom.pageStart, fpos.value, v))
                    }
                    zoom.finishDrag()
                }
            }
            onTranslationChanged: {
                if (!active) return
                pageV.addSample(centroid.scenePosition.x)
                if (zoom.paging) {
                    let raw = zoom.pageStart - translation.x / root.panelW
                    const hi = root.pageCount - 1
                    if (raw < 0) raw = -Motion.rubberBand(-raw * root.panelW, root.panelW, 0.55) / root.panelW
                    else if (raw > hi) raw = hi + Motion.rubberBand((raw - hi) * root.panelW, root.panelW, 0.55) / root.panelW
                    fpos.snapTo(raw)
                } else if (root.dragApp !== "" || root.dragOutActive) {
                    zoom.moveDrag()
                }
            }
        }
        property point _grab: Qt.point(0, 0)
        property int _edgeWant: 0
        Timer {
            id: edgeFlip
            interval: 550
            onTriggered: {
                if (root.dragApp === "" || zoom._edgeWant === 0) return
                const t = root.currentPage + zoom._edgeWant
                if (t < 0 || t > root.pageCount - 1) return
                root.goToPage(t)
                Haptics.selection()
                interval = 700
                restart()
            }
        }
        function moveDrag(): void {
            // The finger in home coordinates: the panel itself is scaling and moving while it closes.
            const sp = drag.centroid.scenePosition
            const fp = root.home.mapFromItem(null, sp.x, sp.y)
            if (root.dragOutActive) {   // the item already belongs to the home grid drag
                root.home.updateDrag(Qt.point(fp.x, fp.y))
                return
            }
            const c = zoom.cellItem(root.dragApp)
            if (!c) return
            const p = Qt.point(drag.centroid.position.x, drag.centroid.position.y)
            c.dragPos = Qt.point(p.x - _grab.x, p.y - _grab.y)
            // past the panel bounds by 24 pt: the folder closes and the app continues on the home grid
            const out = 24
            const inside = p.x >= -out && p.x <= zoom.width + out && p.y >= -out && p.y <= zoom.height + out
            if (!inside) {
                edgeFlip.stop()
                zoom._edgeWant = 0
                root.dragOutActive = true
                const app = root.dragApp
                root.dragApp = ""
                root.home.beginDragOut(app, Qt.point(fp.x, fp.y), Qt.point(root.home.cellW / 2, root.home.iconSize / 2))
                root.closeRequested()
                return
            }
            // holding at the panel's left/right edge flips folder pages
            const want = p.x < 20 ? -1 : (p.x > zoom.width - 20 ? 1 : 0)
            if (want !== zoom._edgeWant) {
                zoom._edgeWant = want
                edgeFlip.stop()
                edgeFlip.interval = 550
                if (want !== 0) edgeFlip.restart()
            }
            const idx = root.cellIndexAt(p)
            const cur = root.order.indexOf(root.dragApp)
            if (idx !== cur && idx >= 0) {
                const next = root.order.slice()
                next.splice(cur, 1)
                next.splice(idx, 0, root.dragApp)
                root.order = next
                Haptics.selection()
            }
        }
        function finishDrag(): void {
            edgeFlip.stop()
            zoom._edgeWant = 0
            if (root.dragOutActive) {
                root.dragOutActive = false
                root.home.endItemDrag()
                return
            }
            if (root.dragApp !== "") {
                const app = root.dragApp
                root.dragApp = ""
                root.reordered(app, root.order.indexOf(app))
            }
        }
    }
}
