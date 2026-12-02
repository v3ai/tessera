import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// Recents (spec 3.3): large title, All / Missed in the bar, a plain list of coalesced calls
// ("Amir Haddad (2)"), swipe to delete, long-press menu, info -> card, Edit mode with minus
// buttons and Clear. Rows grow in when a call is logged and collapse when deleted.
Page {
    id: page
    objectName: "recentsPage"
    property var app: null
    title: "Recents"
    backgroundColor: KitTheme.background
    property bool editing: false
    readonly property alias list: view
    readonly property alias filter: recents

    // All / Missed sits in the bar, centred; the bar shows no inline title (kit-phone.md #7).
    SegmentedControl {
        id: seg
        objectName: "recentsSegments"
        parent: page
        z: 20
        width: 180
        height: 32
        x: (page.width - width) / 2
        y: page.safeTop + (KitTheme.navBarHeight - height) / 2
        model: ["All", "Missed"]
        currentIndex: 0
        onActivated: (i) => { recents.missedOnly = i === 1; KitHaptics.selection() }
    }
    Component.onCompleted: {
        const t = page._findByName(page, "inlineTitle")
        if (t)
            t.visible = false
    }
    function _findByName(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = _findByName(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    leading: NavButton {
        objectName: page.editing ? "clearButton" : "editButton"
        text: page.editing ? "Clear" : "Edit"
        destructive: page.editing
        enabled: page.editing || recents.count > 0
        onClicked: page.editing ? clearSheet.present() : (page.editing = true)
    }
    trailing: NavButton {
        objectName: "doneButton"
        visible: page.editing
        text: "Done"
        bold: true
        onClicked: page.editing = false
    }

    RecentsModel {
        id: recents
        source: page.app ? page.app.callLog : null
    }

    ListView {
        id: view
        objectName: "recentsList"
        anchors.fill: parent
        model: recents
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        bottomMargin: KitTheme.spacing.l
        cacheBuffer: 600
        property Item openSwipe: null
        property bool live: false
        Component.onCompleted: Qt.callLater(() => view.live = true)

        delegate: Item {
            id: cell
            required property int index
            required property var model
            readonly property string number: model.number !== undefined ? model.number : ""
            readonly property var key: model.key
            readonly property var contact: page.app && number !== "" ? page.app.lookup(number) : ({})
            readonly property bool known: contact.name !== undefined && contact.name !== ""
            readonly property string loggedName: model.name !== undefined ? model.name : ""
            readonly property string shown: known ? contact.name : (loggedName !== "" ? loggedName : Fmt.formatNumber(number))
            objectName: "recentRow" + index
            width: view.width
            height: PhoneTokens.phoneRowHeight * grow.value
            opacity: grow.value
            clip: true

            // Height grow / collapse when the row arrives or leaves (standard spring).
            KitSpring {
                id: grow
                preset: KitMotion.standard
                epsilon: 0.001
                property bool removing: false
                onRunningChanged: if (!running && removing) cell.ListView.delayRemove = false
            }
            Component.onCompleted: {
                if (view.live) {
                    grow.snapTo(0)
                    grow.animateTo(1)
                } else {
                    grow.snapTo(1)
                }
            }
            ListView.onRemove: {
                cell.ListView.delayRemove = true
                grow.removing = true
                grow.animateTo(0)
                if (!grow.running)
                    cell.ListView.delayRemove = false
            }

            // For tests: delete through the row like the swipe button does.
            function trigger(name) { swipe.trigger(name) }
            readonly property alias opened: swipe.opened
            readonly property alias revealed: swipe.revealed

            PhoneSwipe {
                id: swipe
                objectName: "recentSwipe"
                list: view
                swipeEnabled: true
                isLast: cell.index === view.count - 1
                actions: [{ name: "delete", text: "Delete", color: KitTheme.red, destructive: true }]
                onTriggered: (name) => recents.removeKey(cell.key)
                PlainRow {
                    id: row
                    objectName: "recentRowContent"
                    avatarName: cell.known ? cell.contact.name : cell.loggedName
                    title: cell.shown
                    titleSuffix: cell.model.count > 1 ? " (" + cell.model.count + ")" : ""
                    titleColor: cell.model.missed ? KitTheme.red : KitTheme.label
                    subtitle: cell.known ? (cell.contact.label || "") : (cell.loggedName !== "" ? Fmt.formatNumber(cell.number) : "unknown")
                    subtitleGlyph: cell.model.direction === "out" ? Glyphs.arrowOut : ""
                    value: cell.model.time !== undefined ? Fmt.when(cell.model.time, new Date(), Qt.locale()) : ""
                    showInfo: true
                    editing: page.editing
                    onClicked: page.app.call(cell.number)
                    onInfoClicked: page.openInfo(cell.model.calls, cell.number)
                    onLongPressed: (x, y) => page.openMenu(row, x, y, cell.key, cell.number, cell.known)
                    onMinusClicked: swipe.open()
                }
            }
        }
    }

    EmptyState {
        objectName: "recentsEmpty"
        visible: recents.count === 0
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight
        iconName: "clock"
        title: recents.missedOnly ? "No Missed Calls" : "No Recents"
        message: recents.missedOnly ? "Calls you did not answer show up here." : "Calls you make and receive show up here."
    }
    onEditingChanged: if (view.openSwipe) view.openSwipe.close()

    function openInfo(calls, number) {
        app.openCard(stack, { number: number, calls: calls, backTitle: "Recents" })
    }

    // ----- long-press menu
    property var _menuKey: -1          // the row's stable key, never a row index
    property string _menuNumber: ""
    property var _menuRows: []
    function openMenu(item, x, y, key, number, known) {
        _menuKey = key
        _menuNumber = number
        const rows = [{ text: "Call" }, { text: "Send Message" }]
        if (known && !app.favorites.contains(number))
            rows.push({ text: "Add to Favorites", icon: "star" })
        if (!known)
            rows.push({ text: "Create New Contact", icon: "person" })
        rows.push({ text: "Copy Number", icon: "copy" })
        rows.push({ text: "Delete from Recents", icon: "trash", destructive: true })
        _menuRows = rows
        menu.popupFrom(item, x, y, rows)
    }
    ContextMenu {
        id: menu
        objectName: "recentsMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const what = page._menuRows[i].text
            const n = page._menuNumber
            if (what === "Call") {
                page.app.call(n)
            } else if (what === "Send Message") {
                page.app.links.open(page.app.links.smsUri(n))
            } else if (what === "Add to Favorites") {
                const c = page.app.lookup(n)
                page.app.favorites.add(c.uid || "", c.name || "", n, c.label || "", "call")
                KitHaptics.notification(KitHaptics.Success)
            } else if (what === "Create New Contact") {
                page.app.links.open(page.app.links.contactUri("new", n))
            } else if (what === "Copy Number") {
                page.app.links.copy(n)
            } else {
                recents.removeKey(page._menuKey)
            }
        }
    }

    ActionSheet {
        id: clearSheet
        objectName: "clearSheet"
        anchors.fill: parent
        actions: [{ text: "Clear All Recents", destructive: true }]
        onTriggered: (i) => {
            page.app.callLog.clear()
            page.editing = false
            KitHaptics.notification(KitHaptics.Success)
        }
    }
}
