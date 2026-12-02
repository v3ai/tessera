import QtQuick
import Tessera.Kit
import "PhoneFormat.js" as Fmt

// The whole app: shared data, the five tabs, the tab bar, the call screen on top and the
// "return to call" banner while a call is minimised.
Item {
    id: root
    objectName: "phoneRoot"

    // ----- shared state (pages reach it through their `app` property)
    readonly property alias contacts: contactStore
    readonly property alias callLog: log
    readonly property alias favorites: favs
    readonly property alias engine: callEngine
    readonly property bool callShown: callScreen.shown
    readonly property alias settings: phoneSettings
    readonly property alias links: phoneLinks
    readonly property alias callScreen: callScreen
    property alias currentTab: tabBar.currentIndex
    // The call screen covers the tabs (the keypad clears its number then).
    readonly property bool callCovered: callScreen.shown && callScreen.slide > 0.95
    readonly property bool callMinimised: callEngine.present && !callEngine.shellCallUi && callScreen.collapsed

    // Missed calls newer than this are "unseen": they badge the Recents tab until it is shown.
    // Calls missed while Recents is on screen are seen at once. On a device only calls that come in
    // while the app runs count; the mock list starts unseen.
    property double seenUntil: log.storagePath !== "" ? Date.now() : 0
    readonly property int unseenMissed: {
        if (tabBar.currentIndex === 1)
            return 0
        let n = 0
        for (let i = 0; i < log.count; ++i) {
            const c = log.get(i)
            if (c.direction === "missed" && c.time > root.seenUntil)
                ++n
        }
        return n
    }

    ContactStore { id: contactStore }
    CallLog { id: log }
    Favorites { id: favs }
    PhoneSettings { id: phoneSettings }
    PhoneLinks { id: phoneLinks }
    CallEngine {
        id: callEngine
        onCallFinished: (number, incoming, answered, duration, start) => {
            // Calls the shell placed or answered end up in the log from here; a ring that was never
            // answered is a missed call.
            log.add(number, contactStore.nameFor(number), incoming ? (answered ? "in" : "missed") : "out", duration, start)
        }
    }

    // Place a call. An empty number recalls the last number dialled.
    function call(number) {
        let n = number
        if (n === "")
            n = log.lastOutgoing()
        if (n === "")
            return false
        const ok = callEngine.dial(n)
        if (ok)
            KitHaptics.impact(KitHaptics.Medium)
        else
            KitHaptics.notification(KitHaptics.Error)
        return ok
    }

    // Contact lookups, re-evaluated when the store re-reads its files.
    function lookup(number) { return contactStore.revision >= 0 ? contactStore.contactFor(number) : ({}) }
    function nameFor(number) { return contactStore.revision >= 0 ? contactStore.nameFor(number) : "" }
    function contactByUid(uid) { return contactStore.revision >= 0 ? contactStore.contact(uid) : ({}) }

    // Push the contact card: { uid, number, calls, backTitle }.
    function openCard(stack, args) {
        stack.push(Qt.resolvedUrl("ContactCardPage.qml"),
                   { app: root, uid: args.uid || "", number: args.number || "", calls: args.calls || [],
                     backTitle: args.backTitle || "" })
    }
    // Kept for callers of the old detail page.
    function openDetail(stack, number, name, uid, backTitle) {
        openCard(stack, { uid: uid, number: number, backTitle: backTitle })
    }

    function openVoicemailSetup() {
        tabBar.currentIndex = 4
        if (voicemailStack.depth > 1)
            voicemailStack.popToRoot()
        Qt.callLater(() => { if (voicemailStack.currentPage) voicemailStack.currentPage.openSetNumber() })
    }

    // tel:<number> fills the keypad; tel:<number>?call=1 (Contacts / Messages call buttons) dials.
    // A call in progress is left alone.
    function handleUri(uri) {
        const t = phoneLinks.parseTel(uri)
        if (t.number === "")
            return false
        tabBar.currentIndex = 3
        keypad.number = t.number
        if (t.call && !callEngine.present) {
            if (call(t.number))
                keypad.clearWhenCovered = true
        }
        return true
    }
    Component.onCompleted: {
        if (phoneSettings.lastTab >= 0 && phoneSettings.lastTab <= 4)
            tabBar.currentIndex = phoneSettings.lastTab
        if (phoneLinks.launchUri !== "")
            handleUri(phoneLinks.launchUri)
    }

    // ----- "Touch to return to call" (the call screen is minimised)
    Rectangle {
        id: banner
        objectName: "returnBanner"
        width: parent.width
        height: root.callMinimised ? PhoneTokens.returnBanner : 0
        visible: height > 0
        color: KitTheme.green
        z: 5
        Accessible.role: Accessible.Button
        Accessible.name: "Return to call"
        KitText {
            anchors.centerIn: parent
            text: "Touch to return to call  " + (callEngine.state === CallEngine.Active ? Fmt.timer(callEngine.duration)
                                                                                         : callScreen.status)
            color: PhoneTokens.callInk
            font: KitTheme.subheadline
        }
        MouseArea {
            anchors.fill: parent
            onClicked: callScreen.collapsed = false
        }
    }

    // ----- tabs
    Item {
        id: tabs
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: banner.bottom
        anchors.bottom: tabBar.top

        NavigationStack {
            id: favStack
            objectName: "favoritesStack"
            anchors.fill: parent
            visible: tabBar.currentIndex === 0
            initialItem: Component { FavoritesPage { app: root } }
        }
        NavigationStack {
            id: recentsStack
            objectName: "recentsStack"
            anchors.fill: parent
            visible: tabBar.currentIndex === 1
            initialItem: Component { RecentsPage { app: root } }
        }
        NavigationStack {
            id: contactsStack
            objectName: "contactsStack"
            anchors.fill: parent
            visible: tabBar.currentIndex === 2
            initialItem: Component { ContactsPage { app: root } }
        }
        KeypadPage {
            id: keypad
            objectName: "keypadPage"
            anchors.fill: parent
            visible: tabBar.currentIndex === 3
            app: root
        }
        NavigationStack {
            id: voicemailStack
            objectName: "voicemailStack"
            anchors.fill: parent
            visible: tabBar.currentIndex === 4
            initialItem: Component { VoicemailPage { app: root } }
        }
    }

    // Tab re-select scrolls to the top with a spring.
    KitSpring {
        id: scrollSpring
        preset: KitMotion.smooth
        property var flick: null
        onValueChanged: if (flick) flick.contentY = value
        onRunningChanged: if (!running) flick = null
    }

    PhoneTabBar {
        id: tabBar
        objectName: "tabBar"
        anchors.bottom: parent.bottom
        width: parent.width
        currentIndex: 3                 // Keypad on the first start; then the last used tab
        model: [{ title: "Favorites", icon: "star" },
                { title: "Recents", icon: "clock" },
                { title: "Contacts", icon: "person" },
                { title: "Keypad", glyph: "keypad" },
                { title: "Voicemail", glyph: "voicemail" }]
        badges: [0, root.unseenMissed, 0, 0, 0]
        onCurrentIndexChanged: {
            if (currentIndex !== 1)
                root.seenUntil = Date.now() + 1     // leaving Recents: everything shown there is seen
            phoneSettings.lastTab = currentIndex
        }
        onReselected: (i) => {
            const stacks = [favStack, recentsStack, contactsStack, null, voicemailStack]
            const s = stacks[i]
            if (s && s.depth > 1) {
                s.popToRoot()
            } else if (s && s.currentPage && s.currentPage.flickable) {
                const f = s.currentPage.flickable
                scrollSpring.flick = null
                scrollSpring.snapTo(f.contentY)
                scrollSpring.flick = f
                scrollSpring.animateTo(f.originY - f.topMargin)
            }
        }
    }

    CallScreen {
        id: callScreen
        objectName: "callScreen"
        anchors.fill: parent
        engine: callEngine
        app: root
    }
}
