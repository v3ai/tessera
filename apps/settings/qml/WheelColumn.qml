import QtQuick
import Tessera.Kit

// One column of a picker wheel: the items scroll vertically and snap so one sits in the
// selection band; a selection haptic ticks for every item that crosses the band. `committed`
// fires when the column comes to rest on a new item (or on a tap), never while it is moving.
//   WheelColumn { model: 24; label: (i) => i; currentIndex: 10; onCommitted: (i) => ... }
ListView {
    id: column
    property var label: (i) => String(i)
    property int rowHeight: 34
    property int visibleRows: 5
    signal committed(int index)

    implicitWidth: 64
    height: rowHeight * visibleRows
    clip: true
    snapMode: ListView.SnapToItem
    highlightRangeMode: ListView.StrictlyEnforceRange
    preferredHighlightBegin: rowHeight * Math.floor(visibleRows / 2)
    preferredHighlightEnd: preferredHighlightBegin + rowHeight
    highlightMoveDuration: KitMotion.normal
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 2500

    property int _lastTick: currentIndex
    onCurrentIndexChanged: {
        if (moving && currentIndex !== _lastTick)
            KitHaptics.selection()
        _lastTick = currentIndex
    }
    onMovementEnded: committed(currentIndex)

    delegate: Item {
        id: item
        required property int index
        width: column.width
        height: column.rowHeight
        objectName: "wheelItem-" + index
        readonly property real distance: Math.abs((y - column.contentY) - column.preferredHighlightBegin) / column.rowHeight
        KitText {
            anchors.centerIn: parent
            text: column.label(item.index)
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.title3.pixelSize
            font.features: { "tnum": 1 }
            color: KitTheme.label
            opacity: Math.max(0.25, 1 - item.distance * 0.35)
        }
        MouseArea {
            anchors.fill: parent
            onClicked: {
                column.currentIndex = item.index
                KitHaptics.selection()
                column.committed(item.index)
            }
        }
    }
}
