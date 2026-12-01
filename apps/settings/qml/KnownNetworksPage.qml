import QtQuick
import Tessera.Kit

// Wi-Fi > Edit: every saved network, in range or not. Swipe a row to forget it; (i) opens its page.
Page {
    id: page
    objectName: "knownNetworksPage"
    title: "Known Networks"

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            visible: WifiService.known.length > 0
            Repeater {
                model: WifiService.known
                delegate: SwipeActions {
                    id: kn
                    required property var modelData
                    objectName: "known-" + modelData.ssid
                    actions: [{ name: "forget", text: "Forget", color: KitTheme.red }]
                    onTriggered: (name) => { WifiService.forget(modelData.ssid); KitHaptics.notification(KitHaptics.Warning) }
                    ListRow {
                        title: kn.modelData.ssid
                        subtitle: kn.modelData.inRange ? "" : "Not in range"
                        chevron: true
                        onClicked: page.stack.push(Qt.resolvedUrl("WifiNetworkPage.qml"), { ssid: kn.modelData.ssid })
                    }
                }
            }
        }
        EmptyState {
            visible: WifiService.known.length === 0
            width: parent.width
            height: 260
            iconName: "wifi"
            title: "No Known Networks"
            message: "Networks you join are remembered here."
        }
        Hint { visible: WifiService.known.length > 0; mode: "plain"; text: "Swipe a network to forget it." }
    }
}
