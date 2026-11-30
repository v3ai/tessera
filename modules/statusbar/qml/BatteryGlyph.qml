// BatteryGlyph - outlined body with level fill, terminal nub and optional bolt.
// Fill colour: charging = green, low power = yellow, <= 20% = red, else `color`.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "batteryGlyph"
    property real level: 1
    property bool charging: false
    property bool lowPower: false
    property color color: Theme.label

    readonly property bool low: level <= 0.2
    readonly property color fillColor: charging ? Theme.green
                                     : lowPower ? Theme.yellow
                                     : low ? Theme.red : color

    implicitWidth: 25
    implicitHeight: 12

    Rectangle {
        width: 22; height: 12
        radius: 3.5
        color: "transparent"
        border.width: 1
        border.color: root.color
        opacity: 0.45
    }
    Item {
        x: 2; y: 2
        width: 18; height: 8
        clip: true
        Rectangle {
            objectName: "batteryFill"
            width: root.level > 0 ? Math.max(1.5, parent.width * Math.min(1, root.level)) : 0
            height: parent.height
            radius: 2
            color: root.fillColor
            Behavior on width { SpringBehavior { preset: Motion.smooth } }
            Behavior on color { ColorAnimation { duration: Motion.normal } }
        }
    }
    Rectangle {
        x: 23; y: 4
        width: 1.8; height: 4
        radius: 0.9
        color: root.color
        opacity: 0.45
    }
    Canvas {
        objectName: "batteryBolt"
        x: 5; y: 1
        width: 12; height: 10
        visible: root.charging
        renderTarget: Canvas.Image
        onVisibleChanged: requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.fillStyle = "#FFFFFF"
            c.strokeStyle = "rgba(0,0,0,0.45)"
            c.lineWidth = 0.8
            c.beginPath()
            c.moveTo(7.2, 0.2); c.lineTo(2.6, 5.6); c.lineTo(5.6, 5.6)
            c.lineTo(4.6, 9.8); c.lineTo(9.4, 4.2); c.lineTo(6.4, 4.2)
            c.closePath()
            c.stroke(); c.fill()
        }
    }
}
