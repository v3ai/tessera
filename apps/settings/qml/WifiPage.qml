import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Page {
    id: page
    objectName: "wifiPage"
    title: "Wi-Fi"

    property string target: ""          // network the sheet / menu is about
    property var targetInfo: ({})
    property string errorText: ""
    property var curRows: []

    function askPassword(net, message) {
        page.target = net.ssid
        page.targetInfo = net
        password.text = ""
        password.message = message
        sheet.present("medium")
        Qt.callLater(() => passField.focusField())
    }
    function select(net) {
        page.target = net.ssid
        page.targetInfo = net
        if (net.connected) {
            actions.title = net.ssid
            actions.present()
        } else if (net.secured && !net.known) {
            page.askPassword(net, "")
        } else {
            WifiService.join(net.ssid)
        }
    }

    Connections {
        target: WifiService
        function onJoinFinished(ssid, ok, error) {
            if (ok) {
                KitHaptics.notification(KitHaptics.Success)
                sheet.dismiss()
            } else if (error === "Incorrect password" && page.targetInfo.secured !== false) {
                // The saved (or typed) secret is wrong: go straight back to the password sheet.
                KitHaptics.notification(KitHaptics.Error)
                page.errorText = error
                page.askPassword(page.targetInfo.ssid === ssid ? page.targetInfo : { ssid: ssid, secured: true }, "Incorrect password. Try again.")
            } else {
                KitHaptics.notification(KitHaptics.Error)
                page.errorText = error
                failure.title = "Unable to join “" + ssid + "”"
                failure.message = error
                failure.present()
            }
        }
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent

        ListSection {
            footer: WifiService.available ? "" : "Wi-Fi is not available on this device."
            ListRow {
                objectName: "wifiToggle"
                title: "Wi-Fi"
                showSwitch: true
                checked: WifiService.enabled
                enabled: WifiService.available
                onToggled: (on) => { WifiService.enabled = on; KitHaptics.selection() }
            }
        }

        Hint { visible: WifiService.enabled; mode: "header"; text: "Networks" }
        ListSection {
            id: netSection
            visible: WifiService.enabled
            Repeater {
                model: WifiService.networks
                delegate: SwipeActions {
                    id: swipe
                    required property var modelData
                    objectName: "net-" + modelData.ssid
                    actions: modelData.known ? [{ name: "forget", text: "Forget", color: KitTheme.red }] : []
                    onTriggered: (name) => { WifiService.forget(modelData.ssid); KitHaptics.notification(KitHaptics.Warning) }
                    ListRow {
                        id: netRow
                        title: swipe.modelData.ssid
                        subtitle: WifiService.joining === swipe.modelData.ssid ? "Connecting…" : ""
                        checkmark: swipe.modelData.connected
                        onClicked: page.select(swipe.modelData)
                        onLongPressed: (x, y) => { page.targetInfo = swipe.modelData; page.target = swipe.modelData.ssid; page.curRows = page.menuRows(swipe.modelData); menu.popupFrom(netRow, x, y, page.curRows) }
                        Row {
                            spacing: KitTheme.spacing.s
                            KitIcon { visible: swipe.modelData.secured; anchors.verticalCenter: parent.verticalCenter; path: Glyphs.path("lock"); size: 15; color: KitTheme.secondaryLabel }
                            KitIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                path: Glyphs.path("wifi")
                                size: 20
                                color: KitTheme.secondaryLabel
                                opacity: 0.4 + 0.6 * swipe.modelData.strength / 100
                            }
                            Spinner { visible: WifiService.joining === swipe.modelData.ssid; anchors.verticalCenter: parent.verticalCenter; size: 18 }
                        }
                    }
                }
            }
            ListRow {
                visible: WifiService.networks.length === 0
                selectable: false
                title: WifiService.scanning ? "Searching…" : "No networks found"
                Spinner { visible: WifiService.scanning; size: 18 }
            }
        }

        Hint { visible: WifiService.enabled && WifiService.knownNetworks.length > 0; mode: "header"; text: "Known networks" }
        ListSection {
            visible: WifiService.enabled && WifiService.knownNetworks.length > 0
            Repeater {
                model: WifiService.knownNetworks
                delegate: SwipeActions {
                    id: kn
                    required property var modelData
                    objectName: "known-" + modelData.ssid
                    actions: [{ name: "forget", text: "Forget", color: KitTheme.red }]
                    onTriggered: (name) => WifiService.forget(modelData.ssid)
                    ListRow { title: kn.modelData.ssid; selectable: false }
                }
            }
        }
        Hint { visible: WifiService.enabled; mode: "footer"; text: "Pull down to scan again. Swipe a saved network to forget it." }
    }

    PullToRefresh {
        id: ptr
        objectName: "wifiRefresh"
        flickable: list
        refreshing: WifiService.scanning
        onRefresh: WifiService.scan()
    }

    function menuRows(net) {
        const rows = []
        if (net.connected)
            rows.push({ text: "Disconnect", icon: "xmark" })
        if (net.known)
            rows.push({ text: "Forget Network", icon: "trash", destructive: true })
        if (!net.connected && !net.known)
            rows.push({ text: "Join", icon: "wifi" })
        return rows
    }

    ContextMenu {
        id: menu
        objectName: "wifiMenu"
        anchors.fill: parent
        items: []
        onTriggered: (i) => {
            const t = page.curRows[i].text
            if (t === "Disconnect") WifiService.disconnectFromNetwork()
            else if (t === "Forget Network") WifiService.forget(page.target)
            else page.select(page.targetInfo)
        }
    }

    ActionSheet {
        id: actions
        objectName: "wifiActions"
        anchors.fill: parent
        actions: [{ text: "Disconnect" }, { text: "Forget This Network", destructive: true }]
        onTriggered: (i) => { if (i === 0) WifiService.disconnectFromNetwork(); else WifiService.forget(page.target) }
    }

    Alert {
        id: failure
        objectName: "wifiFailure"
        anchors.fill: parent
        actions: [{ text: "OK", bold: true }]
    }

    Sheet {
        id: sheet
        objectName: "passwordSheet"
        anchors.fill: parent
        title: "Enter Password"
        detents: ["medium"]
        leading: NavButton { objectName: "sheetCancel"; text: "Cancel"; onClicked: sheet.dismiss() }
        trailing: NavButton {
            objectName: "sheetJoin"
            text: "Join"
            bold: true
            enabled: password.text.length >= 8 && WifiService.joining === ""
            onClicked: WifiService.join(page.target, password.text)
        }
        InsetGroupedList {
            anchors.fill: parent
            Hint { text: page.target; font.weight: Font.DemiBold }
            Hint { objectName: "passwordError"; visible: password.message !== ""; text: password.message; color: KitTheme.red }
            ListSection {
                FieldRow {
                    id: passField
                    objectName: "passwordField"
                    label: "Password"
                    placeholder: "Required"
                    password: true
                    text: password.text
                    onTextEdited: (t) => password.text = t
                    onAccepted: if (password.text.length >= 8 && WifiService.joining === "") WifiService.join(page.target, password.text)
                }
            }
        }
    }
    QtObject {
        id: password
        property string text: ""
        property string message: ""
    }
}
