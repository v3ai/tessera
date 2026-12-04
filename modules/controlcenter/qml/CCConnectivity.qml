// CCConnectivity — the 2x2 connectivity module (airplane, cellular data, wifi,
// bluetooth). Long-press any button (or the module) to expand it.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    property real radius: Theme.radius.widget

    signal expandRequested()

    // Radios that were on when airplane mode went on; restored when it goes off.
    property bool _hadWifi: false
    property bool _hadBluetooth: false

    function setAirplane(on: var): void {
        if (on === Network.airplaneMode)
            return
        if (on) {
            _hadWifi = Network.wifiEnabled
            _hadBluetooth = Bluetooth.enabled
            Network.airplaneMode = true
            Network.wifiEnabled = false
            Bluetooth.enabled = false
        } else {
            Network.airplaneMode = false
            if (_hadWifi)
                Network.wifiEnabled = true
            if (_hadBluetooth)
                Bluetooth.enabled = true
            _hadWifi = _hadBluetooth = false
        }
    }

    readonly property real _pad: CCStyle.connectivityPad
    readonly property real _btn: (width - 3 * _pad) / 2
    // Press hint (spec 4.8): lean toward the expanded state; moving 10 pt cancels.
    scale: press.pressed ? CCStyle.expandHintScale : 1
    Behavior on scale { SpringBehavior { preset: press.pressed ? CCStyle.pressPreset : CCStyle.releasePreset } }

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: root.radius
        color: Theme.tileOff
    }

    TapHandler {
        id: press
        objectName: "connectivityPress"
        gesturePolicy: TapHandler.DragThreshold
        dragThreshold: CCStyle.hintCancelDistance
        longPressThreshold: CCStyle.longPressSeconds
        onLongPressed: {
            Haptics.impact(Haptics.Medium)
            root.expandRequested()
        }
    }

    Grid {
        anchors.centerIn: parent
        columns: 2
        spacing: root._pad

        CCTile {
            objectName: "airplaneButton"
            width: root._btn; height: width; circle: true
            icon: "airplane-mode-symbolic"
            active: Network.airplaneMode
            activeColor: Theme.orange; activeGlyph: Theme.onWallpaper
            inactiveColor: Theme.dimmer
            onClicked: root.setAirplane(!Network.airplaneMode)
            onLongPressed: root.expandRequested()
        }
        CCTile {
            objectName: "cellularButton"
            width: root._btn; height: width; circle: true
            icon: "network-cellular-signal-good-symbolic"
            active: Network.cellularEnabled && !Network.airplaneMode
            activeColor: Theme.green; activeGlyph: Theme.onWallpaper
            inactiveColor: Theme.dimmer
            onClicked: Network.cellularEnabled = !Network.cellularEnabled
            onLongPressed: root.expandRequested()
        }
        CCTile {
            objectName: "wifiButton"
            width: root._btn; height: width; circle: true
            icon: "network-wireless-signal-good-symbolic"
            active: Network.wifiEnabled
            activeColor: Theme.blue; activeGlyph: Theme.onWallpaper
            inactiveColor: Theme.dimmer
            onClicked: Network.wifiEnabled = !Network.wifiEnabled
            onLongPressed: root.expandRequested()
        }
        CCTile {
            objectName: "bluetoothButton"
            width: root._btn; height: width; circle: true
            icon: "bluetooth-active-symbolic"
            active: Bluetooth.enabled
            dimmed: !Bluetooth.available
            activeColor: Theme.blue; activeGlyph: Theme.onWallpaper
            inactiveColor: Theme.dimmer
            onClicked: Bluetooth.enabled = !Bluetooth.enabled
            onLongPressed: root.expandRequested()
        }
    }
}
