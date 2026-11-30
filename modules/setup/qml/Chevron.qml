// Chevron — a small "<" drawn by us (original work), used by the Back button.
import QtQuick
import Tessera.Core

Item {
    id: root
    property color color: Theme.accent
    property real thickness: 2.6

    implicitWidth: 12
    implicitHeight: 20
    width: implicitWidth
    height: implicitHeight

    Stroke { x1: root.width - 2; y1: 2; x2: 2.5; y2: root.height / 2; thickness: root.thickness; color: root.color }
    Stroke { x1: 2.5; y1: root.height / 2; x2: root.width - 2; y2: root.height - 2; thickness: root.thickness; color: root.color }
}
