// ProgressBar - linear determinate progress: a 4 pt capsule track with a tinted capsule fill.
//   ProgressBar { width: parent.width; progress: done / total; label: "Downloading"; valueText: "3 of 12" }
//
// Increases spring towards the new value (progress preset); decreases jump, so the bar never runs
// backwards. Once progress > 0 at least a round nub (track height) is visible. Mirrors in RTL.
import QtQuick

Item {
    id: root
    property real progress: 0
    property bool animated: true
    property color tint: KitTheme.accent
    property string label
    property string valueText
    readonly property real trackHeight: 4
    readonly property real displayedProgress: KitMotion.clamp(fill.value, 0, 1)

    implicitWidth: 200
    implicitHeight: (header.visible ? header.height + 6 : 0) + trackHeight
    Accessible.role: Accessible.ProgressBar
    Accessible.name: label

    KitSpring { id: fill; epsilon: 0.0005; preset: KitMotion.progress }
    property bool _ready: false
    Component.onCompleted: {
        fill.snapTo(KitMotion.clamp(progress, 0, 1))
        _ready = true
    }
    onProgressChanged: {
        const p = KitMotion.clamp(progress, 0, 1)
        if (!_ready)
            return
        if (!animated || p < fill.value || KitMotion.reduced)
            fill.snapTo(p)
        else
            fill.animateTo(p, fill.velocity)
    }

    Item {
        id: header
        visible: root.label !== "" || root.valueText !== ""
        width: parent.width
        height: Math.max(lab.implicitHeight, val.implicitHeight)
        KitText {
            id: lab
            text: root.label
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            elide: Text.ElideRight
            width: parent.width - val.implicitWidth - 8
        }
        KitText {
            id: val
            anchors.right: parent.right
            text: root.valueText
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }
    Rectangle {
        id: track
        objectName: "progressTrack"
        y: root.height - height
        width: parent.width
        height: root.trackHeight
        radius: height / 2
        color: KitTheme.fill
        Rectangle {
            objectName: "progressFill"
            height: parent.height
            radius: height / 2
            color: root.tint
            visible: root.displayedProgress > 0
            width: Math.max(height, parent.width * root.displayedProgress)
            x: root.LayoutMirroring.enabled ? parent.width - width : 0
        }
    }
}
