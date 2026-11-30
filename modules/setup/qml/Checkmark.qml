// Checkmark — tick drawn by us (original work).
import QtQuick
import Tessera.Core

Item {
    id: root
    property color color: Theme.accent
    property real thickness: 2.6

    implicitWidth: 18
    implicitHeight: 14
    width: implicitWidth
    height: implicitHeight

    Stroke { x1: 2; y1: root.height * 0.55; x2: root.width * 0.38; y2: root.height - 2; thickness: root.thickness; color: root.color }
    Stroke { x1: root.width * 0.38; y1: root.height - 2; x2: root.width - 2; y2: 2; thickness: root.thickness; color: root.color }
}
