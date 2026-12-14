import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Settings

// Behaviour tests: touches in, state out. The backends are the mock ones (TESSERA_MOCK=1) and
// PrefsStore is memory-only, so nothing here reads or writes the developer's real settings.
TestCase {
    id: tc
    name: "Settings"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { RootPage { } }
        }
    }

    function findChild(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    property var nav: null

    function start() {
        nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)               // first polish pass
        return nav
    }
    function root() { return findChild(nav, "rootPage") }
    function open(panel) {
        verify(root().open(panel))
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function sw(page, rowName) { return findChild(findChild(page, rowName), "rowSwitch") }
    function tapSwitch(page, rowName) {
        const s = sw(page, rowName)
        verify(s, rowName)
        mouseClick(s)
        wait(60)
    }
    // Vera: the root row opens the page; its switches write voice.*; Voice Replies is a nested page; search
    // finds the rows; the footer says everything stays on the phone.
    function test_veraPage() {
        start()
        verify(findChild(root(), "row-vera"))
        const p = open("vera")
        compare(p.objectName, "veraPage")
        // off until it is turned on; the other rows wait for it
        compare(PrefsStore.value("voice.enabled", false), false)
        compare(findChild(findChild(p, "assistantRow"), "rowSwitch").checked, false)
        for (const name of ["wakeWordRow", "pressPowerRow", "voiceRepliesRow", "whenLockedRow"])
            verify(!findChild(p, name).enabled, name)
        tapSwitch(p, "assistantRow")
        compare(PrefsStore.value("voice.enabled"), true)
        for (const name of ["wakeWordRow", "pressPowerRow", "voiceRepliesRow", "whenLockedRow"])
            verify(findChild(p, name).enabled, name)
        compare(PrefsStore.value("voice.wakeWord", true), true)
        compare(PrefsStore.value("voice.pressPower", true), true)
        compare(PrefsStore.value("voice.whenLocked", true), true)
        compare(findChild(findChild(p, "wakeWordRow"), "rowSwitch").checked, true)
        tapSwitch(p, "wakeWordRow")
        compare(PrefsStore.value("voice.wakeWord"), false)
        tapSwitch(p, "pressPowerRow")
        compare(PrefsStore.value("voice.pressPower"), false)
        tapSwitch(p, "whenLockedRow")
        compare(PrefsStore.value("voice.whenLocked"), false)
        tapSwitch(p, "wakeWordRow")
        tapSwitch(p, "pressPowerRow")
        tapSwitch(p, "whenLockedRow")
        compare(PrefsStore.value("voice.wakeWord"), true)
        compare(PrefsStore.value("voice.pressPower"), true)
        compare(PrefsStore.value("voice.whenLocked"), true)
        // Voice Replies: default "Not in Silent Mode", pick Never, then Always
        compare(findChild(findChild(p, "voiceRepliesRow"), "rowValue").text, "Not in Silent Mode")
        mouseClick(findChild(p, "voiceRepliesRow"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const r = nav.currentPage
        compare(r.objectName, "voiceRepliesPage")
        verify(findChild(r, "voicereplies-silent").checkmark)
        mouseClick(findChild(r, "voicereplies-never"))
        compare(PrefsStore.value("voice.speakReplies"), "never")
        verify(findChild(r, "voicereplies-never").checkmark)
        mouseClick(findChild(r, "voicereplies-always"))
        compare(PrefsStore.value("voice.speakReplies"), "always")
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(findChild(findChild(nav.currentPage, "voiceRepliesRow"), "rowValue").text, "Always")
        PrefsStore.setValue("voice.speakReplies", "silent")
        PrefsStore.setValue("voice.enabled", false)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        // search
        mouseClick(findChild(nav, "searchField"))
        tryCompare(root(), "searchView", true)
        for (const c of "hey vera")
            keyClick(c)
        tryCompare(root(), "query", "hey vera")
        const hit = root().results.find(x => x.row === "wakeWordRow")
        verify(hit)
        compare(hit.panel, "vera")
        verify(root().results.find(x => x.kind === "panel" && x.panel === "vera"))
        root().endSearch()
        // the deep link and its footer
        verify(root().open("vera"))
        tryCompare(nav, "depth", 2, 3000)
        verify(root().open("voicereplies"))
        tryCompare(nav, "depth", 3, 3000)
        nav.popToRoot()
        tryCompare(nav, "depth", 1, 3000)
    }

    function type(item, text) {
        item.forceActiveFocus()
        for (let i = 0; i < text.length; ++i)
            keyClick(text[i])
    }

    function init() {
        PasscodeStore.clear()
        PrefsStore.setShellValue("doNotDisturb", false)
        WifiService.enabled = true
        TimeService.setNtp(false)
        TimeService.setTime(new Date(Date.UTC(2026, 5, 1, 8, 30)))    // 10:30 in Amsterdam (mock start)
        TimeService.setTimezone("Europe/Amsterdam")
        TimeService.setNtp(true)
        SearchHistory.clear()
        PrefsStore.setShellValue("airplaneMode", false)
        BluetoothService.enabled = true
        MobileService.setRadioEnabled(true)
        AuthClient.mockReset({})
        PrefsStore.setValue("lock.requirePasscodeAfter", 0)
    }

    // ------------------------------------------------------------------ root and search

    function test_rootListsEveryPanelWithLiveValues() {
        start()
        for (const n of ["wifi", "bluetooth", "mobile", "notifications", "sound", "focus", "general", "display",
                         "wallpaper", "home", "accessibility", "passcode", "battery"])
            verify(findChild(nav, "row-" + n), "row-" + n)
        compare(findChild(findChild(nav, "row-wifi"), "rowValue").text, "Fernweh 5G")
        compare(findChild(findChild(nav, "row-battery"), "rowValue").text, "78%")
        compare(findChild(findChild(nav, "row-passcode"), "rowValue").text, "Off")
    }

    function test_rootStartsWithTheDeviceCardAndAirplaneMode() {
        start()
        const card = findChild(nav, "deviceCard")
        verify(card)
        compare(findChild(card, "deviceName").text, SystemInfo.deviceName)
        const air = findChild(nav, "row-airplane")
        verify(air.y > card.y || air.mapToItem(nav, 0, 0).y > card.mapToItem(nav, 0, 0).y)
        compare(findChild(findChild(nav, "row-home"), "rowTitle") ? findChild(findChild(nav, "row-home"), "rowTitle").text : "Home Screen & App Library",
                "Home Screen & App Library")
        mouseClick(card)
        tryCompare(nav, "depth", 3, 3000)                  // Settings > General > About
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "aboutPage")
    }

    function test_renameThePhoneFromAbout() {
        const saved = SystemInfo.deviceName
        start()
        const a = open("about")
        mouseClick(findChild(a, "nameRow"))
        tryCompare(nav, "depth", 4, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const r = nav.currentPage
        compare(r.objectName, "renamePage")
        const input = findChild(r, "fieldInput")
        tryVerify(() => input.activeFocus)
        input.selectAll()
        for (const c of "Rhea Phone")
            keyClick(c)
        compare(r.draft, "Rhea Phone")
        keyClick(Qt.Key_Return)
        tryCompare(nav, "depth", 3, 3000)
        compare(SystemInfo.deviceName, "Rhea Phone")
        compare(findChild(findChild(a, "nameRow"), "rowValue").text, "Rhea Phone")
        verify(!SystemInfo.setDeviceName("   "))           // empty names are refused
        SystemInfo.setDeviceName(saved)
    }

    function test_airplaneModeTurnsRadiosOffAndRestoresThem() {
        start()
        BluetoothService.enabled = false                    // only Wi-Fi and the modem are on
        tapSwitch(root(), "row-airplane")
        verify(PrefsStore.shellBool("airplaneMode"))
        compare(WifiService.enabled, false)
        compare(BluetoothService.enabled, false)
        compare(MobileService.radioEnabled, false)
        compare(findChild(findChild(nav, "row-wifi"), "rowValue").text, "Off")
        compare(findChild(findChild(nav, "row-mobile"), "rowValue").text, "Off")
        // Wi-Fi back on by hand: Airplane Mode stays on.
        WifiService.enabled = true
        verify(PrefsStore.shellBool("airplaneMode"))
        WifiService.enabled = false
        tapSwitch(root(), "row-airplane")
        verify(!PrefsStore.shellBool("airplaneMode"))
        compare(WifiService.enabled, true)
        compare(BluetoothService.enabled, false)            // was off before: stays off
        compare(MobileService.radioEnabled, true)
        // Deep link to the toggle's place.
        verify(root().open("airplane"))
        BluetoothService.enabled = true
        BluetoothService.connectDevice("AA:01")
        WifiService.join("Fernweh 5G")                      // the mock does not rejoin by itself
        tryCompare(WifiService, "connectedSsid", "Fernweh 5G", 3000)
    }

    function test_searchRecentsGroupingAndTargetHighlight() {
        start()
        const field = findChild(nav, "searchField")
        mouseClick(field)
        tryCompare(root(), "searchView", true)
        verify(findChild(nav, "suggestionSection").visible)
        verify(findChild(nav, "suggestion-wifi"))
        verify(!findChild(nav, "recentSection").visible)   // nothing opened yet
        verify(!findChild(nav, "row-wifi").visible)
        for (const c of "bri")
            keyClick(c)
        tryCompare(root(), "query", "bri")
        // Panels first, then the settings inside panels.
        compare(root().results[0].kind, "panel")
        compare(root().results[0].title, "Display & Brightness")
        const hit = findChild(findChild(nav, "settingResults"), "result-Brightness")
        verify(hit)
        compare(findChild(hit, "rowSubtitle").text, "Display & Brightness")
        compare(findChild(hit, "resultTitle").text, "<span style=\"font-weight:600\">Bri</span>ghtness")
        mouseClick(hit)
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const d = nav.currentPage
        compare(d.objectName, "displayPage")
        const row = findChild(d, "row-brightness")
        tryVerify(() => findChild(row, "highlightPulse") !== null, 3000)
        tryCompare(findChild(row, "highlightPulse"), "pulses", 2, 4000)
        // Recents remember it.
        compare(SearchHistory.recents.length, 1)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        mouseClick(findChild(nav, "searchField"))
        tryCompare(root(), "searchView", true)
        const recent = findChild(nav, "recent-Brightness")
        verify(recent)
        verify(findChild(nav, "recentSection").visible)
        wait(100)
        mouseClick(findChild(nav, "clearRecents"))
        compare(SearchHistory.recents.length, 0)
        root().endSearch()
        tryCompare(root(), "searchView", false)
        verify(findChild(nav, "row-wifi").visible)
    }

    function test_searchOpensPagesBelowOtherPanels() {
        start()
        root().query = "bold"
        wait(100)                                           // the sections lay out on the next polish
        const hit = findChild(nav, "result-Bold Text")
        verify(hit)
        compare(findChild(hit, "rowSubtitle").text, "Display & Text Size")
        mouseClick(hit)
        tryCompare(nav, "depth", 3, 3000)                  // Accessibility > Display & Text Size
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "displayTextPage")
        tryVerify(() => findChild(findChild(nav.currentPage, "boldText"), "highlightPulse") !== null, 3000)
    }

    function test_searchFiltersAndOpensTheRightPage() {
        start()
        root().query = "bright"
        wait(100)
        const hit = findChild(nav, "result-Brightness")
        verify(hit)
        verify(!findChild(nav, "result-Wi-Fi") || !findChild(nav, "result-Wi-Fi").visible)
        compare(findChild(hit, "rowSubtitle").text, "Display & Brightness")
        mouseClick(hit)
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "displayPage")
        compare(root().query, "")           // the search is cleared once a result is taken
    }

    function test_searchWithoutMatchesShowsAnEmptyState() {
        start()
        root().query = "zzzz"
        wait(100)
        compare(root().results.length, 0)
        verify(!findChild(nav, "row-wifi").visible)
        const empty = findChild(nav, "noResults")
        verify(empty.visible)
        compare(empty.title, "No Results for “zzzz”")
    }

    function test_searchRanksTitleMatchesFirst() {
        start()
        root().query = "wi"
        compare(root().results[0].title, "Wi-Fi")
        root().query = "SIM"
        compare(root().results[0].title, "SIM PIN")
        compare(root().results[1].title, "eSIM")    // inside a word: after titles with the word itself
        root().query = "esim"
        compare(root().results[0].title, "eSIM")
        compare(root().results[1].title, "Add eSIM")
        root().query = "password"
        compare(root().results[0].panel, "wifi")   // keyword match
    }

    function test_searchIgnoresPunctuationAndMatchesAliases() {
        start()
        const first = (q) => { root().query = q; return root().results.length ? root().results[0].panel : "" }
        compare(first("wifi"), "wifi")
        compare(first("wi fi"), "wifi")
        compare(first("hotspot"), "wifi")
        compare(first("bt"), "bluetooth")
        compare(first("dnd"), "focus")
        compare(first("autolock"), "display")
        // several words, any order
        compare(first("network wireless"), "wifi")
        compare(first("wifi zzzz"), "")
        root().query = ""
    }

    function test_rowTapPushesAndEdgeSwipeGoesBack() {
        start()
        mouseClick(findChild(nav, "row-wifi"))
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "wifiPage")
        // slow drag from the left edge
        mousePress(nav, 4, 400)
        for (let x = 20; x <= 300; x += 40)
            mouseMove(nav, x, 400, 90)
        mouseRelease(nav, 300, 400)
        tryCompare(nav, "depth", 1, 3000)
    }

    // ------------------------------------------------------------------ deep links

    function test_deepLinkOpensPanelsAndReplacesThePreviousOne() {
        start()
        DeepLink.request("tessera-settings://about")
        tryCompare(nav, "depth", 3, 3000)                 // Settings > General > About
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "aboutPage")
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(nav.currentPage.objectName, "generalPage")
        DeepLink.request("tessera-settings:bluetooth")
        tryCompare(nav.currentPage, "objectName", "bluetoothPage", 3000)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.depth, 2)
        DeepLink.request("tessera-settings://nonsense")   // unknown: ignored
        wait(200)
        compare(nav.currentPage.objectName, "bluetoothPage")
        // aliases
        DeepLink.request("tessera-settings://privacy")
        tryCompare(nav.currentPage, "objectName", "passcodePage", 3000)
    }

    // ------------------------------------------------------------------ Wi-Fi

    function test_wifiToggleHidesNetworks() {
        start()
        const p = open("wifi")
        verify(findChild(p, "net-Cafe Lumen"))
        tapSwitch(p, "wifiToggle")
        compare(WifiService.enabled, false)
        tryVerify(() => !findChild(p, "net-Cafe Lumen") || !findChild(p, "net-Cafe Lumen").visible)
        tapSwitch(p, "wifiToggle")
        compare(WifiService.enabled, true)
        tryVerify(() => findChild(p, "net-Cafe Lumen") && findChild(p, "net-Cafe Lumen").visible)
    }

    function test_wifiJoinSecuredNetworkWithPassword() {
        start()
        const p = open("wifi")
        const sheet = findChild(p, "passwordSheet")
        verify(!sheet.presented)
        mouseClick(findChild(p, "net-Guest Access"))
        tryVerify(() => sheet.presented)
        wait(300)
        // Join is disabled until the password has 8 characters.
        const join = findChild(p, "sheetJoin")
        compare(join.enabled, false)
        const input = findChild(findChild(p, "passwordField"), "fieldInput")
        type(input, "short")
        compare(join.enabled, false)
        type(input, "ening1")
        compare(join.enabled, true)
        mouseClick(join)
        tryCompare(WifiService, "connectedSsid", "Guest Access", 3000)
        tryVerify(() => !sheet.presented)
        wait(150)
        compare(findChild(findChild(nav, "row-wifi"), "rowValue").text, "Guest Access")
    }

    function test_wifiWrongPasswordAsksAgain() {
        start()
        const p = open("wifi")
        const sheet = findChild(p, "passwordSheet")
        const alert = findChild(p, "wifiFailure")
        mouseClick(findChild(p, "net-Mesh-7F2A"))
        tryVerify(() => sheet.presented)
        wait(300)
        const input = findChild(findChild(p, "passwordField"), "fieldInput")
        type(input, "wrong")
        type(input, "-pass")
        const join = findChild(p, "sheetJoin")
        tryVerify(() => join.enabled)
        mouseClick(join)
        tryVerify(() => WifiService.joining !== "", 1000)
        compare(join.enabled, false)                     // no second submit while the first is in flight
        tryVerify(() => WifiService.joining === "", 3000)
        verify(!alert.presented)
        const wrong = findChild(p, "wrongPassword")
        tryVerify(() => wrong.presented)
        compare(wrong.title, "Incorrect password for “Mesh-7F2A”")
        compare(input.text, "")                               // cleared for the next try
        wrong.triggered(0)
        wrong.dismiss()
        compare(findChild(p, "passwordError").text, "Incorrect password. Try again.")
        compare(WifiService.connectedSsid !== "Mesh-7F2A", true)
    }

    // A saved network whose password changed: joining it fails, the password sheet comes back, success.
    function test_wifiKnownNetworkWithStaleSecretReprompts() {
        start()
        const p = open("wifi")
        const sheet = findChild(p, "passwordSheet")
        mouseClick(findChild(p, "net-Atelier-5G"))
        tryVerify(() => sheet.presented, 3000)
        compare(findChild(p, "passwordError").text, "Incorrect password. Try again.")
        const wrong = findChild(p, "wrongPassword")
        tryVerify(() => wrong.presented)
        wrong.dismiss()
        tryVerify(() => !wrong.presented)
        wait(300)
        const input = findChild(findChild(p, "passwordField"), "fieldInput")
        type(input, "new-secret-1")
        mouseClick(findChild(p, "sheetJoin"))
        tryCompare(WifiService, "connectedSsid", "Atelier-5G", 3000)
        tryVerify(() => !sheet.presented)
    }

    function test_wifiForgetKnownNetworkBySwipeAction() {
        start()
        const p = open("wifi")
        const row = findChild(p, "net-Hexagon-2G")
        verify(row)
        row.trigger("forget")
        tryVerify(() => {
            for (const n of WifiService.networks)
                if (n.ssid === "Hexagon-2G")
                    return !n.known
            return true
        })
        compare(findChild(p, "net-Cafe Lumen").actions.length, 0)   // unknown networks have nothing to forget
        // Known but out of range networks are listed behind Edit and can be forgotten there.
        mouseClick(findChild(nav, "wifiEdit"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const k = nav.currentPage
        compare(k.objectName, "knownNetworksPage")
        const known = findChild(k, "known-Office Mesh")
        verify(known)
        known.trigger("forget")
        tryCompare(WifiService.knownNetworks, "length", 0)
    }

    // Developer > Performance Overlay writes developer.perfOverlay; the search finds it.
    function test_developerPerformanceOverlay() {
        start()
        verify(findChild(root(), "row-developer"))
        const p = open("developer")
        compare(p.objectName, "developerPage")
        compare(PrefsStore.value("developer.perfOverlay", false), false)
        tapSwitch(p, "perfOverlayRow")
        compare(PrefsStore.value("developer.perfOverlay"), true)
        tapSwitch(p, "perfOverlayRow")
        compare(PrefsStore.value("developer.perfOverlay"), false)
        PrefsStore.setValue("developer.perfOverlay", false)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        // Search finds the setting and points at its row.
        mouseClick(findChild(nav, "searchField"))
        tryCompare(root(), "searchView", true)
        for (const c of "overlay")
            keyClick(c)
        tryCompare(root(), "query", "overlay")
        const hit = root().results.find(r => r.title === "Performance Overlay")
        verify(hit)
        compare(hit.panel, "developer")
        compare(hit.row, "perfOverlayRow")
        root().endSearch()
    }

    // Developer > Show Touches writes developer.showTouches; the search finds it.
    function test_developerShowTouches() {
        start()
        const p = open("developer")
        compare(PrefsStore.value("developer.showTouches", false), false)
        tapSwitch(p, "showTouchesRow")
        compare(PrefsStore.value("developer.showTouches"), true)
        tapSwitch(p, "showTouchesRow")
        compare(PrefsStore.value("developer.showTouches"), false)
        PrefsStore.setValue("developer.showTouches", false)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        mouseClick(findChild(nav, "searchField"))
        tryCompare(root(), "searchView", true)
        for (const c of "touches")
            keyClick(c)
        tryCompare(root(), "query", "touches")
        const hit = root().results.find(r => r.title === "Show Touches")
        verify(hit)
        compare(hit.row, "showTouchesRow")
        root().endSearch()
    }

    // Home Screen > Icons: the style is stored for the shell; the color row comes with "Tinted".
    function test_iconStyle() {
        start()
        const p = open("home")
        const style = findChild(p, "iconStyleRow")
        compare(findChild(style, "menuValueText").text, "Default")
        verify(!findChild(p, "iconTintRow").visible)
        style.picked("tinted")
        compare(PrefsStore.value("homescreen.iconStyle"), "tinted")
        verify(findChild(p, "iconTintRow").visible)
        compare(findChild(style, "menuValueText").text, "Tinted")
        PrefsStore.remove("homescreen")
    }

    // Icon Pack: choosing, adding (in use at once), what goes wrong, deleting.
    function test_iconPacks() {
        IconPackService.mockReset()
        start()
        const p = open("iconpacks")
        compare(p.objectName, "iconPacksPage")
        compare(findChild(p, "iconpack-vera").checkmark, true)
        const line = findChild(p, "iconpack-line-icons")
        mouseClick(findChild(line, "packRow"))
        compare(PrefsStore.value("homescreen.iconPack"), "line-icons-1")
        compare(findChild(p, "iconpack-vera").checkmark, false)

        const field = findChild(p, "packField")
        const button = findChild(p, "packButton")
        verify(!button.enabled)
        field.text = "not a project"
        mouseClick(button)
        verify(findChild(p, "packError").visible)
        verify(!IconPackService.busy)
        field.text = "example/missing"
        mouseClick(button)
        verify(IconPackService.busy)
        compare(button.text, "Cancel Download")
        tryCompare(IconPackService, "busy", false, 3000)
        compare(IconPackService.error, "There is no such project on GitHub.")
        compare(IconPackService.current, "line-icons-1")
        field.text = "https://github.com/example/round"
        mouseClick(button)
        tryCompare(IconPackService, "currentName", "round", 3000)
        verify(!findChild(p, "packError").visible)
        compare(IconPackService.packs.length, 2)

        findChild(p, "iconpack-round").trigger("delete")
        compare(IconPackService.packs.length, 1)
        compare(IconPackService.current, "")
        compare(findChild(p, "iconpack-vera").checkmark, true)
        IconPackService.mockReset()
    }

    // Downloaded Apps: the installed AppImages with version and size; swiping one deletes it.
    function test_downloadedAppsListsAndDeletes() {
        AppImageService.mockReset()
        start()
        compare(findChild(root(), "row-appimages").value, "2")
        const p = open("appimages")
        compare(p.objectName, "appImagesPage")
        const music = findChild(p, "appimage-io.example.Music")
        verify(music)
        verify(findChild(p, "appimage-org.example.Sketch"))
        music.trigger("delete")
        compare(AppImageService.busyId, "io.example.Music")
        tryCompare(AppImageService, "count", 1, 3000)
        compare(AppImageService.busyId, "")
        verify(!findChild(p, "appimage-io.example.Music"))
        compare(findChild(root(), "row-appimages").value, "1")
        AppImageService.mockReset()
    }

    function test_wifiSectionsAndAskToJoin() {
        start()
        const p = open("wifi")
        // The current network sits in the toggle card; saved ones under My Networks; the rest below.
        verify(findChild(findChild(p, "myNetworks"), "net-Atelier-5G") || WifiService.connectedSsid === "Atelier-5G")
        verify(findChild(findChild(p, "otherNetworks"), "net-Cafe Lumen"))
        verify(!findChild(findChild(p, "otherNetworks"), "net-" + WifiService.connectedSsid))
        verify(findChild(p, "otherRow"))
        compare(findChild(findChild(p, "net-Cafe Lumen"), "signal").level, 3)       // 71 %
        compare(findChild(findChild(p, "net-Mesh-7F2A"), "signal").level, 1)        // 27 %
        WifiService.scan()
        tryVerify(() => findChild(p, "scanSpinner").visible)
        tryVerify(() => !findChild(p, "scanSpinner").visible, 3000)
        const ask = findChild(p, "askToJoinRow")
        compare(findChild(ask, "menuValueText").text, "Notify")
        findChild(ask, "choiceMenu").triggered(0)
        compare(PrefsStore.value("wifi.askToJoin"), "ask")
        PrefsStore.remove("wifi")
        tapSwitch(p, "wifiToggle")
        compare(findChild(p, "wifiOffHint").text, "Turn on Wi-Fi to join a network.")
        tapSwitch(p, "wifiToggle")
    }

    function test_wifiNetworkPageShowsAddressesAndForgets() {
        start()
        WifiService.join("Fernweh 5G")
        tryCompare(WifiService, "connectedSsid", "Fernweh 5G", 3000)
        const p = open("wifi")
        wait(100)
        mouseClick(findChild(p, "info-Fernweh 5G"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const n = nav.currentPage
        compare(n.objectName, "wifiNetworkPage")
        compare(n.title, "Fernweh 5G")
        compare(findChild(findChild(n, "ipv4Address"), "rowValue").text, "192.168.178.42")
        compare(findChild(findChild(n, "router"), "rowValue").text, "192.168.178.1")
        verify(findChild(n, "disconnectRow").visible)
        tapSwitch(n, "autoJoinRow")
        compare(WifiService.details("Fernweh 5G").autoJoin, false)
        tapSwitch(n, "autoJoinRow")
        mouseClick(findChild(n, "forgetRow"))
        const confirm = findChild(n, "forgetConfirm")
        tryVerify(() => confirm.presented)
        compare(confirm.title, "Forget Wi-Fi Network “Fernweh 5G”?")
        confirm.triggered(1)
        tryCompare(nav, "depth", 2, 3000)
        verify(!WifiService.known.some((k) => k.ssid === "Fernweh 5G"))
        // Back to the network the other tests expect.
        WifiService.join("Fernweh 5G", "fernweh-secret")
        tryCompare(WifiService, "connectedSsid", "Fernweh 5G", 3000)
    }

    function test_wifiOtherJoinsAHiddenNetwork() {
        start()
        const p = open("wifi")
        wait(100)
        mouseClick(findChild(p, "otherRow"))
        const sheet = findChild(p, "hiddenSheet")
        tryVerify(() => sheet.presented)
        wait(300)
        const join = findChild(p, "hiddenJoin")
        compare(join.enabled, false)
        type(findChild(findChild(p, "hiddenName"), "fieldInput"), "Studio Hidden")
        compare(join.enabled, true)                           // open network: no password needed
        type(findChild(findChild(p, "hiddenPassword"), "fieldInput"), "hidden")
        compare(join.enabled, false)                          // too short for WPA
        type(findChild(findChild(p, "hiddenPassword"), "fieldInput"), "-pass")
        mouseClick(join)
        tryCompare(WifiService, "connectedSsid", "Studio Hidden", 3000)
        tryVerify(() => !sheet.presented)
        WifiService.forget("Studio Hidden")
        WifiService.join("Fernweh 5G")
        tryCompare(WifiService, "connectedSsid", "Fernweh 5G", 3000)
    }

    // ------------------------------------------------------------------ Bluetooth

    function test_bluetoothListsAndPairs() {
        start()
        const p = open("bluetooth")
        verify(findChild(p, "mydev-Quiet Buds"))
        compare(findChild(findChild(p, "mydev-Quiet Buds"), "rowValue").text, "Connected")
        const other = findChild(p, "other-Desk Speaker")
        verify(other)                              // discovery starts with the page
        mouseClick(other)
        const alert = findChild(p, "pairAlert")
        tryVerify(() => alert.presented)
        compare(alert.title, "Pair with “Desk Speaker”?")
        alert.triggered(1)
        tryVerify(() => findChild(p, "mydev-Desk Speaker") !== null, 3000)
        verify(!findChild(p, "other-Desk Speaker"))
    }

    // B-S3: other devices can find the phone only while its Bluetooth settings are open.
    function test_bluetoothDiscoverableWhileThePageIsOpen() {
        start()
        compare(BluetoothService.discoverable, false)
        const p = open("bluetooth")
        compare(BluetoothService.discoverable, true)
        compare(findChild(p, "bluetoothHint").text,
                "This phone is discoverable as “Vera Phone” while Bluetooth settings are open.")
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        tryCompare(BluetoothService, "discoverable", false, 3000)
    }

    function test_bluetoothToggleOff() {
        start()
        const p = open("bluetooth")
        tapSwitch(p, "bluetoothToggle")
        compare(BluetoothService.enabled, false)
        tryVerify(() => !findChild(p, "mydev-Quiet Buds") || !findChild(p, "mydev-Quiet Buds").visible)
        tapSwitch(p, "bluetoothToggle")
        compare(BluetoothService.enabled, true)
    }

    // ------------------------------------------------------------------ Mobile data and SIM PIN

    function test_mobileDataToggleAndSimPin() {
        start()
        const p = open("mobile")
        compare(findChild(findChild(p, "operatorRow"), "rowValue").text, "Vera Mobile")
        tapSwitch(p, "dataToggle")
        compare(MobileService.dataEnabled, false)
        tapSwitch(p, "dataToggle")
        compare(MobileService.dataEnabled, true)

        const sheet = findChild(p, "pinSheet")
        tapSwitch(p, "simPinToggle")               // turn the SIM PIN on
        tryVerify(() => sheet.presented)
        wait(300)
        type(findChild(findChild(p, "pinField"), "fieldInput"), "0000")   // wrong PIN
        mouseClick(findChild(p, "pinDone"))
        tryCompare(MobileService, "pinAttemptsLeft", 2, 3000)
        compare(MobileService.pinLockEnabled, false)
        verify(sheet.presented)                    // stays open with the error
        const input = findChild(findChild(p, "pinField"), "fieldInput")
        input.text = ""
        type(input, "1234")
        mouseClick(findChild(p, "pinDone"))
        tryCompare(MobileService, "pinLockEnabled", true, 3000)
        tryVerify(() => !sheet.presented)
    }

    // ------------------------------------------------------------------ Notifications

    function test_notificationsPerAppSettingsAreStored() {
        start()
        const p = open("notifications")
        const row = findChild(p, "app-Messages")
        verify(row)
        compare(findChild(row, "rowValue").text, "Banners, Sounds")
        mouseClick(row)
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const d = nav.currentPage
        compare(d.objectName, "appNotificationsPage")
        compare(d.title, "Messages")
        tapSwitch(d, "soundsRow")
        compare(AppCatalog.prefs("org.tessera.Messages").sounds, false)
        compare(AppCatalog.prefs("org.tessera.Messages").banners, true)
        // Allow off disables the other two rows.
        tapSwitch(d, "allowRow")
        compare(AppCatalog.prefs("org.tessera.Messages").allow, false)
        compare(findChild(d, "bannersRow").enabled, false)
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(findChild(findChild(p, "app-Messages"), "rowValue").text, "Off")
        // other apps are unaffected
        compare(findChild(findChild(p, "app-Phone"), "rowValue").text, "Banners, Sounds")
        AppCatalog.setPref("org.tessera.Messages", "allow", true)
        AppCatalog.setPref("org.tessera.Messages", "sounds", true)
    }

    function test_notificationsPreviewsMenuAndAppIcons() {
        start()
        const p = open("notifications")
        const menuRow = findChild(p, "previewsRow")
        compare(findChild(menuRow, "menuValueText").text, "Always")
        mouseClick(menuRow)
        const menu = findChild(menuRow, "choiceMenu") || findChild(nav, "choiceMenu")
        tryVerify(() => menu.presented)
        menu.triggered(1)                                   // "When Unlocked"
        compare(PrefsStore.previewsMode(), "unlocked")
        compare(PrefsStore.value("notifications.previews"), "unlocked")
        compare(findChild(menuRow, "menuValueText").text, "When Unlocked")
        menu.dismiss()
        PrefsStore.setPreviewsMode("always")
        // Only apps Tessera ships are listed in mock mode.
        for (const a of AppCatalog.apps)
            verify(a.id.startsWith("org.tessera."), a.id)
        verify(!findChild(p, "app-Mail"))
    }

    // ------------------------------------------------------------------ Sounds

    function test_soundsVolumeRingtoneAndToggles() {
        start()
        const p = open("sound")
        findChild(p, "volumeRow").moved(0.35)
        tryVerify(() => Math.abs(AudioService.volume - 0.35) < 0.001)
        compare(sw(p, "keyboardClicks").checked, false)     // click sounds are off by default
        tapSwitch(p, "keyboardClicks")
        compare(PrefsStore.value("sound.keyboardClicks"), true)
        tapSwitch(p, "hapticsToggle")
        compare(PrefsStore.value("sound.haptics"), false)
        tapSwitch(p, "hapticsToggle")
        compare(PrefsStore.value("sound.haptics"), true)

        mouseClick(findChild(p, "ringtoneRow"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const r = nav.currentPage
        compare(r.objectName, "ringtonePage")
        compare(findChild(r, "tone-pulse").checkmark, true)
        mouseClick(findChild(r, "tone-orbit"))
        compare(PrefsStore.value("sound.ringtone"), "orbit")
        compare(findChild(r, "tone-orbit").checkmark, true)
        compare(findChild(r, "tone-pulse").checkmark, false)
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(findChild(findChild(p, "ringtoneRow"), "rowValue").text, "Orbit")
    }

    function test_volumeSliderFollowsTheFinger() {
        start()
        const p = open("sound")
        const slider = findChild(findChild(p, "volumeRow"), "slider")
        verify(slider)
        const y = slider.height / 2
        mousePress(slider, slider.width * 0.1, y)
        for (let i = 2; i <= 8; ++i)
            mouseMove(slider, slider.width * i / 10, y, 90)
        mouseRelease(slider, slider.width * 0.8, y)
        const v = AudioService.volume
        verify(v > 0.6 && v < 0.95, "volume " + v)
    }

    // ------------------------------------------------------------------ Focus

    function test_focusDoNotDisturbAndSchedule() {
        start()
        const p = open("focus")
        tapSwitch(p, "dndToggle")
        compare(PrefsStore.shellBool("doNotDisturb"), true)
        compare(findChild(findChild(nav, "row-focus"), "rowValue").text, "On")
        compare(findChild(p, "fromStepper").visible, false)
        tapSwitch(p, "scheduleToggle")
        tryVerify(() => findChild(p, "fromStepper").visible)
        mouseClick(findChild(findChild(p, "fromStepper"), "stepperPlus"))
        compare(PrefsStore.value("focus.fromHour"), 23)
        mouseClick(findChild(findChild(p, "toStepper"), "stepperMinus"))
        compare(PrefsStore.value("focus.toHour"), 6)
        mouseClick(findChild(findChild(p, "allowCallsSegments"), "segment2"))
        compare(PrefsStore.value("focus.allowCalls"), 2)
        tapSwitch(p, "dndToggle")
        compare(PrefsStore.shellBool("doNotDisturb"), false)
    }

    // ------------------------------------------------------------------ Display

    function test_displayCardFollowsDarkModeToggledElsewhere() {
        start()
        const p = open("display")
        mouseClick(findChild(p, "lightCard"))
        compare(findChild(p, "lightCard").selected, true)
        PrefsStore.setShellValue("darkMode", true)      // what the Control Center tile writes
        tryCompare(findChild(p, "darkCard"), "selected", true)
        compare(findChild(p, "lightCard").selected, false)
        PrefsStore.setShellValue("darkMode", false)
        tryCompare(findChild(p, "lightCard"), "selected", true)
    }

    function test_displayAppearancePreviewsSwitchTheMode() {
        start()
        const p = open("display")
        mouseClick(findChild(p, "darkCard"))
        compare(PrefsStore.shellValue("appearanceMode"), "dark")
        compare(PrefsStore.shellBool("darkMode"), true)
        compare(findChild(findChild(p, "darkCard"), "previewFrame").border.color, KitTheme.accent)
        mouseClick(findChild(p, "lightCard"))
        compare(PrefsStore.shellValue("appearanceMode"), "light")
        compare(PrefsStore.shellBool("darkMode"), false)
        tapSwitch(p, "autoAppearance")
        compare(PrefsStore.shellValue("appearanceMode"), "auto")
        tapSwitch(p, "autoAppearance")             // back to a fixed mode
        verify(PrefsStore.shellValue("appearanceMode") !== "auto")
    }

    function test_displayBrightnessAndTextSize() {
        start()
        const p = open("display")
        findChild(p, "row-brightness").moved(0.9)
        verify(Math.abs(DisplayService.brightness - 0.9) < 0.01)
        PrefsStore.setValue("display.textSize", 3)
        compare(findChild(findChild(p, "textSizeNav"), "rowValue").text, "Default")
        tapSwitch(p, "displayBoldText")                  // same key as Accessibility's Bold Text
        compare(PrefsStore.value("accessibility.boldText"), true)
        tapSwitch(p, "displayBoldText")
        mouseClick(findChild(p, "textSizeNav"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const t = nav.currentPage
        compare(t.objectName, "textSizePage")
        verify(!findChild(t, "largerText").visible)        // the accessibility sizes live in Accessibility
        const ts = findChild(t, "textSizeRow")
        compare(findChild(ts, "slider").to, 6)             // seven standard steps
        compare(findChild(t, "textPreview").font.pixelSize, 17)
        ts.moved(6)                                      // live preview, nothing written while dragging
        compare(findChild(t, "textPreview").font.pixelSize, 23)
        compare(PrefsStore.value("display.textSize"), 3)
        ts.released(6)
        compare(PrefsStore.value("display.textSize"), 6)
        ts.moved(0)
        compare(findChild(t, "textPreview").font.pixelSize, 14)
        ts.released(0)
        compare(PrefsStore.value("display.textSize"), 0)
        compare(findChild(findChild(t, "textStepName"), "rowValue").text, "Extra Small")
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(findChild(findChild(p, "textSizeNav"), "rowValue").text, "Extra Small")
        PrefsStore.setValue("display.textSize", 3)
    }

    function test_displayAutoLockPicker() {
        start()
        const p = open("display")
        compare(findChild(findChild(p, "autoLockRow"), "rowValue").text, "2 Minutes")
        findChild(p, "autoLockRow").clicked()          // below the fold since the Appearance footer was added
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const a = nav.currentPage
        compare(findChild(a, "lock-120").checkmark, true)
        mouseClick(findChild(a, "lock-30"))
        compare(PrefsStore.value("display.autoLock"), 30)
        mouseClick(findChild(a, "lock-0"))
        compare(PrefsStore.value("display.autoLock"), 0)
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(findChild(findChild(p, "autoLockRow"), "rowValue").text, "Never")
        PrefsStore.remove("display.autoLock")
    }

    function test_displayBlurQualityPicker() {
        start()
        const p = open("display")
        compare(findChild(findChild(p, "blurQualityRow"), "rowValue").text, "Efficient")
        findChild(p, "blurQualityRow").clicked()
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const a = nav.currentPage
        compare(findChild(a, "blur-efficient").checkmark, true)
        compare(findChild(a, "blur-full").checkmark, false)
        mouseClick(findChild(a, "blur-full"))
        compare(PrefsStore.value("display.blurQuality"), "full")
        compare(findChild(a, "blur-full").checkmark, true)
        mouseClick(findChild(a, "blur-efficient"))
        compare(PrefsStore.value("display.blurQuality"), "efficient")
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        compare(findChild(findChild(p, "blurQualityRow"), "rowValue").text, "Efficient")
        PrefsStore.setValue("display.blurQuality", "efficient")
    }

    // ------------------------------------------------------------------ Wallpaper

    function test_wallpaperPickerWritesHomeAndLockSeparately() {
        start()
        const p = open("wallpaper")
        mouseClick(findChild(p, "wp-tides"))              // target "Both"
        compare(PrefsStore.wallpaperId("home"), "tides")
        compare(PrefsStore.wallpaperId("lock"), "tides")
        compare(findChild(p, "wp-tides").isHome, true)
        mouseClick(findChild(findChild(p, "wallpaperTarget"), "segment2"))   // Lock Screen
        mouseClick(findChild(p, "wp-glow"))
        compare(PrefsStore.wallpaperId("lock"), "glow")
        compare(PrefsStore.wallpaperId("home"), "tides")
        compare(findChild(p, "wp-glow").isLock, true)
        compare(findChild(p, "wp-glow").isHome, false)
        mouseClick(findChild(findChild(p, "wallpaperTarget"), "segment1"))   // Home Screen
        mouseClick(findChild(p, "wp-orchid"))
        compare(PrefsStore.wallpaperId("home"), "orchid")
        compare(PrefsStore.wallpaperId("lock"), "glow")
        // mirrored into the shared settings store as well
        compare(PrefsStore.value("wallpaper.home"), "orchid")
    }

    function test_wallpaperPlainColours() {
        start()
        const p = open("wallpaper")
        const f = p.flickable
        const b = findChild(p, "wp-black")
        verify(b)
        f.contentY = Math.max(0, b.mapToItem(f.contentItem, 0, 0).y - 100)
        wait(100)
        mouseClick(b)
        compare(PrefsStore.wallpaperId("home"), "black")
        compare(PrefsStore.wallpaperId("lock"), "black")
        compare(findChild(p, "wp-black").isHome, true)
        compare(PrefsStore.value("wallpaper.home"), "black")
        // custom colour: sliders preview, release applies a color:#rrggbb id
        const c = findChild(p, "wp-custom")
        verify(c)
        f.contentY = Math.max(0, c.mapToItem(f.contentItem, 0, 0).y - 100)
        wait(100)
        mouseClick(c)
        verify(/^color:#[0-9a-f]{6}$/.test(PrefsStore.wallpaperId("home")))
        compare(findChild(p, "wp-custom").isHome, true)
        PrefsStore.setWallpaper("both", "dusk")
    }

    // ------------------------------------------------------------------ Home screen, accessibility, battery

    function test_homeScreenOptions() {
        start()
        const p = open("home")
        compare(findChild(p, "newAppsHome").checkmark, true)
        mouseClick(findChild(p, "newAppsLibrary"))
        compare(PrefsStore.value("home.newApps"), "library")
        compare(findChild(p, "newAppsHome").checkmark, false)
        tapSwitch(p, "showLabels")
        compare(PrefsStore.value("home.labels"), false)
        PrefsStore.setValue("usage", { "org.tessera.Phone": 4 })
        mouseClick(findChild(p, "clearUsage"))
        const alert = findChild(p, "resetAlert")
        tryVerify(() => alert.presented)
        alert.triggered(1)
        compare(PrefsStore.value("usage"), undefined)
        PrefsStore.setValue("home.newApps", "home")
    }

    function test_accessibilityWritesShellAndStore() {
        start()
        const p = open("accessibility")
        tapSwitch(p, "reduceMotion")
        compare(PrefsStore.shellBool("reduceMotion"), true)
        tapSwitch(p, "reduceMotion")
        compare(PrefsStore.shellBool("reduceMotion"), false)
        tapSwitch(p, "hapticsAccessible")
        compare(PrefsStore.value("sound.haptics"), false)
        tapSwitch(p, "hapticsAccessible")
        compare(PrefsStore.value("sound.haptics"), true)
    }

    function openDisplayText() {
        const p = open("accessibility")
        mouseClick(findChild(p, "row-displayText"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.objectName, "displayTextPage")
        return nav.currentPage
    }

    // F-11: every display option writes its accessibility.* key.
    function test_accessibilityDisplayOptionsWriteTheirKeys() {
        start()
        const d = openDisplayText()
        for (const key of ["boldText", "buttonShapes", "onOffLabels", "reduceTransparency", "increaseContrast",
                           "differentiateWithoutColor"]) {
            PrefsStore.setValue("accessibility." + key, false)
            verify(sw(d, key), key)
            tapSwitch(d, key)
            compare(PrefsStore.value("accessibility." + key), true, key)
            compare(sw(d, key).checked, true, key)
            tapSwitch(d, key)
            compare(PrefsStore.value("accessibility." + key), false, key)
        }
    }

    // F-11: Larger Text unlocks the five accessibility steps (12 detents); off clamps back to 6.
    function test_largerTextUnlocksAccessibilitySizes() {
        start()
        PrefsStore.setValue("accessibility.largerText", false)
        PrefsStore.setValue("display.textSize", 3)
        const d = openDisplayText()
        compare(findChild(findChild(d, "largerTextRow"), "rowValue").text, "Off")
        mouseClick(findChild(d, "largerTextRow"))
        tryCompare(nav, "depth", 4, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const t = nav.currentPage
        compare(t.title, "Larger Text")
        const slider = findChild(findChild(t, "textSizeRow"), "slider")
        compare(slider.to, 6)
        tapSwitch(t, "largerText")
        compare(PrefsStore.value("accessibility.largerText"), true)
        compare(slider.to, 11)
        const ts = findChild(t, "textSizeRow")
        const haptics = KitHaptics.eventCount
        ts.moved(9)
        compare(findChild(t, "textPreview").font.pixelSize, 40)       // Body at AX3
        ts.released(9)
        compare(PrefsStore.value("display.textSize"), 9)
        compare(findChild(findChild(t, "textStepName"), "rowValue").text, "Accessibility 3")
        // Dragging the thumb ticks a selection haptic per detent.
        mousePress(slider, slider.width * 0.5, slider.height / 2)
        mouseMove(slider, slider.width * 0.7, slider.height / 2, 80)
        mouseRelease(slider, slider.width * 0.7, slider.height / 2)
        verify(KitHaptics.eventCount > haptics)
        tapSwitch(t, "largerText")
        compare(PrefsStore.value("accessibility.largerText"), false)
        compare(PrefsStore.value("display.textSize"), 6)
        compare(slider.to, 6)
        PrefsStore.setValue("display.textSize", 3)
    }

    function test_batteryLowPowerMode() {
        start()
        const p = open("battery")
        compare(findChild(p, "batteryPercent").text, "78%")
        tapSwitch(p, "lowPowerToggle")
        compare(PrefsStore.shellBool("lowPowerMode"), true)
        tapSwitch(p, "lowPowerToggle")
        compare(PrefsStore.shellBool("lowPowerMode"), false)
    }

    // Keep Apps Ready: the tier's default shows until the user chooses; the choice then wins.
    function test_batteryKeepAppsReadyFollowsTierDefault() {
        KitDevice.tier = "minimal"
        PrefsStore.remove("apps.prewarm")
        start()
        const p = open("battery")
        verify(findChild(p, "appsPrewarm"))
        compare(sw(p, "appsPrewarm").checked, false, "minimal tier: off by default")
        tapSwitch(p, "appsPrewarm")
        compare(PrefsStore.value("apps.prewarm"), true)
        compare(sw(p, "appsPrewarm").checked, true)
        tapSwitch(p, "appsPrewarm")
        compare(PrefsStore.value("apps.prewarm"), false)
        PrefsStore.remove("apps.prewarm")
        KitDevice.tier = "full"
        start()
        const q = open("battery")
        compare(sw(q, "appsPrewarm").checked, true, "full tier: on by default")
    }

    function test_displayParallaxSwitchFollowsTierDefault() {
        KitDevice.tier = "lite"
        PrefsStore.remove("display.parallax")
        start()
        const p = open("display")
        compare(findChild(p, "parallaxRow").enabled, true)
        compare(sw(p, "parallaxRow").checked, false, "lite tier: off by default")
        tapSwitch(p, "parallaxRow")
        compare(PrefsStore.value("display.parallax"), true)
        tapSwitch(p, "parallaxRow")
        compare(PrefsStore.value("display.parallax"), false)
        PrefsStore.remove("display.parallax")
        KitDevice.tier = "full"
    }

    // About > Device: the facts of the phone and a plain-text report for bug reports.
    function test_aboutDevicePageAndCopiedReport() {
        KitDevice.setInfo({ profile: "vendor-board", profileSource: "compatible", tierReason: "gpu mid, 3000 MiB",
                            gpu: "Mali-G52", gpuClass: "mid", ramMb: 3000, cpus: 8, bigCores: "6-7" })
        start()
        const g = open("general")
        mouseClick(findChild(g, "row-about"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const a = nav.currentPage
        mouseClick(findChild(a, "deviceRow"))
        tryCompare(nav, "depth", 4, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const d = nav.currentPage
        compare(d.objectName, "devicePage")
        compare(findChild(findChild(d, "profileRow"), "rowValue").text, "vendor-board (compatible)")
        verify(findChild(d, "tierWhyRow").text.indexOf("Tier full: probe: gpu mid, 3000 MiB.") === 0, findChild(d, "tierWhyRow").text)
        compare(findChild(findChild(d, "gpuRow"), "rowValue").text, "Mali-G52")
        compare(findChild(findChild(d, "ramRow"), "rowValue").text, "3000 MiB")
        compare(findChild(findChild(d, "bigCoresRow"), "rowValue").text, "6-7")
        compare(findChild(findChild(d, "cap-camera"), "rowValue").text, "Present")
        KitClipboard.text = ""
        findChild(d, "copyReport").clicked()   // below the fold on a 807 pt screen
        const report = KitClipboard.text
        verify(report.indexOf("Vera ") === 0, report)
        verify(report.indexOf("Profile: vendor-board (compatible)") >= 0, report)
        verify(report.indexOf("Tier: full (probe: gpu mid, 3000 MiB)") >= 0, report)
        verify(report.indexOf("GPU: Mali-G52 (class mid)") >= 0, report)
        verify(report.indexOf("RAM: 3000 MiB") >= 0, report)
        verify(report.indexOf("Big cores: 6-7") >= 0, report)
        verify(report.indexOf("Missing: none") >= 0, report)
        verify(report.indexOf("TS0000000042") < 0, "no serial number")
        compare(findChild(findChild(d, "copyReport"), "buttonLabel").text, "Copied")
        KitDevice.setInfo({})
    }

    // ------------------------------------------------------------------ General

    function test_generalAboutValues() {
        start()
        const g = open("general")
        mouseClick(findChild(g, "row-about"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const a = nav.currentPage
        compare(a.objectName, "aboutPage")
        compare(findChild(a, "productName").text, "Vera")
        compare(findChild(findChild(a, "modelRow"), "rowValue").text, "Reference Phone")
        compare(findChild(findChild(a, "osRow"), "rowValue").text, "Ubuntu 26.04 LTS")
        verify(/^[0-9]+\.[0-9]+\.[0-9]+$/.test(findChild(findChild(a, "veraVersionRow"), "rowValue").text))
        compare(findChild(findChild(a, "imeiRow"), "rowValue").text, "356938035643809")
        compare(findChild(a, "storageSummary").text, "44.5 GB of 128 GB used")
    }

    function test_generalRowsHaveNoIconTiles() {
        start()
        const g = open("general")
        for (const n of ["row-about", "row-update", "row-storage", "row-datetime", "row-keyboard", "row-language", "row-reset", "row-shutdown"]) {
            const r = findChild(g, n)
            verify(r, n)
            compare(r.iconName, "", n)                      // SRow sets iconName to reserve its tile
            verify(r.glyph === undefined, n)
        }
    }

    function test_storageShowsCategoriesAndApps() {
        start()
        const s = open("storage")
        tryCompare(StorageService, "ready", true, 3000)
        compare(findChild(s, "storageHeadline").text, "44.5 GB of 128 GB used")
        const photos = findChild(s, "segment-photos")
        verify(photos && photos.width > 0)
        verify(findChild(s, "segment-apps").width < photos.width)
        verify(findChild(s, "storageApp-Notes"))
        compare(findChild(findChild(s, "storageApp-Notes"), "rowValue").text, "2.2 GB")
    }

    function test_keyboardPageAndKeyboardHaptics() {
        start()
        const k = open("keyboard")
        compare(sw(k, "kb-autoCorrection").checked, true)
        tapSwitch(k, "kb-autoCorrection")
        compare(PrefsStore.value("keyboard.autoCorrection"), false)
        compare(sw(k, "kb-haptics").checked, false)         // off by default
        tapSwitch(k, "kb-haptics")
        compare(PrefsStore.value("keyboard.haptics"), true)
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        const s = open("sound")
        compare(sw(s, "keyboardHaptics").checked, true)     // the same key
        tapSwitch(s, "keyboardHaptics")
        compare(PrefsStore.value("keyboard.haptics"), false)
        PrefsStore.remove("keyboard")
    }

    function test_resetAllSettingsAndShutDown() {
        start()
        PrefsStore.setValue("display.textSize", 5)
        PrefsStore.setShellValue("reduceMotion", true)
        const r = open("reset")
        mouseClick(findChild(r, "resetAllRow"))
        const sheet = findChild(r, "resetConfirm") || findChild(nav, "resetConfirm")
        tryVerify(() => sheet.presented)
        sheet.triggered(0)
        compare(PrefsStore.value("display.textSize", 3), 3)
        verify(!PrefsStore.shellBool("reduceMotion", true))
        sheet.dismiss()
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
        const g = nav.currentPage
        mouseClick(findChild(g, "row-shutdown"))
        const alert = findChild(g, "shutdownAlert") || findChild(nav, "shutdownAlert")
        tryVerify(() => alert.presented)
        alert.triggered(1)
        verify(SystemInfo.powerOffRequested)
        alert.dismiss()
    }

    function test_softwareUpdateCheckShowsProgressThenResult() {
        start()
        const u = open("update")
        compare(findChild(u, "updateStatus").text, "Your software is up to date")
        const btn = findChild(u, "checkButton")
        mouseClick(btn)
        compare(findChild(u, "updateStatus").text, "Checking…")
        tryCompare(u, "checked", true, 4000)
        compare(findChild(u, "updateStatus").text, "Your software is up to date")
    }

    function test_dateTimeFormat() {
        start()
        const p = open("datetime")
        compare(findChild(findChild(p, "zoneRow"), "rowValue").text, "Amsterdam")
        verify(!findChild(p, "zoneRow").enabled)               // the network sets the zone
        verify(!findChild(p, "dateTimeRow").visible)
        tapSwitch(p, "autoTime")
        verify(findChild(p, "dateTimeRow").visible)
        compare(findChild(p, "timePillText").text, "10:30")
        compare(findChild(p, "datePillText").text, "1 Jun 2026")
        tapSwitch(p, "use24h")
        compare(PrefsStore.value("datetime.use24h"), false)
        compare(findChild(p, "timePillText").text, "10:30 AM")
        tapSwitch(p, "use24h")
        compare(PrefsStore.value("datetime.use24h"), true)
    }

    // Network time: sync status row and the automatic time zone switch (default on, the zone is the network's).
    function test_dateTimeAutoZoneAndSyncStatus() {
        start()
        PrefsStore.remove("datetime")
        const p = open("datetime")
        compare(findChild(p, "syncRow").visible, true)
        compare(findChild(findChild(p, "syncRow"), "rowTitle").text, "Network time")
        compare(findChild(findChild(p, "syncRow"), "rowValue").text, "Not synced yet")
        compare(sw(p, "autoZone").checked, true)                // on by default
        verify(!findChild(p, "zoneRow").enabled)
        tapSwitch(p, "autoZone")
        compare(PrefsStore.value("datetime.autoZone"), false)   // what tessera-time-sync reads
        verify(findChild(p, "zoneRow").enabled)                 // pick a zone yourself
        tapSwitch(p, "autoZone")
        compare(PrefsStore.value("datetime.autoZone"), true)
        verify(!findChild(p, "zoneRow").enabled)
        tapSwitch(p, "autoTime")                                // automatic time off: no sync row, no switch
        verify(!findChild(p, "syncRow").visible)
        verify(!findChild(p, "autoZone").visible)
        verify(findChild(p, "zoneRow").enabled)
        tapSwitch(p, "autoTime")
        PrefsStore.remove("datetime")
    }

    // B-S2: with automatic time off the clock and the zone can be set (timedated through TimeService).
    function test_dateTimeManualClockAndZone() {
        start()
        const p = open("datetime")
        tapSwitch(p, "autoTime")
        compare(TimeService.ntp, false)
        compare(TimeService.calls[TimeService.calls.length - 1], "SetNTP false")
        compare(PrefsStore.value("datetime.automatic"), false)

        // Inline picker: tap the row, pick a day in the calendar and an hour on the wheel.
        mouseClick(findChild(p, "dateTimeRow"))
        const picker = findChild(p, "dateTimePicker")
        tryVerify(() => picker.reveal > 0.999, 3000)
        compare(findChild(p, "calendarMonth").text, "June 2026")
        mouseClick(findChild(p, "day-15"))
        compare(TimeService.clock.day, 15)
        compare(findChild(p, "datePillText").text, "15 Jun 2026")
        mouseClick(findChild(p, "nextMonth"))
        compare(findChild(p, "calendarMonth").text, "July 2026")
        mouseClick(findChild(p, "day-2"))
        compare(TimeService.clock.month, 7)
        compare(TimeService.clock.day, 2)
        const hourWheel = findChild(p, "hourWheel")
        // The wheels sit below the calendar: scroll them into view like a person would.
        const f = p.flickable
        const below = hourWheel.mapToItem(tc, 0, hourWheel.height).y - (tc.height - 40)
        if (below > 0) { f.contentY += below; wait(100) }
        mouseClick(findChild(hourWheel, "wheelItem-12"))
        compare(TimeService.clock.hour, 12)
        compare(TimeService.clock.minute, 30)
        compare(findChild(p, "timePillText").text, "12:30")
        verify(TimeService.calls.some(c => c.indexOf("SetTime ") === 0))

        // Time Zone: search and pick a city.
        mouseClick(findChild(p, "zoneRow"))
        tryCompare(nav, "depth", 4, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const z = nav.currentPage
        compare(z.objectName, "timeZonePage")
        const search = findChild(z, "zoneSearch")
        type(search, "Lis")
        tryCompare(z, "query", "Lis")
        wait(200)
        const lisbon = findChild(z, "zone-Lisbon")
        verify(lisbon, "Lisbon listed for “Lis”")
        mouseClick(lisbon)
        compare(TimeService.timezone, "Europe/Lisbon")
        tryCompare(nav, "depth", 3, 3000)
        compare(findChild(findChild(p, "zoneRow"), "rowValue").text, "Lisbon")

        // Back to automatic: the picker goes away, nothing is editable.
        tapSwitch(p, "autoTime")
        compare(TimeService.ntp, true)
        tryVerify(() => !findChild(p, "dateTimeRow").visible)
    }

    function test_timeZoneSearchWithoutMatches() {
        start()
        TimeService.setNtp(false)
        const p = open("datetime")
        mouseClick(findChild(p, "zoneRow"))
        tryCompare(nav, "depth", 4, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const z = nav.currentPage
        z.query = "Qwxz"
        compare(z.zones.length, 0)
        verify(findChild(z, "zoneEmpty").visible)
        z.query = "york"
        compare(z.zones[0].id, "America/New_York")
    }

    function test_languagePicker() {
        start()
        const p = open("language")
        compare(findChild(p, "locale-en-US").checkmark, true)
        mouseClick(findChild(p, "locale-nl-NL"))
        compare(PrefsStore.value("locale"), "nl-NL")
        compare(findChild(p, "locale-nl-NL").checkmark, true)
        compare(findChild(p, "locale-en-US").checkmark, false)
        PrefsStore.setValue("locale", "en-US")
    }
}
