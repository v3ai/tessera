import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// One Wi-Fi network: (checkmark when current) name, lock, signal or a spinner while joining, and
// an info button that opens the Network page. Swipe to forget a saved network; long-press for the
// context menu (WifiPage wires both).
SwipeActions {
    id: swipe
    property var net: ({})
    signal tapped()
    signal info()
    signal menuRequested(Item row, real x, real y)

    objectName: "net-" + net.ssid
    actions: net.known ? [{ name: "forget", text: "Forget", color: KitTheme.red }] : []

    ListRow {
        id: row
        title: swipe.net.ssid
        onClicked: swipe.tapped()
        onLongPressed: (x, y) => swipe.menuRequested(row, x, y)
        Accessible.name: swipe.net.ssid + (swipe.net.secured ? ", secured" : "") + (swipe.net.connected ? ", connected" : "")

        Row {
            spacing: KitTheme.spacing.s
            // The current network: an accent checkmark (the trailing slot keeps the info button free).
            KitIcon {
                objectName: "currentCheck"
                visible: swipe.net.connected === true
                anchors.verticalCenter: parent.verticalCenter
                name: "check"
                size: 15
                strokeWidth: 2.6
                color: KitTheme.accent
            }
            KitIcon {
                visible: swipe.net.secured === true
                anchors.verticalCenter: parent.verticalCenter
                path: Glyphs.path("lock")
                size: 13
                color: KitTheme.label
            }
            Item {
                width: 20
                height: 20
                anchors.verticalCenter: parent.verticalCenter
                WifiBars {
                    objectName: "signal"
                    anchors.centerIn: parent
                    visible: WifiService.joining !== swipe.net.ssid
                    strength: swipe.net.strength || 0
                }
                Spinner {
                    objectName: "joinSpinner"
                    anchors.centerIn: parent
                    visible: WifiService.joining === swipe.net.ssid
                    size: 18
                }
            }
            // Room for the info button, which sits on top of the row (above its tap area).
            Item { width: 26; height: 1 }
        }

        // Info button: a 44 pt touch target around a 22 pt circled "i".
        Item {
            objectName: "info-" + swipe.net.ssid
            parent: row
            z: 10
            x: row.width - width - KitTheme.margin + 4
            width: 30
            height: 44
            anchors.verticalCenter: parent.verticalCenter
            Accessible.role: Accessible.Button
            Accessible.name: "Details for " + swipe.net.ssid
            Rectangle {
                anchors.centerIn: parent
                width: 22
                height: 22
                radius: 11
                color: "transparent"
                border.width: 1.5
                border.color: KitTheme.accent
                KitText {
                    anchors.centerIn: parent
                    text: "i"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.footnote.pixelSize + 1
                    font.weight: Font.DemiBold
                    color: KitTheme.accent
                }
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                onClicked: swipe.info()
            }
        }
    }
}
