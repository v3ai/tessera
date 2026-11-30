// ModeCarousel - PHOTO / VIDEO / SQUARE labels. `position` is continuous (0..2): the labels follow a
// finger drag 1:1 (dragBy / endDrag, driven by CameraScreen's swipe over the viewfinder) and settle
// on a spring. The current mode is yellow.
import QtQuick
import Tessera.Kit

Item {
    id: root

    property var modes: [
        { id: "photo", label: "PHOTO" },
        { id: "video", label: "VIDEO" },
        { id: "square", label: "SQUARE" }
    ]
    property int currentIndex: 0
    readonly property real position: spring.value
    readonly property real spacing: 76
    signal selected(int index)

    implicitHeight: 40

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
    function beginDrag() {
        _dragStart = spring.value
        spring.snapTo(spring.value)
    }
    // dx: finger travel since beginDrag in points (negative = towards the next mode).
    function dragBy(dx) {
        let p = _dragStart - dx / (spacing * 2.4)
        // Rubber band beyond the first / last mode.
        if (p < 0) p = p * 0.3
        if (p > modes.length - 1) p = modes.length - 1 + (p - (modes.length - 1)) * 0.3
        spring.snapTo(p)
    }
    function endDrag(velocityX) {
        // A swipe moves one mode at most; a flick in the same direction tips it over.
        const start = Math.round(_dragStart)
        const projected = spring.value - Math.max(-0.6, Math.min(0.6, velocityX / 1500))
        select(Math.max(start - 1, Math.min(start + 1, Math.round(projected))))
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
            objectName: "mode_" + modelData.id
            width: 80
            height: root.height
            x: root.width / 2 + (index - root.position) * root.spacing - width / 2
            opacity: root.enabled ? Math.max(0, 1 - Math.min(1, dist) * 0.35 - Math.max(0, dist - 1) * 0.5) : 0.0

            Text {
                anchors.centerIn: parent
                text: cell.modelData.label
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.footnote.pixelSize
                font.weight: Font.DemiBold
                font.letterSpacing: 0.8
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
