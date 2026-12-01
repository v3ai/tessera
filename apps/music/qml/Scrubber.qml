import QtQuick
import Tessera.Kit
import TesseraApp.Music

// Playback position: a slim bar that thickens under the finger, with elapsed / remaining time.
// `fraction` follows the player; dragging shows the finger position and seeks on release.
Item {
    id: root
    property real duration: 0                   // ms
    property real position: 0                   // ms
    readonly property bool dragging: area.pressed
    property real _drag: 0
    readonly property real fraction: duration > 0 ? Math.max(0, Math.min(1, (dragging ? _drag : position / duration))) : 0
    readonly property real shownMs: fraction * duration
    signal seekRequested(real ms)

    implicitHeight: 44
    implicitWidth: 320

    property real _thick: area.pressed ? 11 : 6
    Behavior on _thick { KitSpringBehavior { preset: KitMotion.snappy } }

    Rectangle {
        id: track
        objectName: "scrubTrack"
        y: 10 - height / 2
        width: parent.width
        height: root._thick
        radius: height / 2
        color: KitTheme.quaternaryLabel
        clip: true
        Rectangle {
            objectName: "scrubFill"
            width: track.width * root.fraction
            height: parent.height
            radius: track.radius
            color: root.dragging ? KitTheme.label : KitTheme.secondaryLabel
        }
    }
    KitText {
        objectName: "elapsed"
        y: 22
        text: Library.formatDuration(root.shownMs)
        font: KitTheme.caption1
        color: KitTheme.secondaryLabel
    }
    KitText {
        objectName: "remaining"
        y: 22
        anchors.right: parent.right
        text: "−" + Library.formatDuration(Math.max(0, root.duration - root.shownMs))
        font: KitTheme.caption1
        color: KitTheme.secondaryLabel
    }

    MouseArea {
        id: area
        objectName: "scrubArea"
        anchors.fill: parent
        anchors.topMargin: -6
        preventStealing: true
        function setFrom(mx) { root._drag = Math.max(0, Math.min(1, mx / width)) }
        onPressed: (m) => { setFrom(m.x); KitHaptics.selection() }
        onPositionChanged: (m) => { if (pressed) setFrom(m.x) }
        onReleased: root.seekRequested(root._drag * root.duration)
    }
}
