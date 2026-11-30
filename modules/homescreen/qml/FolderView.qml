// FolderView - an open folder: a material panel that zooms out of the folder icon, with a
// title above it and the folder's apps in a 3-column grid. Everything is driven by one
// spring (`shown`), so opening and closing can be reversed at any moment.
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

    // Local metrics derived from Theme (a core-request asks for folder tokens).
    readonly property real cellW: Theme.iconSize.app + Theme.spacing.xxxl - Theme.spacing.xxs
    readonly property real cellH: Theme.iconSize.app + Theme.spacing.xxxl + Theme.spacing.s
    readonly property real padX: Theme.spacing.xl
    readonly property real padTop: Theme.spacing.xl
    readonly property real padBottom: Theme.spacing.m
    readonly property int rows: Math.max(1, Math.ceil(order.length / 3))
    readonly property real panelW: 3 * cellW + 2 * padX
    readonly property real panelH: rows * cellH + padTop + padBottom
    readonly property real panelX: (width - panelW) / 2
    readonly property real panelY: Math.max(Theme.safeArea.top + 80, (height - panelH) * 0.4)
    readonly property real _s0: originRect.width > 0 ? originRect.width / panelW : 0.2
    readonly property rect panelRect: Qt.rect(panelX, panelY, panelW, panelH)

    visible: active || dragOutActive
    // stays enabled while a dragged app has left the panel (the finger is still ours)
    property bool dragOutActive: false
    enabled: open || dragOutActive

    onOpenChanged: {
        if (open) order = apps
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
        if (!open) { dragApp = ""; titleField.focus = false }
    }
    onAppsChanged: if (dragApp === "") order = apps
    SpringValue { id: prog; preset: Motion.appLaunch }

    // Icon rect of one of the folder's apps (scene), for the launch zoom.
    function iconRectOf(appId) {
        for (let i = 0; i < cells.count; ++i) {
            const c = cells.itemAt(i)
            if (c && c.appId === appId)
                return c.iconBox.mapToItem(null, 0, 0, c.iconBox.width, c.iconBox.height)
        }
        return Qt.rect(0, 0, 0, 0)
    }
    function cellIndexAt(local) {   // index for a point in `zoom` coordinates, clamped to existing cells
        const col = Motion.clamp(Math.floor((local.x - padX) / cellW), 0, 2)
        const row = Motion.clamp(Math.floor((local.y - padTop) / cellH), 0, rows - 1)
        return Math.min(order.length - 1, row * 3 + col)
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

    Item {
        id: zoom
        x: root.panelX + (root.originRect.x + root.originRect.width / 2 - (root.panelX + root.panelW / 2)) * (1 - root.shown)
        y: root.panelY + (root.originRect.y + root.originRect.height / 2 - (root.panelY + root.panelH / 2)) * (1 - root.shown)
        width: root.panelW
        height: root.panelH
        scale: Motion.mix(root._s0, 1, root.shown)
        opacity: Math.min(1, root.shown * 2.2)
        transformOrigin: Item.Center

        Material {
            anchors.fill: parent
            kind: "regular"
            source: Backdrops.wallpaper
            radius: Theme.radius.folder
        }
        Rectangle {   // keeps the white labels readable on light wallpapers
            anchors.fill: parent
            radius: Theme.radius.folder
            color: Qt.rgba(0, 0, 0, Theme.dark ? 0.12 : 0.22)
        }

        TextInput {
            id: titleField
            objectName: "homeFolderTitle"
            anchors.bottom: parent.top
            anchors.bottomMargin: Theme.spacing.m
            width: parent.width
            horizontalAlignment: TextInput.AlignHCenter
            text: root.name
            font: Theme.title2
            color: Theme.onWallpaper
            selectByMouse: false
            inputMethodHints: Qt.ImhNoPredictiveText
            onEditingFinished: {
                focus = false
                if (text.trim().length > 0 && text !== root.name) root.renamed(text.trim())
                else text = root.name
            }
            Keys.onReturnPressed: editingFinished()
        }
        // Tapping the title edits it (the folder stays open under the keyboard).
        TapHandler {
            parent: titleField
            onTapped: { titleField.forceActiveFocus(); titleField.selectAll() }
        }

        Repeater {
            id: cells
            model: root.apps
            delegate: Item {
                id: cell
                required property string modelData
                readonly property string appId: modelData
                readonly property int idx: root.order.indexOf(appId)
                readonly property bool dragging: root.dragApp === appId
                readonly property bool editing: ShellState.editMode
                property alias iconBox: iconBox
                property point dragPos: Qt.point(0, 0)
                visible: idx >= 0
                width: root.cellW
                height: root.cellH
                x: dragging ? dragPos.x : root.padX + (Math.max(0, idx) % 3) * root.cellW
                y: dragging ? dragPos.y : root.padTop + Math.floor(Math.max(0, idx) / 3) * root.cellH
                z: dragging ? 10 : 0
                scale: dragging ? 1.1 : 1
                Behavior on x { enabled: !cell.dragging; SpringBehavior { preset: Motion.snappy } }
                Behavior on y { enabled: !cell.dragging; SpringBehavior { preset: Motion.snappy } }
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }

                Item {
                    id: wiggle
                    anchors.fill: parent
                    property real jig: 0
                    rotation: cell.editing && !cell.dragging ? jig : 0
                    Behavior on rotation { enabled: !cell.editing; SpringBehavior { preset: Motion.snappy } }
                    SequentialAnimation {
                        running: cell.editing && !cell.dragging && !ShellState.reduceMotion && root.active
                        loops: Animation.Infinite
                        NumberAnimation { target: wiggle; property: "jig"; to: 1.5; duration: 104 + (cell.idx * 7) % 30; easing.type: Easing.InOutSine }
                        NumberAnimation { target: wiggle; property: "jig"; to: -1.5; duration: 112 + (cell.idx * 11) % 30; easing.type: Easing.InOutSine }
                    }
                    Item {
                        id: iconBox
                        objectName: "folderIcon"
                        width: Theme.iconSize.app
                        height: Theme.iconSize.app
                        x: (parent.width - width) / 2
                        AppIcon { anchors.fill: parent; appId: cell.appId; size: parent.width }
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.radius.icon(width)
                            color: Qt.rgba(0, 0, 0, 0.35)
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
                        text: AppModel.app(cell.appId).name
                        font: Theme.iconLabel
                        color: Theme.onWallpaper
                    }
                    Rectangle {
                        id: minus
                        objectName: "folderMinus"
                        x: iconBox.x - 6
                        y: -6
                        width: 24
                        height: 24
                        radius: 12
                        color: Qt.rgba(0.42, 0.42, 0.45, 0.92)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.25)
                        opacity: cell.editing && !cell.dragging ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                        Rectangle { anchors.centerIn: parent; width: 11; height: 2.5; radius: 1.25; color: "#FFFFFF" }
                    }
                }
                property bool pressedDown: false
            }
        }

        // ---- input inside the panel
        property string pressApp: ""
        function cellAt(p) {   // p in zoom coordinates -> appId or ""
            for (let i = 0; i < cells.count; ++i) {
                const c = cells.itemAt(i)
                if (c && c.visible && p.x >= c.x && p.x <= c.x + c.width && p.y >= c.y && p.y <= c.y + c.height)
                    return c.appId
            }
            return ""
        }
        function cellItem(appId) {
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
                    zoom.pressApp = zoom.cellAt(point.pressPosition)
                    const c = zoom.cellItem(zoom.pressApp)
                    if (c) c.pressedDown = true
                } else {
                    const c = zoom.cellItem(zoom.pressApp)
                    if (c) c.pressedDown = false
                }
            }
            onTapped: (point) => {
                const app = zoom.cellAt(point.position)
                if (app === "") return
                const c = zoom.cellItem(app)
                if (ShellState.editMode) {
                    // minus badge area
                    const m = c.mapFromItem(zoom, point.position.x, point.position.y)
                    if (m.x < c.iconBox.x + 12 && m.y < 22) root.removeRequested(app)
                    return
                }
                root.launchRequested(app, root.iconRectOf(app))
            }
            onLongPressed: {
                if (zoom.pressApp !== "" && !ShellState.editMode) {
                    Haptics.impact(Haptics.Medium)
                    ShellState.editMode = true
                    zoom.armed = true
                }
            }
        }
        DragHandler {
            id: drag
            target: null
            onActiveChanged: {
                if (active) {
                    const app = zoom.cellAt(centroid.pressPosition)
                    if (app !== "" && (ShellState.editMode || zoom.armed)) {
                        if (!ShellState.editMode) ShellState.editMode = true
                        const c = zoom.cellItem(app)
                        c.pressedDown = false
                        c.dragPos = Qt.point(c.x, c.y)
                        zoom._grab = Qt.point(centroid.pressPosition.x - c.x, centroid.pressPosition.y - c.y)
                        root.dragApp = app
                        Haptics.impact(Haptics.Light)
                    }
                } else {
                    zoom.armed = false
                    zoom.finishDrag()
                }
            }
            onTranslationChanged: if (active && (root.dragApp !== "" || root.dragOutActive)) zoom.moveDrag()
        }
        property point _grab: Qt.point(0, 0)
        function moveDrag() {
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
            const inside = p.x >= -14 && p.x <= zoom.width + 14 && p.y >= -14 && p.y <= zoom.height + 14
            if (!inside) {
                root.dragOutActive = true
                const app = root.dragApp
                root.dragApp = ""
                root.home.beginDragOut(app, Qt.point(fp.x, fp.y), Qt.point(root.home.cellW / 2, root.home.iconSize / 2))
                root.closeRequested()
                return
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
        function finishDrag() {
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
