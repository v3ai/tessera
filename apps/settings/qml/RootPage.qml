import QtQuick
import Tessera.Kit
import "Catalog.js" as Catalog

Page {
    id: page
    objectName: "rootPage"
    title: "Settings"

    property string query: ""
    readonly property var results: Catalog.search(query)
    readonly property bool searching: query.trim() !== ""

    // Opens a panel by its tessera-settings:// name; false for unknown names.
    function open(panel) {
        const e = Catalog.find(panel)
        if (!e || !stack)
            return false
        if (stack.depth > 1)
            stack.popToRoot()
        query = ""
        // Pages that live below General open with General in the back stack.
        for (let i = 0; i < Catalog.general.length; ++i)
            if (Catalog.general[i].id === e.id) {
                stack.push(Qt.resolvedUrl("GeneralPage.qml"))
                break
            }
        stack.push(Qt.resolvedUrl(e.page))
        return true
    }

    function onOff(v) { return v ? "On" : "Off" }

    Connections {
        target: DeepLink
        function onPanelRequested(panel) { page.open(panel) }
    }
    Component.onCompleted: if (DeepLink.startPanel !== "") Qt.callLater(() => page.open(DeepLink.startPanel))

    InsetGroupedList {
        id: list
        anchors.fill: parent

        Item {
            width: parent.width
            height: 52
            SearchField {
                objectName: "searchField"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                height: 36
                text: page.query
                placeholder: "Search"
                onTextEdited: (t) => page.query = t
                onCancelled: page.query = ""
            }
        }

        ListSection {
            visible: page.searching
            Repeater {
                model: page.results
                delegate: SRow {
                    required property var modelData
                    objectName: "result-" + modelData.title
                    glyph: modelData.glyph
                    tint: KitTheme[modelData.tint]
                    title: modelData.title
                    subtitle: modelData.parent
                    chevron: true
                    onClicked: page.open(modelData.panel)
                }
            }
        }
        EmptyState {
            visible: page.searching && page.results.length === 0
            width: parent.width
            height: 260
            iconName: "search"
            title: "No Results"
            message: "Nothing in Settings matches “" + page.query + "”."
        }

        ListSection {
            visible: !page.searching
            SRow {
                objectName: "row-wifi"
                glyph: "wifi"; tint: KitTheme.blue
                title: "Wi-Fi"
                value: !WifiService.available ? "" : (WifiService.enabled ? (WifiService.connectedSsid !== "" ? WifiService.connectedSsid : "Not Connected") : "Off")
                chevron: true
                onClicked: page.open("wifi")
            }
            SRow {
                objectName: "row-bluetooth"
                glyph: "bluetooth"; tint: KitTheme.blue
                title: "Bluetooth"
                value: !BluetoothService.available ? "" : page.onOff(BluetoothService.enabled)
                chevron: true
                onClicked: page.open("bluetooth")
            }
            SRow {
                objectName: "row-mobile"
                glyph: "mobile"; tint: KitTheme.green
                title: "Mobile Data"
                value: !MobileService.available ? "" : (MobileService.dataEnabled ? MobileService.operatorName : "Off")
                chevron: true
                onClicked: page.open("mobile")
            }
        }
        ListSection {
            visible: !page.searching
            SRow {
                objectName: "row-notifications"
                glyph: "bell"; tint: KitTheme.red
                title: "Notifications"
                chevron: true
                onClicked: page.open("notifications")
            }
            SRow {
                objectName: "row-sound"
                glyph: "sound"; tint: KitTheme.pink
                title: "Sounds & Haptics"
                chevron: true
                onClicked: page.open("sound")
            }
            SRow {
                objectName: "row-focus"
                glyph: "moon"; tint: KitTheme.indigo
                title: "Focus"
                value: PrefsStore.shellBool("doNotDisturb", false, PrefsStore.revision) ? "On" : ""
                chevron: true
                onClicked: page.open("focus")
            }
        }
        ListSection {
            visible: !page.searching
            SRow {
                objectName: "row-general"
                glyph: "general"; tint: KitTheme.gray
                title: "General"
                chevron: true
                onClicked: page.open("general")
            }
            SRow {
                objectName: "row-display"
                glyph: "display"; tint: KitTheme.blue
                title: "Display & Brightness"
                chevron: true
                onClicked: page.open("display")
            }
            SRow {
                objectName: "row-wallpaper"
                glyph: "wallpaper"; tint: KitTheme.teal
                title: "Wallpaper"
                chevron: true
                onClicked: page.open("wallpaper")
            }
            SRow {
                objectName: "row-home"
                glyph: "home"; tint: KitTheme.indigo
                title: "Home Screen"
                chevron: true
                onClicked: page.open("home")
            }
            SRow {
                objectName: "row-accessibility"
                glyph: "accessibility"; tint: KitTheme.blue
                title: "Accessibility"
                chevron: true
                onClicked: page.open("accessibility")
            }
        }
        ListSection {
            visible: !page.searching
            SRow {
                objectName: "row-passcode"
                glyph: "lock"; tint: KitTheme.green
                title: "Passcode"
                value: PasscodeStore.isSet ? "On" : "Off"
                chevron: true
                onClicked: page.open("passcode")
            }
            SRow {
                objectName: "row-battery"
                glyph: "battery"; tint: KitTheme.green
                title: "Battery"
                value: SystemInfo.batteryPresent ? SystemInfo.batteryLevel + "%" : ""
                chevron: true
                onClicked: page.open("battery")
            }
        }
    }
}
