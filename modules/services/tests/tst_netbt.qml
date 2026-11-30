import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services

// Network and Bluetooth through the QML API, on the mock backends.
TestCase {
    id: root
    name: "Connectivity"

    property var pairing: null

    ListView {
        id: apView
        width: 300; height: 300
        model: Network.accessPointModel
        delegate: Item { width: 300; height: 40; property string s: ssid; property bool c: connected }
    }

    function init() {
        Network.airplaneMode = false
        Network.wifiEnabled = true
        Network.connectToNetwork("Home Network")
        Bluetooth.enabled = true
        Bluetooth.stopDiscovery()
    }

    function test_accessPointModelBindsToView() {
        verify(apView.count >= 3)
        compare(Network.accessPointModel.count, apView.count)
        var first = Network.accessPointModel.get(0)
        compare(first.ssid, "Home Network")
        verify(first.connected)
        verify(first.known)
        verify(first.secured)
        compare(Network.accessPoints[0].ssid, "Home Network")
    }

    function test_joinWithPasswordAndCallback() {
        var res = null
        verify(Network.connectToNetwork("Neighbour 5G", "", function (ok, err) { res = [ok, err] }))
        compare(res[0], false)
        compare(Network.lastError, "Incorrect password")
        verify(Network.connectToNetwork("Neighbour 5G", "correct horse", function (ok, err) { res = [ok, err] }))
        compare(res[0], true)
        compare(Network.wifiSsid, "Neighbour 5G")
        tryVerify(function () { return apView.itemAtIndex(0) && apView.itemAtIndex(0).s === "Neighbour 5G" })
        Network.forget("Neighbour 5G")
        verify(!Network.wifiConnected)
        Network.connectToNetwork("Home Network")
        verify(Network.wifiConnected)
    }

    function test_airplaneModeSwitchesRadiosAndRestores() {
        verify(Network.wifiEnabled && Network.cellularEnabled && Bluetooth.enabled)
        Network.airplaneMode = true
        verify(!Network.wifiEnabled)
        verify(!Network.cellularEnabled)
        verify(!Bluetooth.enabled)
        verify(!Network.wifiConnected)
        compare(Network.accessPointModel.count, 0)
        Network.airplaneMode = false
        verify(Network.wifiEnabled && Network.cellularEnabled && Bluetooth.enabled)
        verify(Network.wifiConnected)
    }

    function test_hotspotToggle() {
        verify(!Network.hotspotEnabled)
        Network.hotspotEnabled = true
        verify(Network.hotspotEnabled)
        verify(Network.hotspotSsid.length > 0)
        Network.hotspotEnabled = false
        verify(!Network.hotspotEnabled)
    }

    function test_bluetoothPairingConfirmation() {
        Bluetooth.startDiscovery()
        verify(Bluetooth.discovering)
        tryCompare(Bluetooth.deviceModel, "count", 5)
        var addr = "AA:BB:CC:00:00:02"
        var result = null
        Bluetooth.pair(addr, function (ok, err) { result = ok })
        compare(Bluetooth.pairingAddress, addr)
        compare(Bluetooth.pairingName, "Kitchen Speaker")
        compare(Bluetooth.pairingPasskey.length, 6)
        Bluetooth.confirmPairing(true)
        compare(result, true)
        compare(Bluetooth.pairingAddress, "")
        var d = Bluetooth.deviceModel.get(Bluetooth.deviceModel.indexOf(addr))
        verify(d.paired)
        verify(d.connected)
        verify(Bluetooth.connected)
        Bluetooth.forget(addr)
        Bluetooth.stopDiscovery()
        compare(Bluetooth.deviceModel.indexOf(addr), -1)
        verify(!Bluetooth.connected)
    }

    function test_bluetoothOffDisconnectsAndBlocksConnect() {
        Bluetooth.connectDevice("00:11:22:33:44:55")
        verify(Bluetooth.connected)
        Bluetooth.enabled = false
        verify(!Bluetooth.connected)
        Bluetooth.connectDevice("00:11:22:33:44:55")
        verify(!Bluetooth.connected)
        Bluetooth.enabled = true
    }
}
