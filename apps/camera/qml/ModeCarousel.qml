// ModeCarousel - VIDEO / PHOTO labels. `position` is continuous (0..n-1): the labels follow a finger
// drag 1:1 (dragBy / endDrag, driven by CameraScreen's swipe over the viewfinder) and settle on a
// spring. Labels are content-sized (a fixed gap between them), the selected one is yellow and the
// strip fades out towards its edges.
import QtQuick
import Tessera.Kit

Item {
    id: root

    // Video sits left of Photo: people swipe right from Photo to reach it.
    property var modes: [
        { id: "video", label: "VIDEO", name: "Video" },
        { id: "photo", label: "PHOTO", name: "Photo" }
    ]
    property int currentIndex: 1
    readonly property real position: spring.value
    readonly property real gap: 26
    // Finger travel per mode step (stepWidth * 2.4, as before).
    readonly property real stepWidth: modes.length > 1 ? (centres[modes.length - 1] - centres[0]) / (modes.length - 1) : 60
    readonly property real edgeFade: 40
    signal selected(int index)

    implicitHeight: 36

    // Label widths and the centre of each label on the strip, measured from the text.
    FontMetrics {
        id: metrics
        font.family: KitTheme.fontFamily
        font.pixelSize: Math.min(KitTheme.footnote.pixelSize, 13 * 1.3)   // chrome caps text scale at 1.3x
        font.weight: Font.DemiBold
        font.letterSpacing: 1.0
    }
    readonly property var widths: {
        const out = []
        for (let i = 0; i < modes.length; ++i)
            out.push(Math.ceil(metrics.advanceWidth(modes[i].label) + metrics.font.letterSpacing * modes[i].label.length))
        return out
    }
    readonly property var centres: {
        const out = []
        let c = 0
        for (let i = 0; i < widths.length; ++i) {
            if (i > 0)
                c += widths[i - 1] / 2 + gap + widths[i] / 2
            out.push(c)
        }
        return out
    }
    // Strip offset at a fractional position (linear between label centres, extrapolated beyond).
    function centreAt(p) {
        const n = centres.length
        if (n === 0)
            return 0
        if (n === 1)
            return centres[0] + p * stepWidth
        const i = Math.max(0, Math.min(n - 2, Math.floor(p)))
        return centres[i] + (centres[i + 1] - centres[i]) * (p - i)
    }

    property real _dragStart: 0

    function select(i) {
        i = Math.max(0, Math.min(modes.length - 1, i))
        spring.animateTo(i)
        if (i !== currentIndex) {
            currentIndex = i
            KitHaptics.selection()
            selected(i)
        }
    }
    function indexOf(id) {
        for (let i = 0; i < modes.length; ++i)
            if (modes[i].id === id)
                return i
        return -1
    }
    function beginDrag() {
        _dragStart = spring.value
        spring.snapTo(spring.value)
    }
    // dx: finger travel since beginDrag in points (negative = towards the next mode).
    function dragBy(dx) {
        let p = _dragStart - dx / (stepWidth * 2.4)
        // Rubber band beyond the first / last mode.
        if (p < 0) p = p * 0.3
        if (p > modes.length - 1) p = modes.length - 1 + (p - (modes.length - 1)) * 0.3
        spring.snapTo(p)
    }
    function endDrag(velocityX) {
        // A swipe moves one mode at most: the target is the mode nearest the projected position,
        // and a flick faster than 500 pt/s always tips one step in its direction.
        const start = Math.round(_dragStart)
        const vStrip = -velocityX / (stepWidth * 2.4)        // modes per second
        let target = Math.round(KitMotion.project(spring.value, vStrip, 0.998))
        if (velocityX < -500)
            target = Math.max(target, start + 1)
        else if (velocityX > 500)
            target = Math.min(target, start - 1)
        select(Math.max(start - 1, Math.min(start + 1, target)))
    }

    KitSpring {
        id: spring
        preset: KitMotion.snappy
        epsilon: 0.0005
    }
    Component.onCompleted: spring.snapTo(currentIndex)
    onCurrentIndexChanged: if (Math.abs(spring.target - currentIndex) > 0.001 && !spring.running) spring.animateTo(currentIndex)

    Repeater {
        model: root.modes
        Item {
            id: cell
            required property var modelData
            required property int index
            readonly property real dist: Math.abs(index - root.position)
            readonly property real cx: root.width / 2 + root.centres[index] - root.centreAt(root.position)
            objectName: "mode_" + modelData.id
            width: (root.widths[index] || 40) + 16
            height: 44
            y: (root.height - height) / 2
            x: cx - width / 2
            // Fade over the outer 40 pt of the strip; labels further than 1.5 steps away are gone.
            readonly property real edge: Math.min(cx, root.width - cx)
            opacity: root.enabled ? KitMotion.clamp(edge / root.edgeFade, 0, 1) * KitMotion.clamp((1.5 - dist) / 0.5, 0, 1) : 0.0
            Accessible.role: Accessible.Button
            Accessible.name: modelData.name + (index === root.currentIndex ? ", selected" : "")

            Text {
                anchors.centerIn: parent
                text: cell.modelData.label
                font: metrics.font
                color: Qt.tint("white", Qt.rgba(KitTheme.yellow.r, KitTheme.yellow.g, KitTheme.yellow.b, 1 - Math.min(1, cell.dist)))
            }
            MouseArea {
                anchors.fill: parent
                enabled: root.enabled
                onClicked: root.select(cell.index)
                onDoubleClicked: root.select(cell.index)
            }
        }
    }
}
