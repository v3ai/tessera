import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "bluetoothPage"
    title: "Bluetooth"

    property string target: ""
    property string targetName: ""

    // Other devices can only find this phone while its Bluetooth settings are open (reference
    // behaviour); pages pushed on top (device details) keep this one alive, so it stays visible.
    Component.onCompleted: {
        BluetoothService.setDiscoverable(true)
        if (BluetoothService.enabled)
            BluetoothService.startDiscovery()
    }
    Component.onDestruction: {
        BluetoothService.stopDiscovery()
        BluetoothService.setDiscoverable(false)
    }

    Connections {
        target: BluetoothService
        function onActionFinished(id, action, ok, error) {
            if (ok) {
                KitHaptics.notification(KitHaptics.Success)
            } else {
                KitHaptics.notification(KitHaptics.Error)
                failure.title = action === "pair" ? "Pairing Failed" : "Could Not Connect"
                failure.message = "Make sure the device is turned on and in range, then try again."
                failure.present()
            }
        }
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "bluetoothToggle"
                title: "Bluetooth"
                showSwitch: true
                checked: BluetoothService.enabled
                enabled: BluetoothService.available
                onToggled: (on) => { BluetoothService.enabled = on; KitHaptics.selection() }
            }
        }
        Hint {
            objectName: "bluetoothHint"
            mode: "footer"
            text: !BluetoothService.available
                  ? "Bluetooth is not available on this device."
                  : (BluetoothService.enabled
                     ? "This phone is discoverable as “" + SystemInfo.deviceName + "” while Bluetooth settings are open."
                     : "")
        }

        Hint { visible: BluetoothService.enabled && BluetoothService.myDevices.length > 0; mode: "header"; text: "My devices" }
        ListSection {
            visible: BluetoothService.enabled && BluetoothService.myDevices.length > 0
            Repeater {
                model: BluetoothService.myDevices
                delegate: SwipeActions {
                    id: mine
                    required property var modelData
                    objectName: "mydev-" + modelData.name
                    actions: [{ name: "forget", text: "Forget", color: KitTheme.red }]
                    onTriggered: (name) => BluetoothService.unpair(modelData.id)
                    SRow {
                        glyph: mine.modelData.kind
                        tint: mine.modelData.connected ? KitTheme.blue : KitTheme.gray
                        title: mine.modelData.name
                        value: BluetoothService.busyId === mine.modelData.id ? "Connecting…" : (mine.modelData.connected ? "Connected" : "Not Connected")
                        onClicked: mine.modelData.connected ? BluetoothService.disconnectDevice(mine.modelData.id) : BluetoothService.connectDevice(mine.modelData.id)
                    }
                }
            }
        }

        Hint { visible: BluetoothService.enabled; mode: "header"; text: "Other devices" }
        ListSection {
            visible: BluetoothService.enabled
            Repeater {
                model: BluetoothService.otherDevices
                delegate: SRow {
                    id: other
                    required property var modelData
                    objectName: "other-" + modelData.name
                    glyph: modelData.kind
                    tint: KitTheme.gray
                    title: modelData.name
                    value: BluetoothService.busyId === modelData.id ? "Pairing…" : ""
                    onClicked: {
                        page.target = modelData.id
                        page.targetName = modelData.name
                        confirm.title = "Pair with “" + modelData.name + "”?"
                        confirm.present()
                    }
                }
            }
            ListRow {
                visible: BluetoothService.discovering && BluetoothService.otherDevices.length === 0
                selectable: false
                title: "Searching…"
                Spinner { size: 18 }
            }
        }
    }

    Alert {
        id: confirm
        objectName: "pairAlert"
        anchors.fill: parent
        message: "Both devices will show the same code. Accept it on the other device too."
        actions: [{ text: "Cancel" }, { text: "Pair", bold: true }]
        onTriggered: (i) => { if (i === 1) BluetoothService.pair(page.target) }
    }
    Alert {
        id: failure
        objectName: "bluetoothFailure"
        anchors.fill: parent
        actions: [{ text: "OK", bold: true }]
    }
}
