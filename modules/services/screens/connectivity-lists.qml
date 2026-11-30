import QtQuick
import Tessera.Core
import Tessera.Services

// Throwaway preview of the Wi-Fi and Bluetooth models in grouped-list form (not shipped UI).
Rectangle {
    width: 393
    height: 851
    color: Theme.groupedBackground
    Component.onCompleted: Bluetooth.startDiscovery()

    component Section: Column {
        id: sec
        property alias model: rep.model
        property string title
        property Component rowContent
        width: 361
        spacing: 6
        Text {
            text: sec.title.toUpperCase()
            font: Theme.footnote
            color: Theme.secondaryLabel
            leftPadding: 16
        }
        Rectangle {
            width: sec.width
            height: col.height
            radius: 12
            color: Theme.tertiaryBackground
            Column {
                id: col
                width: parent.width
                Repeater {
                    id: rep
                    delegate: Item {
                        id: row
                        required property var model
                        required property int index
                        width: col.width
                        height: 44
                        Loader {
                            anchors.fill: parent
                            sourceComponent: sec.rowContent
                            property var m: row.model
                        }
                        Rectangle {
                            visible: row.index < rep.count - 1
                            x: 16
                            y: 43
                            width: parent.width - 16
                            height: 1
                            color: Theme.separator
                        }
                    }
                }
            }
        }
    }

    Column {
        x: 16
        y: 64
        spacing: 24
        Section {
            title: "Wi-Fi networks"
            model: Network.accessPointModel
            rowContent: Item {
                Text {
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: m.ssid
                    font: Theme.body
                    color: Theme.label
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: (m.connected ? "Connected  " : m.known ? "Known  " : "") + (m.secured ? "Secured  " : "") + Math.round(m.strength * 100) + "%"
                    font: Theme.subheadline
                    color: m.connected ? Theme.blue : Theme.secondaryLabel
                }
            }
        }
        Section {
            title: "Bluetooth devices"
            model: Bluetooth.deviceModel
            rowContent: Item {
                Text {
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: m.name
                    font: Theme.body
                    color: Theme.label
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: m.connected ? "Connected" : m.paired ? "Not Connected" : "Nearby"
                    font: Theme.subheadline
                    color: m.connected ? Theme.blue : Theme.secondaryLabel
                }
            }
        }
    }
}
