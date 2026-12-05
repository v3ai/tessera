// CCStatusRow - the Control Center's own status row (overlays spec 4.3, CC-3).
// The main status bar is hidden while Control Center is open; this row takes
// its place with more detail: carrier name, bars and Wi-Fi on the left, the
// indicators the main bar leaves out plus battery percentage and glyph on the
// right. All glyphs are drawn here (no icon-theme dependency for the shapes the
// main bar also draws; Bluetooth / hotspot / VPN use freedesktop icons).
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    objectName: "ccStatusRow"

    property color color: Theme.onWallpaper
    property bool alarmSet: false            // no alarm service yet; the shell may bind it
    // Mirrors of telephony (tests may override).
    property bool telephonyAvailable: Telephony.available
    property bool simPresent: Telephony.simPresent
    property string carrier: Telephony.operatorName

    readonly property bool cellularShown: !Network.airplaneMode && telephonyAvailable
    readonly property int signalLevel: !simPresent ? 0
        : Math.max(0, Math.min(4, Math.ceil(Telephony.signalStrength * 4 - 0.05)))
    readonly property string carrierText: Network.airplaneMode ? ""
        : !telephonyAvailable ? ""
        : !simPresent ? qsTr("No SIM")
        : carrier.length > 0 ? carrier : qsTr("Mobile")
    readonly property bool wifiShown: Network.wifiEnabled && Network.wifiConnected
    readonly property int wifiLevel: Math.max(1, Math.min(3, Math.ceil(Network.wifiStrength * 3 - 0.05)))
    readonly property int batteryPercent: Math.round(Battery.level * 100)

    height: CCStyle.statusRowHeight

    // A punch-hole near a side edge sits in the band of this row: that side starts after the hole
    // (centred cutouts, notches and waterdrops, leave both ears roomy and change nothing).
    readonly property rect cutout: Theme.cutout
    readonly property bool cutoutLeft: cutout.width > 0 && cutout.x < 76 && cutout.x + cutout.width < Theme.screenWidth / 2
    readonly property bool cutoutRight: cutout.width > 0 && !cutoutLeft && Theme.screenWidth - cutout.x - cutout.width < 76
                                        && cutout.x > Theme.screenWidth / 2
    readonly property real leftInset: cutoutLeft ? Math.max(CCStyle.statusRowInset, cutout.x + cutout.width + 12) : CCStyle.statusRowInset
    readonly property real rightInset: cutoutRight ? Math.max(CCStyle.statusRowInset, Theme.screenWidth - cutout.x + 12) : CCStyle.statusRowInset

    // ------------------------------------------------------------ left ear
    Row {
        id: leftRow
        objectName: "ccStatusLeft"
        x: root.leftInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: CCStyle.statusRowGap

        ShellText {
            objectName: "ccCarrier"
            anchors.verticalCenter: parent.verticalCenter
            visible: text.length > 0
            text: root.carrierText
            font.family: Theme.footnote.family
            font.pixelSize: Theme.footnote.pixelSize
            font.weight: Font.DemiBold
            color: root.color
        }
        Canvas {
            id: airplane
            objectName: "ccAirplane"
            anchors.verticalCenter: parent.verticalCenter
            visible: Network.airplaneMode
            width: 14; height: 14
            renderTarget: Canvas.Image
            property color tint: root.color
            onTintChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.fillStyle = tint
                ctx.beginPath()
                ctx.moveTo(7, 0.8); ctx.quadraticCurveTo(8.3, 0.8, 8.3, 2.4); ctx.lineTo(8.3, 5.2)
                ctx.lineTo(13.2, 8.4); ctx.lineTo(13.2, 9.8); ctx.lineTo(8.3, 8.2); ctx.lineTo(8.3, 11.2)
                ctx.lineTo(10.2, 12.6); ctx.lineTo(10.2, 13.4); ctx.lineTo(7, 12.6)
                ctx.lineTo(3.8, 13.4); ctx.lineTo(3.8, 12.6); ctx.lineTo(5.7, 11.2); ctx.lineTo(5.7, 8.2)
                ctx.lineTo(0.8, 9.8); ctx.lineTo(0.8, 8.4); ctx.lineTo(5.7, 5.2); ctx.lineTo(5.7, 2.4)
                ctx.quadraticCurveTo(5.7, 0.8, 7, 0.8)
                ctx.closePath(); ctx.fill()
            }
        }
        Item {
            objectName: "ccSignalBars"
            anchors.verticalCenter: parent.verticalCenter
            visible: root.cellularShown && root.simPresent
            width: 4 * 3 + 3 * 1.5
            height: 12
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 3
                    height: 4 + index * 2.67
                    x: index * 4.5
                    y: 12 - height
                    radius: 1
                    color: root.color
                    opacity: index < root.signalLevel ? 1.0 : 0.32
                }
            }
        }
        Canvas {
            id: wifi
            objectName: "ccWifi"
            anchors.verticalCenter: parent.verticalCenter
            visible: root.wifiShown
            width: 15.5; height: 11
            renderTarget: Canvas.Image
            property color tint: root.color
            property int level: root.wifiLevel
            onTintChanged: requestPaint()
            onLevelChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const cx = width / 2, cy = height - 0.5, span = Math.PI / 4
                const radii = [3.9, 7.1, 10.3]
                ctx.lineCap = "round"
                ctx.lineWidth = 2.2
                ctx.strokeStyle = tint
                for (let i = 0; i < 3; ++i) {
                    ctx.globalAlpha = i < level ? 1.0 : 0.30
                    ctx.beginPath()
                    ctx.arc(cx, cy, radii[i], -Math.PI / 2 - span, -Math.PI / 2 + span)
                    ctx.stroke()
                }
                ctx.globalAlpha = 1.0
                ctx.fillStyle = tint
                ctx.beginPath(); ctx.arc(cx, cy - 0.6, 1.3, 0, 2 * Math.PI); ctx.fill()
            }
        }
    }

    // ------------------------------------------------------------ right ear
    Row {
        id: rightRow
        objectName: "ccStatusRight"
        anchors.right: parent.right
        anchors.rightMargin: root.rightInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: CCStyle.statusRowGap

        // indicators the main bar omits (spec 3.2 / 4.3)
        Canvas {
            id: rotationLock
            objectName: "rotationLockIndicator"
            anchors.verticalCenter: parent.verticalCenter
            visible: ShellState.rotationLocked
            width: 14; height: 14
            renderTarget: Canvas.Image
            property color tint: root.color
            onTintChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.fillStyle = tint; ctx.strokeStyle = tint
                ctx.lineCap = "round"; ctx.lineWidth = 1.5
                ctx.beginPath(); ctx.arc(7, 7, 5.6, -0.2 * Math.PI, 1.55 * Math.PI); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(10.4, 0.6); ctx.lineTo(11.2, 3.6); ctx.lineTo(8.2, 3.4); ctx.fill()
                ctx.fillRect(5, 6.6, 4, 3.4)
                ctx.lineWidth = 1.1
                ctx.beginPath(); ctx.arc(7, 6.6, 1.3, Math.PI, 0); ctx.stroke()
            }
        }
        Canvas {
            id: alarm
            objectName: "alarmIndicator"
            anchors.verticalCenter: parent.verticalCenter
            visible: root.alarmSet
            width: 14; height: 14
            renderTarget: Canvas.Image
            property color tint: root.color
            onTintChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.strokeStyle = tint
                ctx.lineCap = "round"; ctx.lineWidth = 1.5
                ctx.beginPath(); ctx.arc(7, 7.8, 4.7, 0, Math.PI * 2); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(7, 5.2); ctx.lineTo(7, 7.9); ctx.lineTo(8.8, 8.9); ctx.stroke()
                ctx.lineWidth = 1.6
                ctx.beginPath(); ctx.moveTo(1.6, 3.6); ctx.lineTo(3.4, 1.8); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(12.4, 3.6); ctx.lineTo(10.6, 1.8); ctx.stroke()
            }
        }
        CCGlyph {
            objectName: "bluetoothIndicator"
            anchors.verticalCenter: parent.verticalCenter
            visible: Bluetooth.enabled && Bluetooth.connected
            name: "bluetooth-active-symbolic"
            size: CCStyle.statusGlyph
            color: root.color
        }
        CCGlyph {
            objectName: "hotspotIndicator"
            anchors.verticalCenter: parent.verticalCenter
            visible: Network.hotspotEnabled
            name: "network-wireless-hotspot-symbolic"
            size: CCStyle.statusGlyph
            color: root.color
        }
        CCGlyph {
            objectName: "vpnIndicator"
            anchors.verticalCenter: parent.verticalCenter
            visible: Network.vpnActive
            name: "network-vpn-symbolic"
            size: CCStyle.statusGlyph
            color: root.color
        }
        CCGlyph {
            objectName: "ccDndIndicator"
            anchors.verticalCenter: parent.verticalCenter
            visible: ShellState.doNotDisturb
            name: "moon"
            size: CCStyle.statusGlyph
            color: root.color
        }

        ShellText {
            objectName: "ccBatteryPercent"
            anchors.verticalCenter: parent.verticalCenter
            visible: Battery.present
            text: root.batteryPercent + "%"
            font.family: Theme.footnote.family
            font.pixelSize: Theme.footnote.pixelSize
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
            color: root.color
        }
        Item {
            id: battery
            objectName: "ccBattery"
            anchors.verticalCenter: parent.verticalCenter
            visible: Battery.present
            width: 27; height: 12
            readonly property color fillColor: Battery.charging ? Theme.green
                : ShellState.lowPowerMode ? Theme.yellow
                : Battery.level <= 0.2 ? Theme.red : root.color
            Rectangle {
                id: body
                width: 24.5; height: 12
                radius: 3.5
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.35)
            }
            Rectangle {
                objectName: "ccBatteryFill"
                x: 2; y: 2
                height: 8
                width: Math.max(1.5, (body.width - 4) * Motion.clamp(Battery.level, 0, 1))
                radius: 1.5
                color: battery.fillColor
            }
            Rectangle {
                x: body.width + 1; y: 4
                width: 1.5; height: 4
                radius: 0.75
                color: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.4)
            }
        }
    }
}
