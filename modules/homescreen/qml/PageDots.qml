// PageDots - the dots face of the PageControl: one 7 pt dot per home page, 16 pt apart.
// `position` is fractional (0 = first dot) so the highlight glides with the finger while paging.
import QtQuick
import Tessera.Core

Item {
    id: root
    property int count: 1
    property real position: 0
    readonly property real dot: 7
    readonly property real pitch: 16

    implicitWidth: Math.max(0, count) * pitch
    implicitHeight: dot
    width: implicitWidth
    height: implicitHeight

    // Which dot is at x (item coordinates); clamped.
    function indexAt(x: var): real { return Math.max(0, Math.min(count - 1, Math.floor(x / pitch))) }

    Repeater {
        model: root.count
        Rectangle {
            required property int index
            readonly property real near: Math.max(0, 1 - Math.abs(root.position - index))
            x: index * root.pitch + (root.pitch - root.dot) / 2
            y: 0
            width: root.dot
            height: root.dot
            radius: root.dot / 2
            color: HomeInk.primary
            opacity: 0.35 + 0.65 * near
        }
    }
}
