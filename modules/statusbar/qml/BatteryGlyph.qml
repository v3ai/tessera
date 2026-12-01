// BatteryGlyph - outlined body with the level fill, terminal nub, the percentage
// drawn inside the body and an optional charging bolt left of it (overlays
// spec 3.3). The number is knocked out of the fill: inside the filled part it
// is drawn in `knockColor` (the band colour), elsewhere in `color`.
// Fill colour: charging = green, low power = yellow, <= 20% = red, else `color`.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "batteryGlyph"
    property real level: 1
    property bool charging: false
    property bool lowPower: false
    property bool showPercent: true
    property color color: Theme.label
    property color knockColor: "#000000"

    readonly property bool low: level <= 0.2
    readonly property color fillColor: charging ? Theme.green
                                     : lowPower ? Theme.yellow
                                     : low ? Theme.red : color
    readonly property string percentText: Math.round(Math.max(0, Math.min(1, level)) * 100).toString()

    // room for the bolt (7 pt + 2 pt gap) left of the body while charging
    readonly property real lead: charging ? 9 : 0
    // body 24.5 x 12 + 1 pt gap + 1.5 pt nub
    implicitWidth: lead + 27
    implicitHeight: 12

    Rectangle {
        id: body
        objectName: "batteryBody"
        x: root.lead
        width: 24.5; height: 12
        radius: 3.5
        color: "transparent"
        border.width: 1
        border.color: root.color
        opacity: 0.35
    }

    // Number in the foreground colour (shows where the fill does not cover it).
    Text {
        id: numberOut
        objectName: "batteryPercent"
        visible: root.showPercent
        x: root.lead
        width: body.width
        height: body.height
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: root.percentText
        font.family: Theme.fontFamily
        font.pixelSize: 11          // spec 10.5 pt; pixel sizes are whole numbers
        font.weight: Font.Bold
        font.features: { "tnum": 1 }
        color: root.color
    }

    Item {
        id: fillClip
        x: root.lead + 1.5; y: 1.5
        width: body.width - 3
        height: body.height - 3
        clip: true
        Rectangle {
            id: fill
            objectName: "batteryFill"
            width: root.level > 0 ? Math.max(1.5, parent.width * Math.min(1, root.level)) : 0
            height: parent.height
            radius: 2
            color: root.fillColor
            Behavior on width { SpringBehavior { preset: Motion.smooth } }
            Behavior on color { ColorAnimation { duration: Motion.normal } }
            clip: true
            // The same number, in the band colour, only inside the fill.
            Text {
                objectName: "batteryPercentKnock"
                visible: root.showPercent
                x: -1.5
                y: -1.5
                width: body.width
                height: body.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: root.percentText
                font: numberOut.font
                color: root.knockColor
            }
        }
    }
    Rectangle {
        objectName: "batteryNub"
        x: root.lead + body.width + 1; y: (body.height - height) / 2
        width: 1.5; height: 4
        radius: 0.75
        color: root.color
        opacity: 0.40
    }
    // Charging bolt 7 x 10, 2 pt left of the body, scales in.
    Canvas {
        objectName: "batteryBolt"
        x: root.lead - 2 - width; y: 1
        width: 7; height: 10
        visible: scale > 0.01
        scale: root.charging ? 1 : 0
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        renderTarget: Canvas.Image
        onVisibleChanged: requestPaint()
        property color tint: root.color
        onTintChanged: requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.fillStyle = tint
            c.beginPath()
            c.moveTo(4.6, 0); c.lineTo(0.2, 5.8); c.lineTo(3.1, 5.8)
            c.lineTo(2.3, 10); c.lineTo(6.8, 4.1); c.lineTo(3.9, 4.1)
            c.closePath()
            c.fill()
        }
    }
}
