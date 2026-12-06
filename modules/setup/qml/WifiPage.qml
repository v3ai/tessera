// WifiPage — pick a Wi-Fi network (Network service), password sheet for secured ones.
import QtQuick
import Tessera.Core
import Tessera.Services

SetupPage {
    id: page
    objectName: "page_wifi"
    title: qsTr("Wi-Fi")
    subtitle: qsTr("Connect to a network to download updates and sign in to services.")
    primaryText: Network.wifiConnected ? qsTr("Continue") : ""
    secondaryText: Network.wifiConnected ? "" : qsTr("Set Up Later")
    primaryEnabled: !joining

    property bool joining: false
    property string errorText
    property string pendingSsid
    readonly property bool sheetOpen: sheetValue.target > 0.5
    readonly property bool sheetSettled: Math.abs(sheetValue.value - sheetValue.target) < 0.001
    readonly property alias passwordField: field

    function select(ap: var): void {
        errorText = ""
        if (ap.connected)
            return
        if (ap.secured) {
            pendingSsid = ap.ssid
            field.text = ""
            sheetValue.animateTo(1)
            // A programmatic focus change alone does not always raise the on-screen
            // keyboard (the field may already hold focus from a cancelled attempt): ask.
            field.forceActiveFocus()
            Qt.inputMethod.show()
        } else {
            join(ap.ssid, "")
        }
    }
    function join(ssid: var, password: var): void {
        if (joining)
            return
        errorText = ""
        joining = true // set first: the callback may run before connectToNetwork returns
        const started = Network.connectToNetwork(ssid, password, (ok, error) => {
            joining = false
            if (ok) {
                Haptics.notification(Haptics.Success)
                errorText = ""
                closeSheet()
            } else {
                fail(ssid, error)
            }
        })
        if (!started) {
            joining = false
            fail(ssid, "")
        }
    }
    function fail(ssid: var, reason: var): void {
        Haptics.notification(Haptics.Error)
        errorText = qsTr("Unable to join \"%1\". Check the password and try again.").arg(ssid)
        shake.snapTo(12)
        shake.animateTo(0)
    }
    function closeSheet(): void {
        field.focus = false
        field.text = ""
        sheetValue.animateTo(0)
    }
    onCurrentChanged: if (current && Network.wifiEnabled) Network.scan()
    onPrimaryClicked: assistant.next()
    onSecondaryClicked: assistant.next()

    SpringValue { id: sheetValue; preset: Motion.standard }
    SpringValue { id: shake; preset: Motion.bouncy }

    Flickable {
        id: flick
        objectName: "wifiList"
        anchors.fill: parent // the page's content area
        contentWidth: width
        contentHeight: column.height + Theme.spacing.l
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: !page.sheetOpen
        // Rows use pointer handlers, which also see presses that a modal sheet above them
        // accepts (a tap on Cancel would select the row underneath): off while the sheet shows.
        enabled: sheetValue.value < 0.01

        Column {
            id: column
            x: Theme.margin + Theme.spacing.s
            width: flick.width - x * 2
            spacing: Theme.spacing.xl

            SetupGroup {
                width: parent.width
                SetupRow {
                    objectName: "wifiToggle"
                    text: qsTr("Wi-Fi")
                    interactive: false
                    last: true
                    SetupSwitch {
                        accessibleName: qsTr("Wi-Fi")
                        checked: Network.wifiEnabled
                        onToggled: (on) => {
                            Network.wifiEnabled = on
                            if (on)
                                Network.scan()
                        }
                    }
                }
            }
            SetupGroup {
                id: networks
                header: qsTr("Choose a Network")
                width: parent.width
                visible: Network.wifiEnabled
                Repeater {
                    model: Network.wifiEnabled ? Network.accessPointModel : null
                    SetupRow {
                        required property string ssid
                        required strength
                        required property bool secured
                        required property bool connected
                        required property bool connecting
                        required property int index
                        objectName: "ap_" + ssid
                        text: ssid
                        checked: connected
                        showLock: secured
                        last: index === Network.accessPointModel.count - 1
                        onClicked: page.select({ ssid: ssid, secured: secured, connected: connected })
                    }
                }
                SetupRow {
                    visible: Network.accessPointModel.count === 0
                    height: visible ? 52 : 0
                    objectName: "wifiEmpty"
                    text: qsTr("Searching for networks…")
                    interactive: false
                    last: true
                }
            }
            // Open networks join without the sheet: their progress and errors show here.
            ShellText {
                objectName: "wifiStatus"
                visible: !page.sheetOpen && (page.joining || page.errorText.length > 0)
                width: parent.width
                text: page.errorText.length > 0 ? page.errorText : qsTr("Joining…")
                font: Theme.footnote
                color: page.errorText.length > 0 ? Theme.red : Theme.secondaryLabel
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                horizontalAlignment: Text.AlignHCenter
            }
            ShellText {
                visible: !Network.wifiEnabled
                width: parent.width
                text: qsTr("Turn on Wi-Fi to see networks in range. You can also set this up later in Settings.")
                font: Theme.footnote
                color: Theme.secondaryLabel
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    // Password sheet. Pinned to the top so the on-screen keyboard never covers it.
    Item {
        id: sheet
        objectName: "passwordSheet"
        parent: page
        z: 10
        anchors.fill: parent
        visible: sheetValue.value > 0.01
        opacity: Math.min(1, sheetValue.value)

        Rectangle {
            anchors.fill: parent
            color: Theme.dimmer
            // Modal: nothing below (Back, Continue, rows) is reachable. A stray tap next to
            // the card or the keyboard does not throw away a half-typed password: Cancel closes.
            MouseArea {
                objectName: "sheetDimmer"
                anchors.fill: parent
                enabled: page.sheetOpen
            }
        }
        Rectangle {
            id: card
            x: Theme.margin
            width: parent.width - Theme.margin * 2
            y: Theme.safeArea.top + 150 - (1 - sheetValue.value) * 60
            height: cardColumn.height + Theme.spacing.xl * 2
            radius: Theme.radius.xlarge - 8
            color: Theme.dark ? Theme.tertiaryBackground : Theme.background
            border.width: 0.5
            border.color: Theme.separator

            // Taps on the card's own background (around the title, the field, the buttons)
            // stop here instead of reaching the dimmer below.
            MouseArea {
                anchors.fill: parent
                enabled: page.sheetOpen
            }

            Column {
                id: cardColumn
                x: Theme.spacing.xl
                y: Theme.spacing.xl
                width: parent.width - Theme.spacing.xl * 2
                spacing: Theme.spacing.m
                ShellText {
                    width: parent.width
                    text: qsTr("Enter the password for \"%1\"").arg(page.pendingSsid)
                    font: Theme.headline
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                }
                Rectangle {
                    width: parent.width
                    height: 46
                    radius: Theme.radius.medium
                    color: Theme.secondaryBackground
                    x: shake.value
                    // The input fills the whole rounded box, so a tap anywhere in it focuses the
                    // field and brings the keyboard up (TextInput does both on press).
                    TextInput {
                        id: field
                        objectName: "passwordField"
                        anchors.left: parent.left
                        anchors.right: reveal.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: Theme.spacing.m
                        verticalAlignment: TextInput.AlignVCenter
                        font: Theme.body
                        color: Theme.label
                        selectionColor: Theme.accent
                        echoMode: reveal.shown ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "•"
                        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                        clip: true
                        onTextChanged: page.errorText = ""
                        Keys.onReturnPressed: if (joinButton.enabled) page.join(page.pendingSsid, text)
                        Keys.onEnterPressed: if (joinButton.enabled) page.join(page.pendingSsid, text)
                        ShellText {
                            visible: field.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Password")
                            color: Theme.tertiaryLabel
                        }
                    }
                    Item {
                        id: reveal
                        objectName: "showPassword"
                        property bool shown: false
                        anchors.right: parent.right
                        width: 64
                        height: parent.height
                        ShellText {
                            anchors.centerIn: parent
                            text: reveal.shown ? qsTr("Hide") : qsTr("Show")
                            font: Theme.subheadline
                            color: Theme.accent
                        }
                        TapHandler { onTapped: reveal.shown = !reveal.shown }
                    }
                }
                ShellText {
                    visible: page.errorText.length > 0
                    width: parent.width
                    text: page.errorText
                    font: Theme.footnote
                    color: Theme.red
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                }
                Row {
                    spacing: Theme.spacing.m
                    width: parent.width
                    SetupButton {
                        objectName: "cancel"
                        width: (parent.width - parent.spacing) / 2
                        prominent: false
                        text: qsTr("Cancel")
                        onClicked: page.closeSheet()
                    }
                    SetupButton {
                        id: joinButton
                        objectName: "join"
                        width: (parent.width - parent.spacing) / 2
                        text: page.joining ? qsTr("Joining…") : qsTr("Join")
                        enabled: field.text.length >= 8 && !page.joining
                        onClicked: page.join(page.pendingSsid, field.text)
                    }
                }
            }
        }
    }
}
