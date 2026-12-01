// OsdToast — small capsule with optional icon and one line of text.
import QtQuick
import Tessera.Core

Item {
    id: root
    property string text: ""
    property string iconName: ""
    // Silent mode: the bell gets a red slash (overlays spec 7.4).
    property bool slashed: false

    // Spec 7.4: 40 pt capsule, 16 pt padding, 18 pt glyph, 8 pt gap.
    readonly property real padding: 16
    readonly property real glyphSize: 18
    property Item sharedBackdrop: null  // Osd's SharedBackdrop (null: a plain Material)
    implicitHeight: 40
    implicitWidth: row.implicitWidth + padding * 2
    width: implicitWidth
    height: implicitHeight

    BackdropPatch {
        anchors.fill: parent
        backdrop: root.sharedBackdrop
        kind: "thick"
        radius: root.height / 2
    }
    Rectangle {
        anchors.fill: parent
        radius: root.height / 2
        color: "transparent"
        border.width: 0.5
        border.color: ShellState.darkMode ? Qt.rgba(1, 1, 1, 0.14) : Theme.separator
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.spacing.s
        Item {
            objectName: "osdToastGlyph"
            visible: root.iconName.length > 0
            width: root.glyphSize
            height: root.glyphSize
            anchors.verticalCenter: parent.verticalCenter
            Icon {
                anchors.fill: parent
                visible: root.iconName !== "bell"
                name: root.iconName === "bell" ? "" : root.iconName
                size: root.glyphSize
                color: Theme.label
            }
            // "bell": drawn here (original work), red when slashed.
            Canvas {
                id: bell
                objectName: "osdToastBell"
                anchors.fill: parent
                visible: root.iconName === "bell"
                renderTarget: Canvas.Image
                property color tint: root.slashed ? Theme.red : Theme.label
                onTintChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.scale(width / 24, height / 24)
                    ctx.fillStyle = tint
                    ctx.beginPath()
                    ctx.moveTo(12, 2.4)
                    ctx.bezierCurveTo(11.1, 2.4, 10.4, 3.1, 10.4, 4)
                    ctx.lineTo(10.4, 4.5)
                    ctx.bezierCurveTo(7.7, 5.2, 5.9, 7.6, 5.9, 10.5)
                    ctx.lineTo(5.9, 14.8); ctx.lineTo(4, 17.1); ctx.lineTo(4, 18.4)
                    ctx.lineTo(20, 18.4); ctx.lineTo(20, 17.1); ctx.lineTo(18.1, 14.8)
                    ctx.lineTo(18.1, 10.5)
                    ctx.bezierCurveTo(18.1, 7.6, 16.3, 5.2, 13.6, 4.5)
                    ctx.lineTo(13.6, 4)
                    ctx.bezierCurveTo(13.6, 3.1, 12.9, 2.4, 12, 2.4)
                    ctx.closePath(); ctx.fill()
                    ctx.beginPath(); ctx.arc(12, 19.6, 2.4, 0, Math.PI); ctx.fill()
                    if (root.slashed) {
                        // cut a gap around the slash so it reads as one stroke
                        ctx.globalCompositeOperation = "destination-out"
                        ctx.lineWidth = 4.5
                        ctx.beginPath(); ctx.moveTo(3, 3); ctx.lineTo(21, 21); ctx.stroke()
                        ctx.globalCompositeOperation = "source-over"
                    }
                }
            }
            // own slash, drawn so it reads on both glass appearances
            Rectangle {
                objectName: "osdToastSlash"
                visible: root.slashed
                anchors.centerIn: parent
                width: root.glyphSize * 1.06
                height: 1.6
                radius: 1
                rotation: 45
                color: Theme.red
            }
        }
        ShellText {
            objectName: "osdToastText"
            text: root.text
            font.family: Theme.subheadline.family
            font.pixelSize: Theme.subheadline.pixelSize
            font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
