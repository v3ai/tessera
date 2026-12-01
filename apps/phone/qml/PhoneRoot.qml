import QtQuick
import Tessera.Kit

// The whole app: shared data, the five tabs, the tab bar and the call screen on top.
Item {
    id: root
    objectName: "phoneRoot"

    // ----- shared state (pages reach it through their `app` property)
    readonly property alias contacts: contactStore
    readonly property alias callLog: log
    readonly property alias favorites: favs
    readonly property alias engine: callEngine
    property alias currentTab: tabBar.currentIndex
    // Missed calls newer than this are "unseen": they badge the Recents tab until it is opened.
    // On a device only calls that come in while the app runs count; the mock list starts unseen.
    property double seenUntil: log.storagePath !== "" ? Date.now() : 0
    readonly property int unseenMissed: {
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
        if (n === "") {
            for (let i = 0; i < log.count; ++i) {
                if (log.get(i).direction === "out") {
                    n = log.get(i).number
                    break
                }
            }
        }
        if (n === "")
            return false
        const ok = callEngine.dial(n)
        if (ok)
            KitHaptics.impact(KitHaptics.Medium)
        else
            KitHaptics.notification(KitHaptics.Error)
        return ok
    }

    // Name shown for a number: the contact, else "".
    function nameFor(number) { return contactStore.revision >= 0 ? contactStore.nameFor(number) : "" }

    function openDetail(stack, number, name, uid, backTitle) {
        stack.push(Qt.resolvedUrl("ContactDetailPage.qml"),
                   { app: root, number: number, name: name || nameFor(number), uid: uid || "", backTitle: backTitle || "" })
    }

    // ----- tabs
    Item {
        id: tabs
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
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

    PhoneTabBar {
        id: tabBar
        objectName: "tabBar"
        anchors.bottom: parent.bottom
        width: parent.width
        currentIndex: 0
        model: [{ title: "Favorites", icon: "star" },
                { title: "Recents", icon: "clock", badge: root.unseenMissed },
                { title: "Contacts", icon: "person" },
                { title: "Keypad", glyph: "keypad" },
                { title: "Voicemail", glyph: "voicemail" }]
        onSelected: (i) => {
            if (i === 1)
                root.seenUntil = Date.now() + 1
        }
        onReselected: (i) => {
            const stacks = [favStack, recentsStack, contactsStack, null, voicemailStack]
            const s = stacks[i]
            if (s && s.depth > 1)
                s.popToRoot()
            else if (s && s.currentPage)
                s.currentPage.scrollToTop()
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
