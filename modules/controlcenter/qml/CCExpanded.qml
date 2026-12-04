// CCExpanded — the connectivity module blown up to full width: labelled
// switches for every radio plus drill-down lists of Wi-Fi networks and
// Bluetooth devices. The host animates its geometry (zoom from the small
// module); the content here lays out for its final size.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    // "main" | "wifi" | "bluetooth"
    property string page: "main"
    property real contentOpacity: 1

    function reset(): void { page = "main" }

    readonly property real _pad: Theme.spacing.l

    function _wifiIcon(s: var): var {
        return s > 0.75 ? "network-wireless-signal-excellent-symbolic"
             : s > 0.5 ? "network-wireless-signal-good-symbolic"
             : s > 0.25 ? "network-wireless-signal-ok-symbolic"
             : "network-wireless-signal-weak-symbolic"
    }
    function _btIcon(type: var): var {
        return type === "headphones" || type === "headset" ? "audio-headphones-symbolic"
             : type === "keyboard" ? "input-keyboard-symbolic"
             : "bluetooth-active-symbolic"
    }

    Material {
        anchors.fill: parent
        kind: "overlay"
        radius: Theme.radius.widget
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.widget
        color: Theme.dimmer
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.widget
        color: Theme.tileOff
    }

    Item {
        id: body
        anchors.fill: parent
        opacity: root.contentOpacity

        // ------------------------------------------------------------ main page
        component Cell: Item {
            id: cell
            property string title
            property string status
            property string icon
            property bool on
            property color onColor: Theme.blue
            property bool hasList: false
            property bool dimmed: false
            signal toggled()
            signal openList()

            height: 56
            opacity: dimmed ? 0.4 : 1

            CCTile {
                id: btn
                width: 48; height: 48; circle: true
                anchors.verticalCenter: parent.verticalCenter
                icon: cell.icon
                active: cell.on
                activeColor: cell.onColor; activeGlyph: Theme.onWallpaper
                inactiveColor: Theme.dimmer
                dimmed: cell.dimmed
                onClicked: cell.toggled()
                onLongPressed: if (cell.hasList) cell.openList()
            }
            Column {
                anchors.left: btn.right
                anchors.leftMargin: Theme.spacing.m
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                ShellText {
                    width: parent.width
                    text: cell.title
                    font: Theme.footnote
                    color: Theme.onWallpaper
                }
                ShellText {
                    width: parent.width
                    text: cell.status
                    font: Theme.caption1
                    color: Theme.onWallpaperSecondary
                }
            }
            TapHandler {
                enabled: !cell.dimmed
                // The label area opens the list when there is one, otherwise toggles.
                onTapped: {
                    Haptics.selection()
                    if (cell.hasList) cell.openList()
                    else cell.toggled()
                }
            }
        }

        Grid {
            id: mainPage
            objectName: "expandedMain"
            visible: root.page === "main"
            x: root._pad; y: root._pad
            width: parent.width - 2 * root._pad
            columns: 2
            columnSpacing: Theme.spacing.m
            rowSpacing: Theme.spacing.m

            readonly property real cw: (width - columnSpacing) / 2

            Cell {
                objectName: "expAirplane"
                width: mainPage.cw
                title: "Airplane Mode"; status: Network.airplaneMode ? "On" : "Off"
                icon: "airplane-mode-symbolic"; on: Network.airplaneMode; onColor: Theme.orange
                onToggled: Network.airplaneMode = !Network.airplaneMode
            }
            Cell {
                objectName: "expCellular"
                width: mainPage.cw
                title: "Mobile Data"
                status: !Network.cellularEnabled || Network.airplaneMode ? "Off"
                        : (Network.cellularTechnology.length > 0 ? Network.cellularTechnology : "On")
                icon: "network-cellular-signal-good-symbolic"
                on: Network.cellularEnabled && !Network.airplaneMode; onColor: Theme.green
                onToggled: Network.cellularEnabled = !Network.cellularEnabled
            }
            Cell {
                objectName: "expWifi"
                width: mainPage.cw
                title: "Wi-Fi"
                status: !Network.wifiEnabled ? "Off" : (Network.wifiConnected ? Network.wifiSsid : "Not Connected")
                icon: "network-wireless-signal-good-symbolic"; on: Network.wifiEnabled
                hasList: true
                onToggled: Network.wifiEnabled = !Network.wifiEnabled
                onOpenList: { Network.scan(); root.page = "wifi" }
            }
            Cell {
                objectName: "expBluetooth"
                width: mainPage.cw
                title: "Bluetooth"
                status: !Bluetooth.available ? "Unavailable" : !Bluetooth.enabled ? "Off" : (Bluetooth.connected ? "Connected" : "On")
                icon: "bluetooth-active-symbolic"; on: Bluetooth.enabled
                hasList: true; dimmed: !Bluetooth.available
                onToggled: Bluetooth.enabled = !Bluetooth.enabled
                onOpenList: root.page = "bluetooth"
            }
            Cell {
                objectName: "expHotspot"
                width: mainPage.cw
                title: "Hotspot"; status: Network.hotspotEnabled ? "On" : "Off"
                icon: "network-wireless-hotspot-symbolic"; on: Network.hotspotEnabled; onColor: Theme.green
                onToggled: Network.hotspotEnabled = !Network.hotspotEnabled
            }
            Cell {
                objectName: "expVpn"
                width: mainPage.cw
                title: "VPN"; status: Network.vpnActive ? "Connected" : "Not Connected"
                icon: "network-vpn-symbolic"; on: Network.vpnActive
                dimmed: true   // display-only until core allows writing vpnActive (docs/core-requests/controlcenter.md)
            }
        }

        // ------------------------------------------------------------ list pages
        Item {
            id: listPage
            objectName: "expandedList"
            anchors.fill: parent
            visible: root.page !== "main"
            readonly property bool isWifi: root.page === "wifi"

            Item {
                id: header
                x: root._pad; y: root._pad
                width: parent.width - 2 * root._pad
                height: 40

                CCTile {
                    objectName: "expBack"
                    id: back
                    width: 40; height: 40; circle: true
                    icon: "go-previous-symbolic"
                    inactiveColor: Theme.dimmer
                    glyphSize: Theme.iconSize.small
                    onClicked: root.page = "main"
                }
                ShellText {
                    anchors.left: back.right
                    anchors.leftMargin: Theme.spacing.m
                    anchors.right: toggle.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: listPage.isWifi ? "Wi-Fi" : "Bluetooth"
                    font: Theme.headline
                    color: Theme.onWallpaper
                }
                // Switch
                Rectangle {
                    id: toggle
                    objectName: "expSwitch"
                    readonly property bool on: listPage.isWifi ? Network.wifiEnabled : Bluetooth.enabled
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 51; height: 31; radius: height / 2
                    color: on ? Theme.switchOn : Theme.dimmer
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Rectangle {
                        width: 27; height: 27; radius: 13.5
                        y: 2
                        x: toggle.on ? toggle.width - width - 2 : 2
                        color: Theme.onWallpaper
                        Behavior on x { SpringBehavior { preset: Motion.snappy } }
                    }
                    TapHandler {
                        onTapped: {
                            Haptics.selection()
                            if (listPage.isWifi) Network.wifiEnabled = !Network.wifiEnabled
                            else Bluetooth.enabled = !Bluetooth.enabled
                        }
                    }
                }
            }

            Rectangle {
                id: sep
                x: root._pad; y: header.y + header.height + Theme.spacing.m
                width: parent.width - 2 * root._pad; height: 1
                color: Theme.separator
            }

            ListView {
                id: list
                objectName: "expandedListView"
                x: root._pad; y: sep.y + 1
                width: parent.width - 2 * root._pad
                height: parent.height - y - Theme.spacing.s
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: listPage.isWifi ? (Network.wifiEnabled ? Network.accessPoints : [])
                                       : (Bluetooth.enabled ? Bluetooth.devices : [])
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool wifi: listPage.isWifi
                    readonly property bool connected: !!modelData.connected
                    width: list.width
                    height: 52
                    scale: rowTap.pressed ? 0.98 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }

                    Icon {
                        id: rowIcon
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.wifi ? root._wifiIcon(row.modelData.strength) : root._btIcon(row.modelData.type)
                        size: Theme.iconSize.small
                        color: Theme.onWallpaper
                    }
                    Column {
                        anchors.left: rowIcon.right
                        anchors.leftMargin: Theme.spacing.m
                        anchors.right: rowTrail.left
                        anchors.rightMargin: Theme.spacing.s
                        anchors.verticalCenter: parent.verticalCenter
                        ShellText {
                            width: parent.width
                            text: row.wifi ? row.modelData.ssid : row.modelData.name
                            font: Theme.subheadline
                            color: Theme.onWallpaper
                        }
                        ShellText {
                            width: parent.width
                            visible: !row.wifi
                            text: row.connected ? "Connected" : "Not Connected"
                            font: Theme.caption1
                            color: Theme.onWallpaperSecondary
                        }
                    }
                    Row {
                        id: rowTrail
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacing.s
                        Icon {
                            visible: row.wifi && !!row.modelData.secured
                            name: "network-wireless-encrypted-symbolic"
                            size: Theme.iconSize.statusBar - 3
                            color: Theme.onWallpaperSecondary
                        }
                        Icon {
                            visible: row.connected
                            name: "object-select-symbolic"
                            size: Theme.iconSize.small
                            color: Theme.onWallpaper
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 1
                        color: Theme.separator
                        opacity: 0.5
                        visible: index < list.count - 1
                    }
                    TapHandler {
                        id: rowTap
                        onTapped: {
                            Haptics.selection()
                            if (row.wifi) {
                                if (!row.connected) Network.connectToNetwork(row.modelData.ssid)
                            } else if (row.connected) {
                                Bluetooth.disconnectDevice(row.modelData.address)
                            } else {
                                Bluetooth.connectDevice(row.modelData.address)
                            }
                        }
                    }
                }

                ShellText {
                    anchors.centerIn: parent
                    visible: list.count === 0
                    text: listPage.isWifi ? (Network.wifiEnabled ? "No networks found" : "Wi-Fi is off")
                                          : (Bluetooth.enabled ? "No devices" : "Bluetooth is off")
                    font: Theme.subheadline
                    color: Theme.onWallpaperSecondary
                }
            }
        }
    }
}
