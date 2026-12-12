import QtQuick
import Tessera.Kit
import "Catalog.js" as Catalog

Page {
    id: page
    objectName: "rootPage"
    title: "Settings"

    property string query: ""
    property bool searchFocused: false
    readonly property var results: Catalog.search(query)
    readonly property var panelResults: results.filter((r) => r.kind === "panel")
    readonly property var settingResults: results.filter((r) => r.kind === "setting")
    readonly property bool searching: query.trim() !== ""
    // The search view replaces the list while the field has focus or holds text.
    readonly property bool searchView: searching || searchFocused
    readonly property var suggestions: Catalog.suggestions.map((id) => Catalog.entryFor(id))
    // Leaving search puts the list back where it was.
    property real _listY: 0
    onSearchViewChanged: {
        if (searchView)
            _listY = list.contentY
        else
            Qt.callLater(() => list.contentY = Math.min(_listY, Math.max(list.originY - list.topMargin, list.contentHeight + list.originY - list.height)))
    }

    // ---------------------------------------------------------------- navigation

    // Opens a panel by its tessera-settings:// name; false for unknown names. `row` names a row on
    // that page to scroll to and pulse (search results).
    function open(panel, row) {
        if (panel === "root" || panel === "airplane") {
            if (stack && stack.depth > 1)
                stack.popToRoot()
            endSearch()
            if (row)
                highlight(page, row)
            return true
        }
        const e = Catalog.find(panel)
        if (!e || !stack)
            return false
        if (stack.depth > 1)
            stack.popToRoot()
        endSearch()
        // Pages that live below General open with General in the back stack, nested ones below theirs.
        if (Catalog.isGeneral(e.id))
            stack.push(Qt.resolvedUrl("GeneralPage.qml"))
        else if (e.under)
            for (const above of [].concat(e.under))
                stack.push(Qt.resolvedUrl(Catalog.find(above).page))
        const target = stack.push(Qt.resolvedUrl(e.page))
        if (row && target)
            highlight(target, row)
        return true
    }
    function openResult(entry) {
        SearchHistory.add(entry)
        open(entry.panel, entry.row)
    }
    // Focuses the search field: the recents and suggestions view.
    function startSearch() {
        searchFocused = true
        field.forceActiveFocus()
    }
    function endSearch() {
        query = ""
        searchFocused = false
        list.forceActiveFocus()
    }

    // ---------------------------------------------------------------- target-row highlight

    function findNamed(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        const kids = item.children
        for (let i = 0; i < kids.length; ++i) {
            const hit = findNamed(kids[i], name)
            if (hit)
                return hit
        }
        if (item.contentItem && item.contentItem !== item && kids.indexOf(item.contentItem) < 0)
            return findNamed(item.contentItem, name)
        return null
    }
    // After the push settles: scroll the row into the upper third, then pulse it twice.
    function highlight(target, rowName) {
        pending.target = target
        pending.row = rowName
        pending.restart()
    }
    Timer {
        id: pending
        property Item target
        property string row
        interval: 16
        repeat: true
        onTriggered: {
            if (!target || (page.stack && page.stack.busy))
                return
            stop()
            const row = page.findNamed(target, pending.row)
            if (!row)
                return
            const f = target.flickable
            if (f) {
                const y = row.mapToItem(f.contentItem, 0, 0).y
                const max = Math.max(f.originY - f.topMargin, f.contentHeight + f.originY + f.bottomMargin - f.height)
                f.contentY = Math.max(f.originY - f.topMargin, Math.min(max, y - (f.height - f.topMargin) / 3 - f.topMargin))
            }
            highlightComponent.createObject(row)
        }
    }
    Component { id: highlightComponent; RowHighlight {} }

    // ---------------------------------------------------------------- airplane mode

    readonly property bool airplane: PrefsStore.shellBool("airplaneMode", false, PrefsStore.revision)
    // On: remember which radios were on (airplane.restore) and turn them off. Off: turn those back on.
    // Wi-Fi or Bluetooth switched on by hand meanwhile stay on; Airplane Mode stays on until switched off.
    function setAirplane(on) {
        if (on === airplane)
            return
        if (on) {
            const restore = []
            if (WifiService.available && WifiService.enabled) restore.push("wifi")
            if (BluetoothService.available && BluetoothService.enabled) restore.push("bluetooth")
            if (MobileService.available && MobileService.radioEnabled) restore.push("modem")
            PrefsStore.setValue("airplane.restore", restore.join(","))   // e.g. "wifi,modem"
            if (WifiService.available) WifiService.enabled = false
            if (BluetoothService.available) BluetoothService.enabled = false
            if (MobileService.available) MobileService.setRadioEnabled(false)
        } else {
            const restore = String(PrefsStore.value("airplane.restore", "wifi,bluetooth,modem")).split(",")
            if (restore.indexOf("wifi") >= 0 && WifiService.available) WifiService.enabled = true
            if (restore.indexOf("bluetooth") >= 0 && BluetoothService.available) BluetoothService.enabled = true
            if (restore.indexOf("modem") >= 0 && MobileService.available) MobileService.setRadioEnabled(true)
        }
        PrefsStore.setShellValue("airplaneMode", on)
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

        // Inline search field (the bottom placement waits for Kit keyboard tracking).
        Item {
            width: parent.width
            height: 52
            SearchField {
                id: field
                objectName: "searchField"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                height: 36
                text: page.query
                placeholder: "Search"
                onTextEdited: (t) => page.query = t
                onCancelled: page.endSearch()
                onActiveChanged: if (active) page.searchFocused = true
            }
        }

        // ------------------------------------------------ search view: empty query

        Item {
            objectName: "recentHeader"
            visible: page.searchView && !page.searching && SearchHistory.recents.length > 0
            width: parent.width
            height: visible ? 34 : 0
            KitText {
                id: recentLabel
                x: KitTheme.margin + KitTheme.spacing.l
                anchors.bottom: parent.bottom
                anchors.bottomMargin: KitTheme.spacing.s - 2
                text: "Recent"
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.footnote.pixelSize
                font.capitalization: Font.AllUppercase
                color: KitTheme.secondaryLabel
            }
            NavButton {
                objectName: "clearRecents"
                anchors.right: parent.right
                anchors.rightMargin: KitTheme.margin
                anchors.verticalCenter: recentLabel.verticalCenter
                text: "Clear"
                onClicked: SearchHistory.clear()
            }
        }
        ListSection {
            objectName: "recentSection"
            visible: page.searchView && !page.searching && SearchHistory.recents.length > 0
            Repeater {
                model: SearchHistory.recents
                delegate: ResultRow {
                    required property var modelData
                    objectName: "recent-" + modelData.title
                    title: modelData.title
                    subtitle: modelData.parent
                    glyph: modelData.glyph
                    tint: KitTheme[modelData.tint]
                    onClicked: page.openResult(modelData)
                }
            }
        }
        Hint { visible: page.searchView && !page.searching; mode: "header"; text: "Suggestions" }
        ListSection {
            objectName: "suggestionSection"
            visible: page.searchView && !page.searching
            Repeater {
                model: page.suggestions
                delegate: ResultRow {
                    required property var modelData
                    objectName: "suggestion-" + modelData.panel
                    title: modelData.title
                    subtitle: modelData.parent
                    glyph: modelData.glyph
                    tint: KitTheme[modelData.tint]
                    onClicked: page.openResult(modelData)
                }
            }
        }

        // ------------------------------------------------ search view: results

        ListSection {
            objectName: "panelResults"
            visible: page.searching && page.panelResults.length > 0
            Repeater {
                model: page.searching ? page.panelResults : []
                delegate: ResultRow {
                    required property var modelData
                    objectName: "result-" + modelData.title
                    title: modelData.title
                    subtitle: modelData.parent
                    query: page.query.trim()
                    glyph: modelData.glyph
                    tint: KitTheme[modelData.tint]
                    onClicked: page.openResult(modelData)
                }
            }
        }
        ListSection {
            objectName: "settingResults"
            visible: page.searching && page.settingResults.length > 0
            Repeater {
                model: page.searching ? page.settingResults : []
                delegate: ResultRow {
                    required property var modelData
                    objectName: "result-" + modelData.title
                    title: modelData.title
                    subtitle: modelData.parent
                    query: page.query.trim()
                    glyph: modelData.glyph
                    tint: KitTheme[modelData.tint]
                    onClicked: page.openResult(modelData)
                }
            }
        }
        EmptyState {
            objectName: "noResults"
            visible: page.searching && page.results.length === 0
            width: parent.width
            height: 260
            iconName: "search"
            title: "No Results for “" + page.query.trim() + "”"
            message: "Check the spelling or try a new search."
        }

        // ------------------------------------------------ the list

        ListSection {
            visible: !page.searchView
            DeviceCard { onClicked: page.open("about") }
        }
        ListSection {
            visible: !page.searchView
            SRow {
                objectName: "row-airplane"
                glyph: "airplane"; tint: KitTheme.orange
                title: "Airplane Mode"
                showSwitch: true
                checked: page.airplane
                onToggled: (on) => page.setAirplane(on)
            }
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
                // Phones without a modem (KitDevice, from the shell's probe) have nothing to set up here.
                visible: MobileService.available || KitDevice.hasModem
                glyph: "mobile"; tint: KitTheme.green
                title: "Mobile Data"
                value: !MobileService.available ? "" : (!MobileService.simPresent ? "No SIM" : (MobileService.dataEnabled && MobileService.radioEnabled ? MobileService.operatorName : "Off"))
                chevron: true
                onClicked: page.open("mobile")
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
        ListSection {
            visible: !page.searchView
            SRow {
                objectName: "row-general"
                glyph: "general"; tint: KitTheme.gray
                title: "General"
                chevron: true
                onClicked: page.open("general")
            }
            SRow {
                objectName: "row-accessibility"
                glyph: "accessibility"; tint: KitTheme.blue
                title: "Accessibility"
                chevron: true
                onClicked: page.open("accessibility")
            }
            SRow {
                objectName: "row-display"
                glyph: "display"; tint: KitTheme.blue
                title: "Display & Brightness"
                chevron: true
                onClicked: page.open("display")
            }
            SRow {
                objectName: "row-home"
                glyph: "home"; tint: KitTheme.indigo
                title: "Home Screen & App Library"
                chevron: true
                onClicked: page.open("home")
            }
            SRow {
                objectName: "row-wallpaper"
                glyph: "wallpaper"; tint: KitTheme.teal
                title: "Wallpaper"
                chevron: true
                onClicked: page.open("wallpaper")
            }
        }
        ListSection {
            visible: !page.searchView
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
            SRow {
                objectName: "row-vera"
                glyph: "vera"; tint: KitTheme.indigo
                title: "Vera"
                chevron: true
                onClicked: page.open("vera")
            }
        }
        ListSection {
            visible: !page.searchView
            SRow {
                objectName: "row-passcode"
                glyph: "lock"; tint: KitTheme.green
                title: AuthClient.faceAvailable ? "Face Unlock & Passcode" : "Passcode"
                value: AuthClient.passcodeEnabled ? "On" : "Off"
                chevron: true
                onClicked: page.open("passcode")
            }
        }
        ListSection {
            visible: !page.searchView
            SRow {
                objectName: "row-appimages"
                glyph: "package"; tint: KitTheme.green
                title: "Downloaded Apps"
                value: AppImageService.count > 0 ? String(AppImageService.count) : ""
                chevron: true
                onClicked: page.open("appimages")
            }
        }
        ListSection {
            visible: !page.searchView
            SRow {
                objectName: "row-developer"
                glyph: "developer"; tint: KitTheme.gray
                title: "Developer"
                chevron: true
                onClicked: page.open("developer")
            }
        }
    }
}
