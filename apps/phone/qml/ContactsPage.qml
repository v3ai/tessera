import QtQuick
import Tessera.Kit

// Contacts tab (spec 3.5): the Contacts app's list over the shared store. "+" asks Contacts to
// create a contact (Contacts owns editing); tapping a person pushes Phone's contact card.
Page {
    id: page
    objectName: "contactsPage"
    property var app: null
    title: "Contacts"
    backgroundColor: KitTheme.background
    readonly property alias list: view

    trailing: NavButton {
        objectName: "newContactButton"
        iconName: "plus"
        onClicked: page.app.links.open(page.app.links.contactUri("new"))
    }

    ContactListView {
        id: view
        objectName: "contactsList"
        anchors.fill: parent
        store: page.app ? page.app.contacts : null
        onPicked: (c) => page.app.openCard(page.stack, { uid: c.uid, number: c.number || "", backTitle: "Contacts" })
        onPickedMe: (c) => page.app.openCard(page.stack, { uid: c.uid, number: c.number || "", backTitle: "Contacts" })
        onRowLongPressed: (row, x, y, c) => {
            page._menuContact = c
            const rows = [{ text: "Call" }, { text: "Message" }]
            if (c.numbers.length > 0 && !page.app.favorites.contains(c.numbers[0].number))
                rows.push({ text: "Add to Favorites", icon: "star" })
            page._menuRows = rows
            menu.popupFrom(row, x, y, rows)
        }
    }

    EmptyState {
        objectName: "contactsEmpty"
        readonly property string query: page.app ? page.app.contacts.filter : ""
        visible: view.count === 0
        x: 0
        y: page.headerHeight + 52
        width: parent.width
        height: parent.height - page.headerHeight - 52
        iconName: "person"
        title: query !== "" ? "No Results for “" + query + "”" : "No Contacts"
        message: query !== "" ? "" : "People saved in the Contacts app appear here."
    }

    property var _menuContact: null
    property var _menuRows: []
    ContextMenu {
        id: menu
        objectName: "contactsMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const c = page._menuContact
            const what = page._menuRows[i].text
            if (!c || c.numbers.length === 0)
                return
            if (what === "Call")
                page.app.call(c.numbers[0].number)
            else if (what === "Message")
                page.app.links.open(page.app.links.smsUri(c.numbers[0].number))
            else
                page.app.favorites.add(c.uid, c.name, c.numbers[0].number, c.numbers[0].label, "call")
        }
    }
}
