import QtQuick
import Tessera.Kit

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
        passField.text = ""              // typing replaced the field's binding: clear it directly
        password.message = message
        sheet.present("medium")
        Qt.callLater(() => passField.focusField())
    }
    // "Other...": a network that does not broadcast its name.
    function askHidden() {
        hidden.name = ""
        hidden.password = ""
        hidden.message = ""
        hiddenName.text = ""
        hiddenPass.text = ""
        hidden.present("large")
        Qt.callLater(() => hiddenName.focusField())
    }
    readonly property bool hiddenReady: hidden.name.trim() !== "" && (hidden.password === "" || hidden.password.length >= 8)
                                        && WifiService.joining === ""
    function joinHidden() {
        if (hiddenReady)
            WifiService.joinHidden(hidden.name.trim(), hidden.password)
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
                hidden.dismiss()
            } else if (error === "Incorrect password" && page.targetInfo.secured !== false) {
                // The saved (or typed) secret is wrong: go straight back to the password sheet.
                KitHaptics.notification(KitHaptics.Error)
                page.errorText = error
                if (hidden.presented) {
                    hidden.message = "Incorrect password. Try again."
                    hidden.password = ""
                    hiddenPass.text = ""
                } else {
                    page.askPassword(page.targetInfo.ssid === ssid ? page.targetInfo : { ssid: ssid, secured: true }, "Incorrect password. Try again.")
                }
                wrongPassword.title = "Incorrect password for “" + ssid + "”"
                wrongPassword.present()
            } else {
                KitHaptics.notification(KitHaptics.Error)
                page.errorText = error
                failure.title = "Unable to join “" + ssid + "”"
                failure.message = error
                failure.present()
            }
        }
    }

    function askToJoinText(mode) {
        if (mode === "ask")
            return "Known networks are joined automatically. If none is around, you are asked before joining a new one."
        if (mode === "off")
            return "Known networks are joined automatically. If none is around, pick a network here."
        return "Known networks are joined automatically. If none is around, you are told about networks you can join."
    }

    // Rows reorder only when a scan finishes and never under a finger: the lists are snapshots taken
    // when the service changes while nothing is pressed.
    readonly property var current: WifiService.networks.filter((n) => n.connected)
    readonly property var mine: WifiService.networks.filter((n) => n.known && !n.connected)
    readonly property var others: WifiService.networks.filter((n) => !n.known && !n.connected)
        .sort((a, b) => b.strength - a.strength || a.ssid.localeCompare(b.ssid))

    function showInfo(net) {
        page.stack.push(Qt.resolvedUrl("WifiNetworkPage.qml"), { ssid: net.ssid })
    }
    function openMenu(net, row, x, y) {
        page.targetInfo = net
        page.target = net.ssid
        page.curRows = page.menuRows(net)
        menu.popupFrom(row, x, y, page.curRows)
    }

    trailing: NavButton {
        objectName: "wifiEdit"
        text: "Edit"
        visible: WifiService.known.length > 0
        onClicked: page.stack.push(Qt.resolvedUrl("KnownNetworksPage.qml"))
    }

    // Scan every 10 s while the page is on screen (and on pull-to-refresh).
    Timer {
        interval: 10000
        repeat: true
        running: WifiService.enabled && page.visible && Qt.application.state === Qt.ApplicationActive
        triggeredOnStart: true
        onTriggered: WifiService.scan()
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "wifiToggle"
                title: "Wi-Fi"
                showSwitch: true
                checked: WifiService.enabled
                enabled: WifiService.available
                onToggled: (on) => { WifiService.enabled = on; KitHaptics.selection() }
            }
            Repeater {
                model: WifiService.enabled ? page.current : []
                delegate: NetworkRow {
                    required property var modelData
                    net: modelData
                    onTapped: page.select(modelData)
                    onInfo: page.showInfo(modelData)
                    onMenuRequested: (row, x, y) => page.openMenu(modelData, row, x, y)
                    onTriggered: (name) => { WifiService.forget(modelData.ssid); KitHaptics.notification(KitHaptics.Warning) }
                }
            }
        }
        Hint {
            objectName: "wifiOffHint"
            mode: "footer"
            text: !WifiService.available ? "Wi-Fi is not available on this device." : (WifiService.enabled ? "" : "Turn on Wi-Fi to join a network.")
        }

        Hint { visible: WifiService.enabled && page.mine.length > 0; mode: "header"; text: "My Networks" }
        ListSection {
            objectName: "myNetworks"
            visible: WifiService.enabled && page.mine.length > 0
            Repeater {
                model: WifiService.enabled ? page.mine : []
                delegate: NetworkRow {
                    required property var modelData
                    net: modelData
                    onTapped: page.select(modelData)
                    onInfo: page.showInfo(modelData)
                    onMenuRequested: (row, x, y) => page.openMenu(modelData, row, x, y)
                    onTriggered: (name) => { WifiService.forget(modelData.ssid); KitHaptics.notification(KitHaptics.Warning) }
                }
            }
        }

        // NETWORKS header with a spinner while a scan runs.
        Item {
            objectName: "networksHeader"
            visible: WifiService.enabled
            width: parent.width
            height: visible ? 34 : 0
            Row {
                x: KitTheme.margin + KitTheme.spacing.l
                anchors.bottom: parent.bottom
                anchors.bottomMargin: KitTheme.spacing.s - 2
                spacing: KitTheme.spacing.s
                KitText {
                    text: "Networks"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.footnote.pixelSize
                    font.capitalization: Font.AllUppercase
                    color: KitTheme.secondaryLabel
                }
                Spinner {
                    objectName: "scanSpinner"
                    visible: WifiService.scanning
                    size: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
        ListSection {
            id: netSection
            objectName: "otherNetworks"
            visible: WifiService.enabled
            Repeater {
                model: WifiService.enabled ? page.others : []
                delegate: NetworkRow {
                    required property var modelData
                    net: modelData
                    onTapped: page.select(modelData)
                    onInfo: page.showInfo(modelData)
                    onMenuRequested: (row, x, y) => page.openMenu(modelData, row, x, y)
                }
            }
            ListRow {
                visible: page.others.length === 0 && WifiService.scanning
                selectable: false
                title: "Searching…"
            }
            ButtonRow {
                objectName: "otherRow"
                text: "Other…"
                onClicked: page.askHidden()
            }
        }

        ListSection {
            visible: WifiService.enabled
            MenuRow {
                objectName: "askToJoinRow"
                title: "Ask to Join Networks"
                choices: [{ value: "ask", text: "Ask" }, { value: "notify", text: "Notify" }, { value: "off", text: "Off" }]
                current: PrefsStore.value("wifi.askToJoin", "notify", PrefsStore.revision)
                onPicked: (v) => PrefsStore.setValue("wifi.askToJoin", v)
            }
        }
        Hint {
            visible: WifiService.enabled
            mode: "footer"
            text: page.askToJoinText(PrefsStore.value("wifi.askToJoin", "notify", PrefsStore.revision))
        }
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
        title: "Enter the password for “" + page.target + "”"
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
    Alert {
        id: wrongPassword
        objectName: "wrongPassword"
        anchors.fill: parent
        actions: [{ text: "OK", bold: true }]
        onTriggered: (i) => Qt.callLater(() => hidden.presented ? hiddenPass.focusField() : passField.focusField())
    }

    Sheet {
        id: hidden
        objectName: "hiddenSheet"
        anchors.fill: parent
        title: "Other Network"
        detents: ["large"]
        property string name: ""
        property string password: ""
        property string message: ""
        leading: NavButton { objectName: "hiddenCancel"; text: "Cancel"; onClicked: hidden.dismiss() }
        trailing: NavButton {
            objectName: "hiddenJoin"
            text: "Join"
            bold: true
            enabled: page.hiddenReady
            onClicked: page.joinHidden()
        }
        InsetGroupedList {
            anchors.fill: parent
            Hint { text: "Enter the name of a network that does not show up in the list." }
            Hint { objectName: "hiddenError"; visible: hidden.message !== ""; text: hidden.message; color: KitTheme.red }
            ListSection {
                FieldRow {
                    id: hiddenName
                    objectName: "hiddenName"
                    label: "Name"
                    placeholder: "Network Name"
                    text: hidden.name
                    onTextEdited: (t) => hidden.name = t
                    onAccepted: hiddenPass.focusField()
                }
                FieldRow {
                    id: hiddenPass
                    objectName: "hiddenPassword"
                    label: "Password"
                    placeholder: "None for an open network"
                    password: true
                    text: hidden.password
                    onTextEdited: (t) => hidden.password = t
                    onAccepted: page.joinHidden()
                }
            }
            Hint { text: "Secured networks use WPA2 or WPA3 Personal; their password has at least 8 characters." }
        }
    }

    QtObject {
        id: password
        property string text: ""
        property string message: ""
    }
}
