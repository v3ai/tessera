// PhotoEditor - non-destructive edit: rotate in quarter turns, crop with draggable corners and
// aspect presets, auto-enhance. Nothing touches the file; the result is a small edit record the
// Library stores (Library.setEdit) and every thumbnail follows.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Item {
    id: root

    property bool active: false
    property string path: ""
    property int rot: 0
    // Crop in the rotated frame, 0..1
    property real cx: 0
    property real cy: 0
    property real cw: 1
    property real ch: 1
    property bool enhance: false
    property real aspect: 0               // width / height in pixels; 0 = free
    property string aspectName: "Free"
    property int nativeW: 4
    property int nativeH: 3

    readonly property bool changed: rot !== 0 || enhance || cw < 0.999 || ch < 0.999 || cx > 0.001 || cy > 0.001
    readonly property real rw: rot % 2 === 0 ? nativeW : nativeH
    readonly property real rh: rot % 2 === 0 ? nativeH : nativeW

    visible: active || spring.value > 0.001
    opacity: KitMotion.clamp(spring.value, 0, 1)
    transform: Translate { y: (1 - spring.value) * 40 }
    enabled: active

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
        enhance = e.enhance
        aspect = 0
        aspectName = "Free"
        active = true
        spring.snapTo(0)
        spring.animateTo(1, 0)
    }
    function cancel() {
        active = false
        spring.animateTo(0, 0)
    }
    function done() {
        Library.setEdit(path, rot, cx, cy, cw, ch, enhance)
        KitHaptics.notification(KitHaptics.Success)
        active = false
        spring.animateTo(0, 0)
    }
    function revert() {
        rot = 0
        resetCrop()
        enhance = false
        KitHaptics.selection()
    }
    function resetCrop() {
        cx = 0; cy = 0; cw = 1; ch = 1
        aspect = 0
        aspectName = "Free"
    }
    function rotateLeft() {
        rot = (rot + 3) % 4
        resetCrop()
        kick.snapTo(1)
        kick.animateTo(0, 0)
        KitHaptics.selection()
    }
    // Largest centred rectangle of pixel ratio `a` inside the current crop.
    function applyAspect(a, name) {
        aspect = a
        aspectName = name
        KitHaptics.selection()
        if (a <= 0)
            return
        // pixel size of the current crop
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
        anchors.fill: parent
        color: KitTheme.groupedBackground
    }
    MouseArea { anchors.fill: parent }

    // ----------------------------------------------------------------- top bar
    Item {
        id: top
        width: parent.width
        height: KitTheme.navBarHeight
        NavButton {
            objectName: "editCancel"
            x: KitTheme.spacing.xs
            text: "Cancel"
            onClicked: root.cancel()
        }
        NavButton {
            objectName: "editRevert"
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Revert"
            destructive: true
            visible: root.changed
            onClicked: root.revert()
        }
        NavButton {
            objectName: "editDone"
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.spacing.xs
            text: "Done"
            bold: true
            onClicked: root.done()
        }
    }

    // ------------------------------------------------------------------ stage
    Item {
        id: stage
        objectName: "editStage"
        y: top.height
        width: parent.width
        height: parent.height - top.height - bottom.height
        readonly property real s: Math.min((width - 32) / Math.max(1, root.rw), (height - 32) / Math.max(1, root.rh))

        Item {
            id: holder
            anchors.centerIn: parent
            width: root.rw * stage.s
            height: root.rh * stage.s
            rotation: kick.value * 90
            scale: 1 - Math.abs(kick.value) * 0.12

            Rectangle {
                anchors.fill: parent
                color: KitTheme.tertiaryFill
            }
            Image {
                objectName: "editPreview"
                anchors.fill: parent
                source: root.path !== "" ? Library.previewUrl(root.path, root.rot, root.enhance) : ""
                sourceSize.width: 1600
                sourceSize.height: 1600
                fillMode: Image.Stretch
                asynchronous: true
            }

            // ----- crop overlay
            Item {
                id: overlay
                objectName: "cropOverlay"
                anchors.fill: parent
                readonly property real minSize: 0.08

                Rectangle { x: 0; y: 0; width: parent.width; height: root.cy * parent.height; color: Qt.rgba(0, 0, 0, 0.5) }
                Rectangle { x: 0; y: (root.cy + root.ch) * parent.height; width: parent.width; height: parent.height - y; color: Qt.rgba(0, 0, 0, 0.5) }
                Rectangle { x: 0; y: root.cy * parent.height; width: root.cx * parent.width; height: root.ch * parent.height; color: Qt.rgba(0, 0, 0, 0.5) }
                Rectangle { x: (root.cx + root.cw) * parent.width; y: root.cy * parent.height; width: parent.width - x; height: root.ch * parent.height; color: Qt.rgba(0, 0, 0, 0.5) }

                Item {
                    id: frame
                    objectName: "cropFrame"
                    x: root.cx * parent.width
                    y: root.cy * parent.height
                    width: root.cw * parent.width
                    height: root.ch * parent.height

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: 1.5
                        border.color: "#FFFFFF"
                    }
                    Repeater {
                        model: 2
                        delegate: Item {
                            required property int index
                            Rectangle { x: frame.width * (index + 1) / 3; width: 0.5; height: frame.height; color: Qt.rgba(1, 1, 1, 0.55) }
                            Rectangle { y: frame.height * (index + 1) / 3; height: 0.5; width: frame.width; color: Qt.rgba(1, 1, 1, 0.55) }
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

                // Corner handles. `fx`/`fy` say which edges the corner moves (0 = left/top, 1 = right/bottom).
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
                            x: modelData.fx === 0 ? 14 : 16
                            y: modelData.fy === 0 ? 14 : 30
                            width: 18
                            height: 4
                            radius: 2
                            color: "#FFFFFF"
                        }
                        Rectangle {
                            x: modelData.fx === 0 ? 14 : 30
                            y: modelData.fy === 0 ? 14 : 16
                            width: 4
                            height: 18
                            radius: 2
                            color: "#FFFFFF"
                        }
                        DragHandler {
                            target: null
                            property real ox
                            property real oy
                            property real ow
                            property real oh
                            onActiveChanged: if (active) { ox = root.cx; oy = root.cy; ow = root.cw; oh = root.ch }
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
                                    if (hFromW >= h) {
                                        h = hFromW
                                    } else {
                                        w = h * root.aspect * root.rh / root.rw
                                    }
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
    }

    // ---------------------------------------------------------------- bottom
    Item {
        id: bottom
        width: parent.width
        height: 44 + 14 + 62 + KitTheme.safeBottom
        y: parent.height - height

        Flickable {
            id: chips
            objectName: "aspectChips"
            x: 0
            y: 0
            width: parent.width
            height: 44
            contentWidth: chipRow.width + 2 * KitTheme.margin
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            clip: true
            Row {
                id: chipRow
                x: KitTheme.margin
                spacing: KitTheme.spacing.s
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: [
                        { name: "Free", a: 0 }, { name: "Square", a: 1 }, { name: "4:3", a: 4 / 3 }, { name: "3:4", a: 3 / 4 },
                        { name: "16:9", a: 16 / 9 }, { name: "9:16", a: 9 / 16 }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        objectName: "aspect_" + modelData.name
                        readonly property bool picked: root.aspectName === modelData.name
                        width: chipText.implicitWidth + 28
                        height: 32
                        radius: 16
                        color: picked ? KitTheme.accent : KitTheme.tertiaryFill
                        KitText {
                            id: chipText
                            anchors.centerIn: parent
                            text: modelData.name
                            font.family: KitTheme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: parent.picked ? "#FFFFFF" : KitTheme.label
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

        Row {
            y: 44 + 14
            width: parent.width
            height: 62
            component Tool: Item {
                id: tool
                property string iconName
                property string label
                property bool on: false
                signal clicked()
                width: parent.width / 2
                height: 62
                opacity: ta.pressed ? 0.5 : 1
                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    KitIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: tool.iconName
                        size: 26
                        color: tool.on ? KitTheme.yellow : KitTheme.accent
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tool.label
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: tool.on ? KitTheme.yellow : KitTheme.accent
                    }
                }
                MouseArea {
                    id: ta
                    anchors.fill: parent
                    property double last: 0
                    function fire() {
                        const now = Date.now()
                        if (now - last < 350)
                            return
                        last = now
                        tool.clicked()
                    }
                    onClicked: fire()
                    onDoubleClicked: fire()
                }
            }
            Tool { objectName: "editRotate"; iconName: "refresh"; label: "Rotate"; onClicked: root.rotateLeft() }
            Tool {
                objectName: "editEnhance"
                iconName: "sun"
                label: "Auto Enhance"
                on: root.enhance
                onClicked: {
                    root.enhance = !root.enhance
                    KitHaptics.selection()
                }
            }
        }
    }
}
