import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "contactsPage"
    property var app: null
    title: "Contacts"
    readonly property alias list: view

    GroupedListView {
        id: view
        objectName: "contactsList"
        anchors.fill: parent
        model: page.app ? page.app.contacts : null
        sectionProperty: "section"
        bottomPadding: KitTheme.spacing.l
        header: Item {
            width: view.width
            height: 52
            SearchField {
                id: search
                objectName: "contactsSearch"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                placeholder: "Search"
                onTextEdited: (t) => { if (page.app) page.app.contacts.filter = t }
                onCancelled: if (page.app) page.app.contacts.filter = ""
            }
        }
        rowDelegate: Component {
            PhoneRow {
                id: pr
                required property var model
                required property int index
                objectName: "contactRow" + index
                title: model.name
                onClicked: page.app.openDetail(page.stack, model.number, model.name, model.uid, "Contacts")
                onLongPressed: (x, y) => { page._menuIndex = index; menu.popupFrom(pr, x, y) }
            }
        }
    }

    EmptyState {
        objectName: "contactsEmpty"
        visible: view.count === 0
        x: 0
        y: page.headerHeight + 52
        width: parent.width
        height: parent.height - page.headerHeight - 52
        iconName: "person"
        title: page.app && page.app.contacts.filter !== "" ? "No Results" : "No Contacts"
        message: page.app && page.app.contacts.filter !== "" ? "Nobody matches your search."
                                                             : "People saved in the Contacts app appear here."
    }

    property int _menuIndex: -1
    ContextMenu {
        id: menu
        objectName: "contactsMenu"
        anchors.fill: parent
        items: [{ text: "Call" }, { text: "Add to Favorites", icon: "star" }]
        onTriggered: (i) => {
            const c = page.app.contacts.get(page._menuIndex)
            if (i === 0)
                page.app.call(c.number)
            else if (c.numbers.length)
                page.app.favorites.add(c.uid, c.name, c.numbers[0].number, c.numbers[0].label)
        }
    }
}
