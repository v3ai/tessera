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
        tabBar.currentIndex = 4         // builds the tab if it was not built yet
        const voicemailStack = voicemailStackLoader.item
        if (!voicemailStack)
            return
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

    // Only the tab on screen (and the keypad, which tel: links fill) is built before the first
    // frame; the other tabs follow one by one right after it, Recents first, and a tab that is
    // opened earlier is built at that moment.
    property int _built: 0
    Timer {
        interval: 120
        repeat: true
        running: KitSettings.startupDone && root._built < 4
        onTriggered: root._built += 1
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

        Loader {
            id: favStackLoader
            anchors.fill: parent
            visible: tabBar.currentIndex === 0
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || root._built >= 2
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "favoritesStack"
                initialItem: Component { FavoritesPage { app: root } }
            }
        }
        Loader {
            id: recentsStackLoader
            anchors.fill: parent
            visible: tabBar.currentIndex === 1
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || root._built >= 1
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "recentsStack"
                initialItem: Component { RecentsPage { app: root } }
            }
        }
        Loader {
            id: contactsStackLoader
            anchors.fill: parent
            visible: tabBar.currentIndex === 2
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || root._built >= 3
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "contactsStack"
                initialItem: Component { ContactsPage { app: root } }
            }
        }
        KeypadPage {
            id: keypad
            objectName: "keypadPage"
            anchors.fill: parent
            visible: tabBar.currentIndex === 3
            app: root
        }
        Loader {
            id: voicemailStackLoader
            anchors.fill: parent
            visible: tabBar.currentIndex === 4
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || root._built >= 4
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "voicemailStack"
                initialItem: Component { VoicemailPage { app: root } }
            }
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
            const stacks = [favStackLoader.item, recentsStackLoader.item, contactsStackLoader.item, null,
                            voicemailStackLoader.item]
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
