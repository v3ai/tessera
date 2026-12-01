import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// Favorites (spec 3.4): a plain list; tap performs the favorite's action (call, or a message in
// Messages); Edit shows minus buttons and drag handles to reorder; "+" opens a contact picker
// (with a Call / Message number step for people with several numbers).
Page {
    id: page
    objectName: "favoritesPage"
    property var app: null
    title: "Favorites"
    backgroundColor: KitTheme.background
    property bool editing: false
    readonly property alias list: view

    leading: NavButton {
        objectName: "favoritesEditButton"
        text: page.editing ? "" : "Edit"
        visible: !page.editing
        enabled: view.count > 0
        onClicked: page.editing = true
    }
    trailing: Row {
        NavButton {
            objectName: "favoritesDoneButton"
            visible: page.editing
            text: "Done"
            bold: true
            onClicked: page.editing = false
        }
        NavButton {
            objectName: "addFavoriteButton"
            visible: !page.editing
            iconName: "plus"
            onClicked: page.openPicker()
        }
    }

    // ----- reorder state (rows follow `dragIndex` / `dragDy`, the others make room)
    property int dragIndex: -1
    property real dragDy: 0
    property bool _dropping: false
    readonly property real rowH: PhoneTokens.phoneRowHeight
    readonly property int dragSlot: dragIndex < 0 ? -1
        : Math.max(0, Math.min(view.count - 1, Math.round(dragIndex + dragDy / rowH)))
    onDragSlotChanged: if (dragIndex >= 0) KitHaptics.selection()

    function startReorder(i) {
        if (view.openSwipe)
            view.openSwipe.close()
        dragDy = 0
        dragIndex = i
    }
    function endReorder(cell) {
        if (dragIndex < 0)
            return
        const from = dragIndex, slot = dragSlot, dy = dragDy
        _dropping = true
        for (let i = 0; i < view.contentItem.children.length; ++i) {
            const d = view.contentItem.children[i]
            if (d.favCell === true && d !== cell)
                d.snapShift(0)
        }
        cell.snapShift((from - slot) * rowH + dy)
        dragIndex = -1
        dragDy = 0
        if (slot !== from)
            app.favorites.move(from, slot)
        _dropping = false
        cell.settle()
    }

    ListView {
        id: view
        objectName: "favoritesList"
        anchors.fill: parent
        model: page.app ? page.app.favorites : null
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        bottomMargin: KitTheme.spacing.l
        interactive: page.dragIndex < 0
        property Item openSwipe: null

        delegate: Item {
            id: cell
            required property int index
            required property var model
            readonly property bool favCell: true
            readonly property string number: model.number !== undefined ? model.number : ""
            readonly property string action: model.action === "message" ? "message" : "call"
            readonly property var contact: page.app && model.uid ? page.app.contactByUid(model.uid) : ({})
            readonly property var byNumber: page.app && number !== "" ? page.app.lookup(number) : ({})
            // The contact's current name; a contact that disappeared shows the raw number.
            readonly property string shown: contact.name ? contact.name : (byNumber.name ? byNumber.name : Fmt.formatNumber(number))
            objectName: "favoriteRow" + index
            width: view.width
            height: page.rowH
            z: page.dragIndex === index ? 10 : 0

            readonly property real targetShift: page.dragIndex < 0 ? 0
                : index === page.dragIndex ? page.dragDy
                : (index > page.dragIndex && index <= page.dragSlot) ? -page.rowH
                : (index < page.dragIndex && index >= page.dragSlot) ? page.rowH : 0
            onTargetShiftChanged: {
                if (page._dropping)
                    return
                if (index === page.dragIndex)
                    shift.snapTo(targetShift)
                else
                    shift.animateTo(targetShift)
            }
            function snapShift(v) { shift.snapTo(v) }
            function settle() { shift.animateTo(0) }
            KitSpring {
                id: shift
                preset: KitMotion.snappy
                epsilon: 0.05
            }
            transform: Translate { y: shift.value }

            function trigger(name) { swipe.trigger(name) }

            // Lifted while dragged: a little larger, with a shadow.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -2
                visible: page.dragIndex === cell.index
                color: KitTheme.shadow
                opacity: 0.5
                radius: KitTheme.radius.small
            }
            PhoneSwipe {
                id: swipe
                objectName: "favoriteSwipe"
                list: view
                swipeEnabled: page.dragIndex < 0
                isLast: cell.index === view.count - 1
                scale: page.dragIndex === cell.index ? 1.02 : 1
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                actions: [{ name: "remove", text: "Remove", color: KitTheme.red, destructive: true }]
                onTriggered: (name) => page.app.favorites.removeNumber(cell.number, cell.action)
                PlainRow {
                    id: row
                    objectName: "favoriteRowContent"
                    avatarName: cell.contact.name || cell.byNumber.name || ""
                    title: cell.shown
                    subtitle: cell.model.label || ""
                    subtitleGlyph: cell.action === "message" ? Glyphs.message : Glyphs.phone
                    showInfo: true
                    editing: page.editing
                    showHandle: true
                    onClicked: page.perform(cell.number, cell.action)
                    onInfoClicked: page.app.openCard(page.stack, { uid: cell.model.uid || "", number: cell.number, backTitle: "Favorites" })
                    onLongPressed: (x, y) => { page._menuNumber = cell.number; page._menuAction = cell.action; menu.popupFrom(row, x, y) }
                    onMinusClicked: swipe.open()
                    onReorderStarted: page.startReorder(cell.index)
                    onReorderMoved: (dy) => page.dragDy = dy
                    onReorderEnded: page.endReorder(cell)
                }
            }
        }
    }

    function perform(number, action) {
        if (action === "message")
            app.links.open(app.links.smsUri(number))
        else
            app.call(number)
    }

    EmptyState {
        objectName: "favoritesEmpty"
        visible: view.count === 0
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight
        iconName: "star"
        title: "No Favorites"
        message: "Add the people you call most to reach them in one tap."
        actionText: "Add Favorite"
        onAction: page.openPicker()
    }
    onEditingChanged: {
        if (view.openSwipe)
            view.openSwipe.close()
        if (view.count === 0)
            editing = false
    }

    property string _menuNumber: ""   // numbers are unique per action; row indexes go stale
    property string _menuAction: "call"
    ContextMenu {
        id: menu
        objectName: "favoritesMenu"
        anchors.fill: parent
        items: [{ text: "Call" }, { text: "Message" }, { text: "Remove from Favorites", icon: "trash", destructive: true }]
        onTriggered: (i) => {
            if (i === 0)
                page.app.call(page._menuNumber)
            else if (i === 1)
                page.app.links.open(page.app.links.smsUri(page._menuNumber))
            else
                page.app.favorites.removeNumber(page._menuNumber, page._menuAction)
        }
    }

    // ----- "Add Favorite": pick a contact, then (several numbers) a number to call or message
    function openPicker() {
        _picked = null
        pickerStore.filter = ""
        picker.present("large")
    }
    property var _picked: null
    function choose(c) {
        if (!c || !c.numbers || c.numbers.length === 0)
            return
        if (c.numbers.length === 1) {
            add(c, c.numbers[0], "call")
            return
        }
        _picked = c
    }
    function add(c, n, action) {
        const ok = app.favorites.add(c.uid, c.name, n.number, n.label, action)
        KitHaptics.notification(ok ? KitHaptics.Success : KitHaptics.Warning)
        picker.dismiss()
    }
    ContactStore {
        id: pickerStore      // its own filter, so searching here leaves the Contacts tab alone
    }
    Sheet {
        id: picker
        objectName: "favoritesPicker"
        anchors.fill: parent
        title: page._picked ? page._picked.name : "Add Favorite"
        detents: ["large"]
        backgroundColor: KitTheme.background
        leading: NavButton {
            objectName: "pickerBack"
            text: page._picked ? "Back" : "Cancel"
            onClicked: page._picked ? (page._picked = null) : picker.dismiss()
        }
        onDismissed: page._picked = null
        Item {
            anchors.fill: parent
            ContactListView {
                id: contactList
                objectName: "pickerList"
                anchors.fill: parent
                visible: page._picked === null
                store: pickerStore
                showMyCard: false
                onPicked: (c) => page.choose(c)
            }
            // Second step: the numbers, once to call and once to message.
            InsetGroupedList {
                objectName: "pickerNumbers"
                anchors.fill: parent
                visible: page._picked !== null
                ListSection {
                    header: "Call"
                    Repeater {
                        model: page._picked ? page._picked.numbers : []
                        delegate: ListRow {
                            required property var modelData
                            required property int index
                            objectName: "pickCall" + index
                            title: modelData.number
                            subtitle: modelData.label
                            onClicked: page.add(page._picked, modelData, "call")
                        }
                    }
                }
                ListSection {
                    header: "Message"
                    Repeater {
                        model: page._picked ? page._picked.numbers : []
                        delegate: ListRow {
                            required property var modelData
                            required property int index
                            objectName: "pickMessage" + index
                            title: modelData.number
                            subtitle: modelData.label
                            onClicked: page.add(page._picked, modelData, "message")
                        }
                    }
                }
            }
        }
    }
}
