import QtQuick
import Tessera.Kit

// Wi-Fi > (i): one network. Forget (with confirmation), Auto-Join, Disconnect for the current network,
// and its IPv4 / DNS values. Long-press a value row to copy it.
Page {
    id: page
    objectName: "wifiNetworkPage"
    property string ssid
    title: ssid

    // Re-read whenever the service changes (join, disconnect, auto-join).
    readonly property var net: {
        const all = WifiService.networks.concat(WifiService.knownNetworks)
        for (const n of all)
            if (n.ssid === ssid)
                return n
        return { ssid: ssid, known: false, connected: false }
    }
    readonly property var info: { WifiService.networks; return WifiService.details(ssid) }
    readonly property bool hasAddress: (info.ipv4Address || "") !== ""

    function copy(text) {
        clip.text = text
        clip.selectAll()
        clip.copy()
        KitHaptics.impact(KitHaptics.Light)
        copied.shown = true
        copiedTimer.restart()
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            visible: page.net.known === true
            ButtonRow {
                objectName: "forgetRow"
                text: "Forget This Network"
                onClicked: { KitHaptics.notification(KitHaptics.Warning); confirm.present() }
            }
        }
        ListSection {
            visible: page.net.connected === true
            ButtonRow {
                objectName: "disconnectRow"
                text: "Disconnect"
                onClicked: WifiService.disconnectFromNetwork()
            }
        }
        ListSection {
            visible: page.net.known === true
            ListRow {
                objectName: "autoJoinRow"
                title: "Auto-Join"
                showSwitch: true
                checked: page.info.autoJoin !== false
                onToggled: (on) => { WifiService.setAutoJoin(page.ssid, on); KitHaptics.selection() }
            }
        }

        Hint { visible: page.hasAddress; mode: "header"; text: "IPv4 Address" }
        ListSection {
            visible: page.hasAddress
            ListRow { objectName: "configureIp"; title: "Configure IP"; value: page.info.configureIp || "Automatic"; selectable: false }
            ListRow {
                objectName: "ipv4Address"
                title: "IP Address"
                value: page.info.ipv4Address || ""
                onLongPressed: page.copy(value)
            }
            ListRow {
                objectName: "subnetMask"
                title: "Subnet Mask"
                value: page.info.subnetMask || ""
                onLongPressed: page.copy(value)
            }
            ListRow {
                objectName: "router"
                title: "Router"
                value: page.info.router || ""
                onLongPressed: page.copy(value)
            }
        }
        Hint { visible: page.hasAddress; mode: "header"; text: "DNS" }
        ListSection {
            visible: page.hasAddress
            ListRow { objectName: "configureDns"; title: "Configure DNS"; value: page.info.configureDns || "Automatic"; selectable: false }
            ListRow {
                objectName: "dnsServers"
                title: "Servers"
                value: page.info.dns || ""
                onLongPressed: page.copy(value)
            }
        }
        Hint {
            visible: !page.hasAddress
            mode: "plain"
            text: page.net.known ? "Addresses are shown while the phone is connected to this network." : "This phone has not joined this network."
        }
    }

    // Clipboard without QtQuick.Controls: an invisible text field copies its selection.
    TextEdit { id: clip; visible: false }
    Rectangle {
        id: copied
        objectName: "copiedToast"
        property bool shown: false
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - KitTheme.safeBottom - height - KitTheme.spacing.xl
        width: copiedText.implicitWidth + 2 * KitTheme.spacing.l
        height: 36
        radius: height / 2
        color: KitTheme.chromeFill
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        KitText { id: copiedText; anchors.centerIn: parent; text: "Copied"; font: KitTheme.subheadline }
        Timer { id: copiedTimer; interval: 1500; onTriggered: copied.shown = false }
    }

    Alert {
        id: confirm
        objectName: "forgetConfirm"
        anchors.fill: parent
        title: "Forget Wi-Fi Network “" + page.ssid + "”?"
        message: "The phone will no longer join this network on its own."
        actions: [{ text: "Cancel" }, { text: "Forget", destructive: true }]
        onTriggered: (i) => {
            if (i !== 1)
                return
            WifiService.forget(page.ssid)
            KitHaptics.notification(KitHaptics.Success)
            page.stack.pop()
        }
    }
}
