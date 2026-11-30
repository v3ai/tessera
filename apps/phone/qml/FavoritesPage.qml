import QtQuick
import Tessera.Kit
import "PhoneFormat.js" as Fmt

Page {
    id: page
    objectName: "favoritesPage"
    property var app: null
    title: "Favorites"
    readonly property alias list: view

    trailing: NavButton {
        objectName: "addFavoriteButton"
        iconName: "plus"
        onClicked: picker.present("large")
    }

    GroupedListView {
        id: view
        objectName: "favoritesList"
        anchors.fill: parent
        model: page.app ? page.app.favorites : null
        bottomPadding: KitTheme.spacing.l
        rowDelegate: Component {
            PhoneSwipe {
                id: swipe
                required property var model
                required property int index
                objectName: "favoriteRow" + index
                actions: [{ name: "remove", text: "Remove", color: KitTheme.red }]
                onTriggered: (name) => { KitHaptics.notification(KitHaptics.Success); page.app.favorites.removeNumber(swipe.model.number) }
                PhoneRow {
                    id: pr
                    objectName: "favoriteRowContent"
                    title: swipe.model.name !== "" ? swipe.model.name : swipe.model.number
                    subtitle: Fmt.capitalize(swipe.model.label)
                    leadingWidth: 40
                    showInfo: true
                    Avatar {
                        anchors.verticalCenter: parent.verticalCenter
                        name: swipe.model.name
                        size: 40
                    }
                    onClicked: page.app.call(swipe.model.number)
                    onInfoClicked: page.app.openDetail(page.stack, swipe.model.number, swipe.model.name, swipe.model.uid, "Favorites")
                    onLongPressed: (x, y) => { page._menuNumber = swipe.model.number; menu.popupFrom(pr, x, y) }
                }
            }
        }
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
        onAction: picker.present("large")
    }

    property string _menuNumber: ""   // numbers are unique in the list; row indexes go stale
    ContextMenu {
        id: menu
        objectName: "favoritesMenu"
        anchors.fill: parent
        items: [{ text: "Call" }, { text: "Remove from Favorites", icon: "trash", destructive: true }]
        onTriggered: (i) => {
            if (i === 0)
                page.app.call(page._menuNumber)
            else
                page.app.favorites.removeNumber(page._menuNumber)
        }
    }

    // ----- pick a contact to add
    Sheet {
        id: picker
        objectName: "favoritesPicker"
        anchors.fill: parent
        title: "Add Favorite"
        detents: ["large"]
        leading: NavButton {
            text: "Cancel"
            onClicked: picker.dismiss()
        }
        GroupedListView {
            id: contactList
            objectName: "pickerList"
            anchors.fill: parent
            model: page.app ? page.app.contacts : null
            sectionProperty: "section"
            rowDelegate: Component {
                PhoneRow {
                    required property var model
                    required property int index
                    objectName: "pickerRow" + index
                    title: model.name
                    subtitle: model.numbers.length > 1 ? model.numbers.length + " numbers" : (model.numbers.length === 1 ? model.number : "")
                    onClicked: page.choose(model)
                }
            }
        }
    }

    property var _picked: null
    function choose(c) {
        if (c.numbers.length <= 1) {
            add(c, c.numbers.length ? c.numbers[0] : null)
            return
        }
        _picked = c
        numberSheet.actions = c.numbers.map(n => ({ text: Fmt.capitalize(n.label) + "  " + n.number }))
        numberSheet.present()
    }
    function add(c, n) {
        if (!n)
            return
        const ok = app.favorites.add(c.uid, c.name, n.number, n.label)
        KitHaptics.notification(ok ? KitHaptics.Success : KitHaptics.Warning)
        picker.dismiss()
    }
    ActionSheet {
        id: numberSheet
        objectName: "numberSheet"
        anchors.fill: parent
        title: page._picked ? page._picked.name : ""
        onTriggered: (i) => page.add(page._picked, page._picked.numbers[i])
    }
}
