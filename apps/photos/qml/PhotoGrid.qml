// PhotoGrid - square thumbnails of a PhotoModel, newest at the bottom.
//
//   PhotoGrid { model: photos; columns: 4; onPhotoTapped: (i, path, rect) => viewer.open(...) }
//
// Thumbnails load asynchronously at a small size (see PhotoImageProvider), cells fade in, the
// cell of the photo that is currently flying in the viewer hides (UiHost.hiddenPath). `cellRect`
// gives the window rectangle of any cell so the viewer can fly back into it.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

GridView {
    id: grid

    property int columns: 4
    // Gap between cells: tighter as the cells get smaller (2 pt at 3 columns, 0.5 pt at 13).
    property real gap: columns <= 3 ? 2 : (columns <= 9 ? 1 : 0.5)
    // Column levels for the zoomable timeline, chosen so a cell is about 130 / 78 / 43 / 30 pt.
    readonly property var columnLevels: {
        const w = Math.max(1, width)
        const out = []
        for (const cell of [130, 78, 43, 30]) {
            const n = Math.max(1, Math.round(w / cell))
            if (out.length === 0 || n > out[out.length - 1])
                out.push(n)
        }
        return out
    }
    // Index of `columns` in columnLevels (the nearest level if it is not one of them).
    readonly property int columnLevel: {
        let best = 0
        for (let i = 1; i < columnLevels.length; ++i)
            if (Math.abs(columnLevels[i] - columns) < Math.abs(columnLevels[best] - columns))
                best = i
        return best
    }
    // Visual zoom of the whole grid around (zoomOriginX, zoomOriginY): follows a pinch, then springs
    // back to 1 once the new column count is laid out.
    property real zoomOriginX: width / 2
    property real zoomOriginY: height / 2
    readonly property alias visualScale: zoomSpring.value
    signal columnsChangedByUser(int columns)
    property bool selecting: false
    // path -> true
    property var selection: ({})
    readonly property int selectionCount: Object.keys(selection).length
    property bool showFavoriteBadge: true
    property bool showDaysLeft: false          // Recently Deleted: "29 days" on each cell
    property real bottomInset: 0
    property string footerText: ""

    signal photoTapped(int index, string path, rect cell)
    signal photoLongPressed(int index, string path, real x, real y)
    signal selectionEdited()

    function toggle(path) {
        const s = Object.assign({}, selection)
        if (s[path])
            delete s[path]
        else
            s[path] = true
        selection = s
        KitHaptics.selection()
        selectionEdited()
    }
    function clearSelection() {
        selection = ({})
        selectionEdited()
    }
    function selectAll() {
        const s = {}
        for (let i = 0; i < count; ++i)
            s[model.pathAt(i)] = true
        selection = s
        selectionEdited()
    }
    function selectedPaths() {
        return Object.keys(selection)
    }
    // Window rectangle of the cell `index` (scrolls it into view first). null if there is no model row.
    function cellRect(index) {
        if (index < 0 || index >= count)
            return null
        positionViewAtIndex(index, GridView.Contain)
        const col = index % columns
        const row = Math.floor(index / columns)
        const p = contentItem.mapToItem(null, col * cellWidth, row * cellHeight)
        return Qt.rect(p.x, p.y, cellWidth, cellHeight)
    }
    // Changes the column count keeping the photo under (anchorX, anchorY) (grid coordinates) in the
    // row under anchorY, then springs the visual zoom from what the old layout showed to 1.
    function setColumnsAnimated(n, anchorX, anchorY) {
        _setColumns(n, anchorX, anchorY, zoomSpring.value, 0)
    }
    // Same, anchored at the centre (one argument, for scripts).
    function zoomToColumns(n) {
        _setColumns(n, width / 2, height / 2, zoomSpring.value, 0)
    }
    // `fromScale` is the visual scale the old layout is shown at (a pinch in progress).
    function _setColumns(n, anchorX, anchorY, fromScale, velocity) {
        n = Math.max(1, Math.round(n))
        const s0 = fromScale
        if (n === columns) {
            zoomOriginX = anchorX
            zoomOriginY = anchorY
            zoomSpring.animateTo(1, velocity || 0)
            return
        }
        const oldCell = cellWidth
        const idx = Math.max(0, indexAt(Math.min(anchorX, width - 1), contentY + anchorY))
        const anchorIndex = idx >= 0 && idx < count ? idx : Math.max(0, count - 1)
        // Where in its cell the anchor falls (vertically), so the same photo stays under the finger.
        const oldRow = Math.floor(anchorIndex / columns)
        const fy = KitMotion.clamp((contentY + anchorY - originY - oldRow * cellHeight) / cellHeight, 0, 1)
        columns = n
        forceLayout()
        const newRow = Math.floor(anchorIndex / n)
        const lo = originY - topMargin
        const hi = originY + Math.max(0, contentHeight + bottomMargin - height)
        contentY = KitMotion.clamp(originY + newRow * cellHeight + fy * cellHeight - anchorY, lo, Math.max(lo, hi))
        // Start the new layout at the size the old one showed, then spring to rest.
        zoomOriginX = anchorX
        zoomOriginY = anchorY
        zoomSpring.snapTo(s0 * oldCell / cellWidth)
        zoomSpring.animateTo(1, velocity || 0)
        KitHaptics.selection()
        columnsChangedByUser(n)
    }
    // Direct visual zoom while a pinch is in progress (rubber band outside 0.5 .. 2).
    function pinchZoom(scale, originX, originY) {
        zoomOriginX = originX
        zoomOriginY = originY
        let s = scale
        if (s > 2)
            s = 2 + KitMotion.rubberBand(s - 2, 1, 0.55)
        else if (s < 0.5)
            s = 0.5 - KitMotion.rubberBand(0.5 - s, 0.5, 0.55)
        zoomSpring.snapTo(s)
    }
    // Pinch released with the visual scale `scale` and its velocity (per second): one level at most.
    function endPinch(scale, velocity, originX, originY) {
        const projected = scale * (1 + velocity * 0.15)
        let level = columnLevel
        if (projected >= 1.25)
            level = Math.max(0, level - 1)          // bigger cells, fewer columns
        else if (projected <= 0.8)
            level = Math.min(columnLevels.length - 1, level + 1)
        _setColumns(columnLevels[level], originX, originY, zoomSpring.value, velocity)
    }
    KitSpring {
        id: zoomSpring
        value: 1
        preset: KitMotion.smooth
        epsilon: 0.0005
    }
    transform: Scale {
        origin.x: grid.zoomOriginX
        origin.y: grid.zoomOriginY
        xScale: zoomSpring.value
        yScale: zoomSpring.value
    }

    function scrollToEnd() {
        contentY = Math.max(originY - topMargin, originY + contentHeight + bottomMargin - height)
    }

    cellWidth: width / columns
    cellHeight: cellWidth
    bottomMargin: bottomInset + KitTheme.safeBottom
    clip: true
    reuseItems: true
    cacheBuffer: 400
    boundsBehavior: Flickable.DragAndOvershootBounds
    flickableDirection: Flickable.VerticalFlick

    Rectangle {
        parent: grid
        z: -1
        anchors.fill: parent
        color: KitTheme.background
    }

    footer: Item {
        width: grid.width
        height: grid.footerText !== "" ? 72 : 0
        KitText {
            anchors.centerIn: parent
            text: grid.footerText
            font: KitTheme.body
            color: KitTheme.secondaryLabel
        }
    }

    // ---- selection mode: tap toggles, a sideways drag paints a range, a vertical one scrolls ----
    // An overlay above the cells (not inside a delegate, so the gesture survives autoscroll
    // recycling the cell it started on).
    MouseArea {
        id: dragSelect
        objectName: "dragSelectArea"
        parent: grid
        anchors.fill: parent
        z: 5
        enabled: grid.selecting
        preventStealing: true
        property int mode: 0                // 0 undecided, 1 painting, 2 scrolling
        property real sx: 0
        property real sy: 0
        property real lx: 0
        property real ly: 0
        property int startIndex: -1
        property int lastIndex: -1
        property bool adding: true
        property var base: ({})
        property real startContentY: 0
        property real vy: 0
        property real lastT: 0
        property real lastY: 0

        function indexUnder(x, y) {
            return grid.indexAt(x + grid.contentX, y + grid.contentY)
        }
        function minY() { return grid.originY - grid.topMargin }
        function maxY() { return Math.max(minY(), grid.originY + grid.contentHeight + grid.bottomMargin - grid.height) }
        // Select (or deselect) every cell between the start cell and `idx` in reading order.
        function paint(idx) {
            if (idx < 0 || idx === lastIndex)
                return
            if (lastIndex >= 0 && Math.floor(idx / grid.columns) !== Math.floor(lastIndex / grid.columns))
                KitHaptics.selection()      // one tick per row, not per cell
            lastIndex = idx
            const lo = Math.min(startIndex, idx), hi = Math.max(startIndex, idx)
            const s = Object.assign({}, base)
            for (let i = lo; i <= hi; ++i) {
                const p = grid.model.pathAt(i)
                if (adding)
                    s[p] = true
                else
                    delete s[p]
            }
            grid.selection = s
            grid.selectionEdited()
        }
        // Speed (pt/s) from the finger's depth into the 60 pt edge zones, up to 1200.
        function edgeSpeed(y) {
            const top = grid.topMargin + 60
            const bottom = grid.height - grid.bottomMargin - 60
            if (y < top)
                return -Math.min(1, (top - y) / 60) * 1200
            if (y > bottom)
                return Math.min(1, (y - bottom) / 60) * 1200
            return 0
        }

        onPressed: (mouse) => {
            mode = 0
            sx = lx = mouse.x
            sy = ly = mouse.y
            startIndex = indexUnder(mouse.x, mouse.y)
            lastIndex = -1
            startContentY = grid.contentY
            vy = 0
            lastT = Date.now()
            lastY = mouse.y
            if (grid.moving)
                grid.cancelFlick()
        }
        onPositionChanged: (mouse) => {
            lx = mouse.x
            ly = mouse.y
            const dx = mouse.x - sx, dy = mouse.y - sy
            if (mode === 0) {
                if (Math.abs(dx) > 8 && Math.abs(dx) > Math.abs(dy) && startIndex >= 0) {
                    mode = 1
                    adding = !grid.selection[grid.model.pathAt(startIndex)]
                    base = Object.assign({}, grid.selection)
                    KitHaptics.selection()
                } else if (Math.abs(dy) > 8) {
                    mode = 2
                    sy = mouse.y
                    startContentY = grid.contentY
                }
            }
            if (mode === 1) {
                paint(indexUnder(mouse.x, mouse.y))
                autoScroll.running = edgeSpeed(mouse.y) !== 0
            } else if (mode === 2) {
                let y = startContentY - (mouse.y - sy)
                if (y < minY())
                    y = minY() - KitMotion.rubberBand(minY() - y, grid.height)
                else if (y > maxY())
                    y = maxY() + KitMotion.rubberBand(y - maxY(), grid.height)
                grid.contentY = y
                const now = Date.now()
                const dt = now - lastT
                if (dt > 0) {
                    vy = vy * 0.4 + 0.6 * (mouse.y - lastY) / dt * 1000
                    lastT = now
                    lastY = mouse.y
                }
            }
        }
        onReleased: (mouse) => {
            autoScroll.running = false
            if (mode === 0) {
                const i = indexUnder(mouse.x, mouse.y)
                if (i >= 0)
                    grid.toggle(grid.model.pathAt(i))
            } else if (mode === 2) {
                if (grid.contentY < minY() || grid.contentY > maxY())
                    grid.returnToBounds()
                else if (Math.abs(vy) > 100)
                    grid.flick(0, vy)
            }
            mode = 0
        }
        onCanceled: {
            autoScroll.running = false
            if (mode === 2)
                grid.returnToBounds()
            mode = 0
        }
        Timer {
            id: autoScroll
            objectName: "dragSelectAutoScroll"
            interval: 16
            repeat: true
            onTriggered: {
                const v = dragSelect.edgeSpeed(dragSelect.ly)
                if (v === 0 || dragSelect.mode !== 1) {
                    running = false
                    return
                }
                grid.contentY = KitMotion.clamp(grid.contentY + v * interval / 1000, dragSelect.minY(), dragSelect.maxY())
                dragSelect.paint(dragSelect.indexUnder(dragSelect.lx, dragSelect.ly))
            }
        }
    }

    delegate: Item {
        id: cell
        required property int index
        required property string path
        required property string thumb
        required property bool favorite
        required property bool edited
        readonly property bool picked: grid.selection[path] === true
        objectName: "cell" + index
        Accessible.role: Accessible.Button
        Accessible.name: (cell.favorite ? qsTr("Favorite photo") : qsTr("Photo")) + " " + (cell.index + 1)
        Accessible.checkable: grid.selecting
        Accessible.checked: cell.picked
        Accessible.onPressAction: area.activate()
        width: grid.cellWidth
        height: grid.cellHeight
        opacity: UiHost.hiddenPath === path ? 0 : 1

        Rectangle {
            id: tile
            anchors.fill: parent
            anchors.margins: grid.gap / 2
            color: KitTheme.tertiaryFill
            // No clip: the cropped image stays inside the tile on its own, and unclipped cells
            // batch into a few draw calls instead of one scissored call each.
            scale: area.pressed && !grid.selecting ? 0.96 : 1
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

            Image {
                id: img
                anchors.fill: parent
                source: cell.thumb
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: UiHost.thumbSize
                sourceSize.height: UiHost.thumbSize
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
                scale: cell.picked ? 0.86 : 1
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
            }
            // Bottom shade behind the badges
            Rectangle {
                visible: cell.favorite && grid.showFavoriteBadge && !grid.selecting && grid.cellWidth >= 40
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 28
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.35) }
                }
            }
            KitIcon {
                objectName: "favoriteBadge"
                visible: cell.favorite && grid.showFavoriteBadge && !grid.selecting && grid.cellWidth >= 40
                x: 5
                y: parent.height - height - 5
                name: "heart"
                filled: true
                size: 13
                strokeWidth: 1.5
                color: "#FFFFFF"
            }
            // Recently Deleted: days until the photo goes for good.
            Rectangle {
                visible: grid.showDaysLeft
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 26
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.45) }
                }
                Text {
                    objectName: "daysLeft"
                    x: 5
                    y: parent.height - height - 3
                    readonly property int days: grid.showDaysLeft && Library.revision >= 0 ? Library.daysLeft(cell.path) : 0
                    text: days === 1 ? "1 day" : days + " days"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: "white"
                }
            }
            // Selection check
            Rectangle {
                objectName: "selectCheck"
                visible: grid.selecting
                x: parent.width - width - 6
                y: parent.height - height - 6
                width: 22
                height: 22
                radius: 11
                color: cell.picked ? KitTheme.accent : Qt.rgba(0, 0, 0, 0.25)
                border.width: 1.5
                border.color: "#FFFFFF"
                KitIcon {
                    anchors.centerIn: parent
                    visible: cell.picked
                    name: "check"
                    size: 13
                    strokeWidth: 3
                    color: "#FFFFFF"
                }
            }
        }

        MouseArea {
            id: area
            anchors.fill: parent
            function activate() {
                if (grid.selecting) {
                    grid.toggle(cell.path)
                    return
                }
                const p = tile.mapToItem(null, 0, 0)
                grid.photoTapped(cell.index, cell.path, Qt.rect(p.x, p.y, tile.width, tile.height))
            }
            onClicked: activate()
            onDoubleClicked: activate()
            onPressAndHold: {
                if (grid.selecting)
                    return
                const p = area.mapToItem(null, mouseX, mouseY)
                grid.photoLongPressed(cell.index, cell.path, p.x, p.y)
            }
        }
    }
}
