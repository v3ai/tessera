// PhotoEditor - non-destructive editor, always on black (colours are judged on neutral black):
// Adjust (13 tools on a snapping carousel + a ruler dial), Filters (previews + intensity) and Crop
// (corner handles, aspect chips, rotate, flip). Press and hold the photo to see the original.
// Nothing touches the file: Done stores an edit spec (Library.setEditSpec, see photoedit.h) that
// every thumbnail follows. Cancel with changes asks first; Revert removes a saved edit.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos
import "EditGlyphs.js" as Glyphs

Item {
    id: root

    property bool active: false
    property string path: ""
    property int tab: 0                    // 0 Adjust, 1 Filters, 2 Crop
    property int rot: 0
    // Crop in the rotated frame, 0..1
    property real cx: 0
    property real cy: 0
    property real cw: 1
    property real ch: 1
    property bool flip: false
    property real straighten: 0            // kept from a saved edit (no straighten dial yet)
    property var adj: ({})                 // key -> value, see tools
    property string filter: ""
    property int filterAmount: 100
    property real aspect: 0                // width / height in pixels; 0 = free
    property string aspectName: "Free"
    property int nativeW: 4
    property int nativeH: 3
    property int tool: 0                   // index into tools
    property bool showingOriginal: false
    property string baselineSpec: "n"          // spec when the editor opened
    property bool hadEdit: false

    readonly property var tools: [
        { key: "au", name: "Auto", min: 0 }, { key: "ex", name: "Exposure", min: -100 },
        { key: "hi", name: "Highlights", min: -100 }, { key: "sh", name: "Shadows", min: -100 },
        { key: "co", name: "Contrast", min: -100 }, { key: "br", name: "Brightness", min: -100 },
        { key: "bp", name: "Black Point", min: -100 }, { key: "sa", name: "Saturation", min: -100 },
        { key: "vi", name: "Vibrance", min: -100 }, { key: "wa", name: "Warmth", min: -100 },
        { key: "ti", name: "Tint", min: -100 }, { key: "sp", name: "Sharpness", min: 0 },
        { key: "vg", name: "Vignette", min: 0 }
    ]
    readonly property var filters: [
        { key: "", name: "Original" }, { key: "vivid", name: "Vivid" }, { key: "warm", name: "Warm" },
        { key: "cool", name: "Cool" }, { key: "dramatic", name: "Dramatic" }, { key: "faded", name: "Faded" },
        { key: "mono", name: "Mono" }, { key: "ink", name: "Ink" }, { key: "sepia", name: "Sepia" }
    ]

    readonly property bool hasCrop: cw < 0.999 || ch < 0.999 || cx > 0.001 || cy > 0.001
    readonly property string spec: specFor(true)
    readonly property bool changed: spec !== baselineSpec
    readonly property bool cropChanged: rot !== 0 || flip || hasCrop
    readonly property real rw: rot % 2 === 0 ? nativeW : nativeH
    readonly property real rh: rot % 2 === 0 ? nativeH : nativeW
    // Compatibility with the old one-tap enhance: Auto at any strength.
    readonly property bool enhance: (adj.au || 0) > 0

    visible: active || spring.value > 0.001
    enabled: active

    function value(key) { return adj[key] || 0 }
    function setValue(key, v) {
        const a = Object.assign({}, adj)
        if (v)
            a[key] = Math.round(v)
        else
            delete a[key]
        adj = a
    }
    // The edit as a spec string (photoedit.h); `filterKey` replaces the filter (previews).
    function specFor(withCrop, filterKey) {
        const fk = filterKey !== undefined ? filterKey : filter
        const parts = []
        if (rot !== 0)
            parts.push("r" + rot)
        if (withCrop && hasCrop)
            parts.push("c" + [cx, cy, cw, ch].map(v => v.toFixed(4)).join(","))
        if (Math.abs(straighten) >= 0.05)
            parts.push("s" + Math.round(straighten * 10) / 10)
        if (flip)
            parts.push("fh")
        for (const t of tools) {
            const v = value(t.key)
            if (v !== 0)
                parts.push("a" + t.key + (v > 0 ? "+" : "") + v)
        }
        if (fk !== "" && (filterKey !== undefined || filterAmount > 0))
            parts.push("f" + fk + "," + (filterKey !== undefined ? 100 : filterAmount))
        return parts.length ? parts.join("_") : "n"
    }

    function begin(p) {
        path = p
        const info = Library.info(p)
        nativeW = info.nativeWidth > 0 ? info.nativeWidth : 4
        nativeH = info.nativeHeight > 0 ? info.nativeHeight : 3
        const e = Library.edit(p)
        rot = e.rotation
        cx = e.x
        cy = e.y
        cw = e.w
        ch = e.h
        flip = e.flip
        straighten = e.straighten
        const a = Object.assign({}, e.adjust)
        if (e.enhance && !a.au)
            a.au = 100                       // the old enhance is Auto at full strength
        adj = a
        filter = e.filter
        filterAmount = e.filter !== "" ? e.filterAmount : 100
        aspect = 0
        aspectName = "Free"
        tab = 0
        tool = 0
        toolList.currentIndex = 0
        toolList.positionViewAtIndex(0, ListView.Center)
        showingOriginal = false
        baselineSpec = specFor(true)
        hadEdit = e.edited
        active = true
        spring.snapTo(0)
        spring.animateTo(1, 0)
    }
    function close() {
        active = false
        showingOriginal = false
        spring.animateTo(0, 0)
    }
    function cancel() {
        if (changed)
            discardSheet.present()
        else
            close()
    }
    function done() {
        if (changed)
            Library.setEditSpec(path, spec)
        KitHaptics.selection()
        close()
    }
    function resetCrop() {
        cx = 0; cy = 0; cw = 1; ch = 1
        aspect = 0
        aspectName = "Free"
    }
    function resetAllCrop() {
        rot = 0
        flip = false
        straighten = 0
        resetCrop()
        KitHaptics.selection()
    }
    function rotateLeft() {
        rot = (rot + 3) % 4
        resetCrop()
        kick.snapTo(1)
        kick.animateTo(0, 0)
        KitHaptics.selection()
    }
    function toggleFlip() {
        flip = !flip
        // the crop mirrors with the image
        cx = 1 - cx - cw
        KitHaptics.selection()
    }
    function selectTool(i) {
        if (i === tool)
            return
        tool = i
        toolList.currentIndex = i
        KitHaptics.selection()
    }
    // Largest centred rectangle of pixel ratio `a` inside the current crop.
    function applyAspect(a, name) {
        aspect = a
        aspectName = name
        KitHaptics.selection()
        if (a <= 0)
            return
        const pw = cw * rw, ph = ch * rh
        let nw = pw, nh = pw / a
        if (nh > ph) {
            nh = ph
            nw = ph * a
        }
        const ncw = nw / rw, nch = nh / rh
        cx = cx + (cw - ncw) / 2
        cy = cy + (ch - nch) / 2
        cw = ncw
        ch = nch
    }

    KitSpring {
        id: spring
        epsilon: 0.0005
        preset: KitMotion.smooth
    }
    KitSpring {
        id: kick
        epsilon: 0.0005
        response: 0.35
        dampingFraction: 0.82
    }

    Rectangle {
        objectName: "editorBackground"
        anchors.fill: parent
        color: "black"
        opacity: KitMotion.clamp(spring.value, 0, 1)
    }
    MouseArea { anchors.fill: parent }

    // ----------------------------------------------------------------- top bar
    Item {
        id: top
        width: parent.width
        height: 52
        opacity: KitMotion.clamp(spring.value, 0, 1)
        TextButton {
            objectName: "editCancel"
            x: 16
            text: "Cancel"
            color: "white"
            onClicked: root.cancel()
        }
        TextButton {
            objectName: "editRevert"
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Revert"
            pixelSize: 15
            color: KitTheme.red
            visible: root.hadEdit && !root.changed
            onClicked: revertSheet.present()
        }
        TextButton {
            objectName: "editDone"
            anchors.right: parent.right
            anchors.rightMargin: 16
            text: "Done"
            bold: true
            color: KitTheme.yellow
            onClicked: root.done()
        }
    }

    // ------------------------------------------------------------------ canvas
    Item {
        id: stage
        objectName: "editStage"
        y: top.height
        width: parent.width
        height: toolArea.y - y
        opacity: KitMotion.clamp(spring.value, 0, 1)

        // Adjust / Filters: the edited photo, fitted, with a double-buffered preview so a dial
        // drag never flashes an empty frame.
        Item {
            id: fitted
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 8
            anchors.bottomMargin: 8
            visible: root.tab !== 2 || root.showingOriginal
            EditPreview {
                id: preview
                objectName: "editPreview"
                anchors.fill: parent
                source: !root.active || root.path === "" ? ""
                      : Library.editUrl(root.path, root.showingOriginal ? "n" : root.spec)
            }
            MouseArea {
                id: holdArea
                objectName: "editHold"
                anchors.fill: parent
                pressAndHoldInterval: 250
                onPressAndHold: root.showingOriginal = true
                onReleased: root.showingOriginal = false
                onCanceled: root.showingOriginal = false
            }
        }

        // Crop: the rotated, uncropped photo with the crop box over it.
        Item {
            id: holder
            visible: root.tab === 2 && !root.showingOriginal
            readonly property real s: Math.min((stage.width - 32) / Math.max(1, root.rw), (stage.height - 32) / Math.max(1, root.rh))
            anchors.centerIn: parent
            width: root.rw * s
            height: root.rh * s
            rotation: kick.value * 90
            scale: 1 - Math.abs(kick.value) * 0.12

            EditPreview {
                objectName: "cropPreview"
                anchors.fill: parent
                fillMode: Image.Stretch
                source: root.active && root.tab === 2 && root.path !== "" ? Library.editUrl(root.path, root.specFor(false)) : ""
            }

            Item {
                id: overlay
                objectName: "cropOverlay"
                anchors.fill: parent
                readonly property real minSize: 0.08
                readonly property color shade: Qt.rgba(0, 0, 0, 0.6)

                Rectangle { x: 0; y: 0; width: parent.width; height: root.cy * parent.height; color: overlay.shade }
                Rectangle { x: 0; y: (root.cy + root.ch) * parent.height; width: parent.width; height: parent.height - y; color: overlay.shade }
                Rectangle { x: 0; y: root.cy * parent.height; width: root.cx * parent.width; height: root.ch * parent.height; color: overlay.shade }
                Rectangle { x: (root.cx + root.cw) * parent.width; y: root.cy * parent.height; width: parent.width - x; height: root.ch * parent.height; color: overlay.shade }

                Item {
                    id: frame
                    objectName: "cropFrame"
                    x: root.cx * parent.width
                    y: root.cy * parent.height
                    width: root.cw * parent.width
                    height: root.ch * parent.height
                    readonly property bool busy: moveDrag.active || overlay.handleDragging

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.9)
                    }
                    // thirds grid, only while dragging
                    Repeater {
                        model: 2
                        delegate: Item {
                            required property int index
                            opacity: frame.busy ? 1 : 0
                            Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth } }
                            Rectangle { x: frame.width * (index + 1) / 3; width: 0.5; height: frame.height; color: Qt.rgba(1, 1, 1, 0.3) }
                            Rectangle { y: frame.height * (index + 1) / 3; height: 0.5; width: frame.width; color: Qt.rgba(1, 1, 1, 0.3) }
                        }
                    }
                    DragHandler {
                        id: moveDrag
                        objectName: "cropMove"
                        target: null
                        property real sx
                        property real sy
                        onActiveChanged: if (active) { sx = root.cx; sy = root.cy }
                        onTranslationChanged: {
                            if (!active)
                                return
                            root.cx = KitMotion.clamp(sx + translation.x / overlay.width, 0, 1 - root.cw)
                            root.cy = KitMotion.clamp(sy + translation.y / overlay.height, 0, 1 - root.ch)
                        }
                    }
                }

                property bool handleDragging: false
                // Corner handles: white L shapes (20 pt arms, 3 pt thick). `fx`/`fy` say which
                // edges the corner moves (0 = left/top, 1 = right/bottom).
                Repeater {
                    model: [{ fx: 0, fy: 0 }, { fx: 1, fy: 0 }, { fx: 0, fy: 1 }, { fx: 1, fy: 1 }]
                    delegate: Item {
                        id: handle
                        required property int index
                        required property var modelData
                        objectName: "cropHandle" + index
                        width: 48
                        height: 48
                        x: (root.cx + root.cw * modelData.fx) * overlay.width - width / 2
                        y: (root.cy + root.ch * modelData.fy) * overlay.height - height / 2
                        Rectangle {
                            x: modelData.fx === 0 ? 21 : 7
                            y: modelData.fy === 0 ? 21 : 24
                            width: 20
                            height: 3
                            color: "white"
                        }
                        Rectangle {
                            x: modelData.fx === 0 ? 21 : 24
                            y: modelData.fy === 0 ? 21 : 7
                            width: 3
                            height: 20
                            color: "white"
                        }
                        DragHandler {
                            target: null
                            property real ox
                            property real oy
                            property real ow
                            property real oh
                            onActiveChanged: {
                                overlay.handleDragging = active
                                if (active) { ox = root.cx; oy = root.cy; ow = root.cw; oh = root.ch }
                            }
                            onTranslationChanged: {
                                if (!active)
                                    return
                                const dx = translation.x / overlay.width, dy = translation.y / overlay.height
                                const m = overlay.minSize
                                // the opposite corner stays put
                                const ax = handle.modelData.fx === 0 ? ox + ow : ox
                                const ay = handle.modelData.fy === 0 ? oy + oh : oy
                                let px = KitMotion.clamp((handle.modelData.fx === 0 ? ox : ox + ow) + dx, 0, 1)
                                let py = KitMotion.clamp((handle.modelData.fy === 0 ? oy : oy + oh) + dy, 0, 1)
                                let w = Math.max(m, Math.abs(px - ax)), h = Math.max(m, Math.abs(py - ay))
                                const dirX = handle.modelData.fx === 0 ? -1 : 1
                                const dirY = handle.modelData.fy === 0 ? -1 : 1
                                if (root.aspect > 0) {
                                    // keep the pixel ratio: the larger relative change wins
                                    const hFromW = w * root.rw / (root.aspect * root.rh)
                                    if (hFromW >= h)
                                        h = hFromW
                                    else
                                        w = h * root.aspect * root.rh / root.rw
                                    // shrink until the rectangle fits inside the image
                                    const maxW = dirX < 0 ? ax : 1 - ax
                                    const maxH = dirY < 0 ? ay : 1 - ay
                                    const k = Math.min(1, maxW / w, maxH / h)
                                    w *= k
                                    h *= k
                                } else {
                                    w = Math.min(w, dirX < 0 ? ax : 1 - ax)
                                    h = Math.min(h, dirY < 0 ? ay : 1 - ay)
                                }
                                root.cx = dirX < 0 ? ax - w : ax
                                root.cy = dirY < 0 ? ay - h : ay
                                root.cw = w
                                root.ch = h
                            }
                        }
                    }
                }
            }
        }

        // "ORIGINAL" while the photo is held.
        Rectangle {
            objectName: "originalBadge"
            visible: root.showingOriginal
            anchors.horizontalCenter: parent.horizontalCenter
            y: 14
            width: originalText.implicitWidth + 16
            height: 20
            radius: 10
            color: Qt.rgba(1, 1, 1, 0.85)
            Text {
                id: originalText
                anchors.centerIn: parent
                text: "ORIGINAL"
                font.family: KitTheme.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.letterSpacing: 0.5
                color: "black"
            }
        }
    }

    // ------------------------------------------------------------- tool area
    Item {
        id: toolArea
        objectName: "toolArea"
        width: parent.width
        height: 156
        y: tabs.y - height
        opacity: KitMotion.clamp(spring.value, 0, 1)
        transform: Translate { y: (1 - spring.value) * 40 }

        // ---- Adjust
        Item {
            id: adjustPane
            objectName: "adjustPane"
            anchors.fill: parent
            visible: root.tab === 0
            Text {
                objectName: "adjustName"
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                text: root.tools[root.tool].name.toUpperCase()
                font.family: KitTheme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
                color: Qt.rgba(1, 1, 1, 0.7)
            }
            ListView {
                id: toolList
                objectName: "adjustTools"
                y: 28
                width: parent.width
                height: 52
                orientation: ListView.Horizontal
                model: root.tools
                spacing: 0
                clip: true
                snapMode: ListView.SnapToItem
                highlightRangeMode: ListView.StrictlyEnforceRange
                preferredHighlightBegin: width / 2 - 29
                preferredHighlightEnd: width / 2 + 29
                highlightMoveDuration: 250
                boundsBehavior: Flickable.StopAtBounds
                onCurrentIndexChanged: {
                    if (currentIndex >= 0 && currentIndex !== root.tool) {
                        root.tool = currentIndex
                        KitHaptics.selection()
                    }
                }
                delegate: Item {
                    id: td
                    required property int index
                    required property var modelData
                    readonly property int v: root.value(modelData.key)
                    readonly property bool current: index === root.tool
                    objectName: "adjustTool_" + modelData.key
                    width: 58
                    height: 52
                    Item {
                        id: dial
                        anchors.centerIn: parent
                        width: 44
                        height: 44
                        scale: td.current ? 1 : 0.86
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: "transparent"
                            border.width: 1.5
                            border.color: Qt.rgba(1, 1, 1, td.current ? 0.55 : 0.35)
                        }
                        ValueArc {
                            anchors.fill: parent
                            amount: td.v / 100
                            color: KitTheme.yellow
                        }
                        KitIcon {
                            anchors.centerIn: parent
                            visible: td.v === 0
                            path: Glyphs.path(td.modelData.key)
                            size: 22
                            strokeWidth: 1.6
                            color: td.current ? "white" : Qt.rgba(1, 1, 1, 0.7)
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: td.v !== 0
                            text: (td.v > 0 && td.modelData.min < 0 ? "+" : "") + td.v
                            font.family: KitTheme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: "white"
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.selectTool(td.index)
                        // double tap resets the tool
                        onDoubleClicked: {
                            root.setValue(td.modelData.key, 0)
                            KitHaptics.selection()
                        }
                    }
                }
            }
            RulerDial {
                id: adjustDial
                objectName: "adjustDial"
                y: 96
                width: parent.width
                height: 36
                from: root.tools[root.tool].min
                to: 100
                value: root.value(root.tools[root.tool].key)
                onMoved: (v) => root.setValue(root.tools[root.tool].key, v)
            }
        }

        // ---- Filters
        Item {
            id: filterPane
            objectName: "filterPane"
            anchors.fill: parent
            visible: root.tab === 1
            ListView {
                id: filterStrip
                objectName: "filterStrip"
                y: 8
                width: parent.width
                height: 88
                orientation: ListView.Horizontal
                spacing: 8
                leftMargin: 16
                rightMargin: 16
                clip: true
                model: root.filters
                delegate: Item {
                    id: fd
                    required property int index
                    required property var modelData
                    readonly property bool picked: root.filter === modelData.key
                    objectName: "filter_" + (modelData.key || "original")
                    width: 64
                    height: 88
                    Rectangle {
                        width: 64
                        height: 64
                        color: Qt.rgba(1, 1, 1, 0.08)
                        clip: true
                        Image {
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 128
                            sourceSize.height: 128
                            source: root.active && root.tab === 1 && root.path !== ""
                                    ? Library.editThumbUrl(root.path, root.specFor(true, fd.modelData.key)) : ""
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            border.width: fd.picked ? 2 : 0
                            border.color: KitTheme.yellow
                        }
                    }
                    Text {
                        y: 70
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: fd.modelData.name.toUpperCase()
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: fd.picked ? KitTheme.yellow : Qt.rgba(1, 1, 1, 0.7)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.filter = fd.modelData.key
                            root.filterAmount = 100
                            KitHaptics.selection()
                        }
                    }
                }
            }
            RulerDial {
                objectName: "filterDial"
                y: 104
                width: parent.width
                height: 36
                visible: root.filter !== ""
                from: 0
                to: 100
                value: root.filterAmount
                onMoved: (v) => root.filterAmount = v
            }
        }

        // ---- Crop
        Item {
            id: cropPane
            objectName: "cropTools"
            anchors.fill: parent
            visible: root.tab === 2
            Row {
                id: cropButtons
                y: 4
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 28
                IconButton { objectName: "editRotate"; glyph: "rotate"; label: "Rotate"; onClicked: root.rotateLeft() }
                IconButton { objectName: "editFlip"; glyph: "flip"; label: "Flip"; active: root.flip; onClicked: root.toggleFlip() }
            }
            TextButton {
                objectName: "cropReset"
                anchors.right: parent.right
                anchors.rightMargin: 16
                y: 12
                text: "RESET"
                pixelSize: 13
                bold: true
                color: KitTheme.yellow
                visible: root.cropChanged
                onClicked: root.resetAllCrop()
            }
            Flickable {
                id: chips
                objectName: "aspectChips"
                y: 76
                width: parent.width
                height: 44
                contentWidth: chipRow.width + 32
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                clip: true
                Row {
                    id: chipRow
                    x: 16
                    spacing: 8
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: [
                            { name: "Free", a: 0 }, { name: "Square", a: 1 }, { name: "4:3", a: 4 / 3 }, { name: "3:4", a: 3 / 4 },
                            { name: "16:9", a: 16 / 9 }, { name: "9:16", a: 9 / 16 }, { name: "3:2", a: 3 / 2 }, { name: "5:4", a: 5 / 4 }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            objectName: "aspect_" + modelData.name
                            readonly property bool picked: root.aspectName === modelData.name
                            width: chipText.implicitWidth + 26
                            height: 30
                            radius: 15
                            color: picked ? Qt.rgba(1, 1, 1, 0.9) : Qt.rgba(1, 1, 1, 0.14)
                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData.name
                                font.family: KitTheme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: parent.picked ? "black" : "white"
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.applyAspect(modelData.a, modelData.name)
                                onDoubleClicked: root.applyAspect(modelData.a, modelData.name)
                            }
                        }
                    }
                }
            }
        }
    }

    // --------------------------------------------------------------- tool tabs
    Row {
        id: tabs
        objectName: "editTabs"
        y: parent.height - KitTheme.safeBottom - height
        anchors.horizontalCenter: parent.horizontalCenter
        height: 34
        spacing: 28
        opacity: KitMotion.clamp(spring.value, 0, 1)
        Repeater {
            model: ["Adjust", "Filters", "Crop"]
            delegate: Item {
                required property int index
                required property string modelData
                objectName: "editTab" + index
                width: tabText.implicitWidth + 12
                height: 34
                Text {
                    id: tabText
                    anchors.centerIn: parent
                    text: modelData.toUpperCase()
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.6
                    color: root.tab === index ? "white" : Qt.rgba(1, 1, 1, 0.45)
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.tab !== index) {
                            root.tab = index
                            KitHaptics.selection()
                        }
                    }
                }
            }
        }
    }

    ActionSheet {
        id: discardSheet
        objectName: "discardSheet"
        anchors.fill: parent
        actions: [{ text: "Discard Changes", destructive: true }]
        onTriggered: root.close()
    }
    ActionSheet {
        id: revertSheet
        objectName: "revertSheet"
        anchors.fill: parent
        message: "This removes all edits made to this photo."
        actions: [{ text: "Revert to Original", destructive: true }]
        onTriggered: {
            Library.revertEdit(root.path)
            KitHaptics.selection()
            root.close()
        }
    }

    component TextButton: Item {
        id: tb
        property string text
        property color color: "white"
        property bool bold: false
        property int pixelSize: 17
        signal clicked()
        width: Math.max(44, label.implicitWidth + 8)
        height: 52
        Text {
            id: label
            anchors.centerIn: parent
            text: tb.text
            font.family: KitTheme.fontFamily
            font.pixelSize: tb.pixelSize
            font.weight: tb.bold ? Font.DemiBold : Font.Normal
            color: tb.color
            opacity: tbArea.pressed ? 0.5 : 1
        }
        MouseArea { id: tbArea; anchors.fill: parent; onClicked: tb.clicked() }
    }
    component IconButton: Item {
        id: ib
        property string glyph
        property string label
        property bool active: false
        signal clicked()
        width: 64
        height: 60
        opacity: ibArea.pressed ? 0.5 : 1
        Column {
            anchors.centerIn: parent
            spacing: 4
            KitIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                path: Glyphs.path(ib.glyph)
                size: 26
                strokeWidth: 1.6
                color: ib.active ? KitTheme.yellow : "white"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: ib.label
                font.family: KitTheme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Medium
                color: ib.active ? KitTheme.yellow : Qt.rgba(1, 1, 1, 0.8)
            }
        }
        MouseArea {
            id: ibArea
            anchors.fill: parent
            property double last: 0
            function fire() {
                const now = Date.now()
                if (now - last < 350)
                    return
                last = now
                ib.clicked()
            }
            onClicked: fire()
            onDoubleClicked: fire()
        }
    }
}
