import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

Page {
    id: page
    objectName: "recentsPage"
    property var app: null
    title: ""
    largeTitle: false
    readonly property alias list: view
    readonly property alias filter: log

    // All / Missed sits in the bar, centred, like a title.
    SegmentedControl {
        id: seg
        objectName: "recentsSegments"
        parent: page
        z: 20
        width: 176
        x: (page.width - width) / 2
        y: (KitTheme.navBarHeight - height) / 2
        model: ["All", "Missed"]
        currentIndex: 0
        onActivated: (i) => { log.missedOnly = i === 1; KitHaptics.selection() }
    }

    trailing: NavButton {
        objectName: "clearButton"
        text: "Clear"
        enabled: page.app && page.app.callLog.count > 0
        onClicked: clearSheet.present()
    }

    CallLogFilter {
        id: log
        source: page.app ? page.app.callLog : null
    }

    GroupedListView {
        id: view
        objectName: "recentsList"
        anchors.fill: parent
        model: log
        bottomPadding: KitTheme.spacing.l
        rowDelegate: Component {
            PhoneSwipe {
                id: swipe
                required property var model
                required property int index
                readonly property string number: model.number
                readonly property string known: page.app ? page.app.nameFor(number) : ""
                readonly property string shown: known !== "" ? known : (model.name !== "" ? model.name : number)
                readonly property var contact: page.app ? page.app.contacts.contactFor(number) : ({})
                objectName: "recentRow" + index
                actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                onTriggered: (name) => { KitHaptics.notification(KitHaptics.Success); log.removeId(swipe.model.id) }
                PhoneRow {
                    id: pr
                    objectName: "recentRowContent"
                    title: swipe.shown
                    titleColor: swipe.model.direction === "missed" ? KitTheme.red : KitTheme.label
                    subtitle: swipe.contact.label ? Fmt.capitalize(swipe.contact.label) : (swipe.known === "" && swipe.model.name === "" ? "Unknown" : "Phone")
                    subtitleGlyph: swipe.model.direction === "out" ? Glyphs.arrowOut : ""
                    value: Fmt.when(swipe.model.time, new Date(), Qt.locale())
                    showInfo: true
                    onClicked: page.app.call(swipe.number)
                    onInfoClicked: page.openInfo(swipe.number, swipe.shown === swipe.number ? "" : swipe.shown)
                    onLongPressed: (x, y) => page.openMenu(pr, x, y, swipe.model.id)
                }
            }
        }
    }

    EmptyState {
        objectName: "recentsEmpty"
        visible: view.count === 0
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight
        iconName: "clock"
        title: log.missedOnly ? "No Missed Calls" : "No Recent Calls"
        message: log.missedOnly ? "Calls you did not answer show up here." : "Calls you make and receive show up here."
    }

    property real _menuId: -1   // the call's stable id, never a row index
    function openInfo(number, name) {
        app.openDetail(stack, number, name, "", "Recents")
    }
    function openMenu(item, x, y, id) {
        _menuId = id
        const c = page.app.callLog.getById(id)
        const fav = app.favorites.contains(c.number)
        menu.popupFrom(item, x, y, [{ text: "Call" },
                                    { text: fav ? "Remove from Favorites" : "Add to Favorites", icon: "star" },
                                    { text: "Delete", icon: "trash", destructive: true }])
    }

    ContextMenu {
        id: menu
        objectName: "recentsMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const c = page.app.callLog.getById(page._menuId)
            if (i === 0) {
                page.app.call(c.number)
            } else if (i === 1) {
                if (page.app.favorites.contains(c.number))
                    page.app.favorites.removeNumber(c.number)
                else
                    page.app.favorites.add(page.app.contacts.contactFor(c.number).uid || "", page.app.nameFor(c.number) || c.name || c.number, c.number, "phone")
            } else if (i === 2) {
                page.app.callLog.removeId(page._menuId)
            }
        }
    }

    ActionSheet {
        id: clearSheet
        objectName: "clearSheet"
        anchors.fill: parent
        title: "Clear all recent calls?"
        actions: [{ text: "Clear All Recents", destructive: true }]
        onTriggered: (i) => { page.app.callLog.clear(); KitHaptics.notification(KitHaptics.Success) }
    }
}
