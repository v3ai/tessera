import QtQuick
import Tessera.Kit
import "Util.js" as Util

// Home screen: My Card, search, alphabetical list with a section index.
Page {
    id: page
    objectName: "listPage"
    title: "Contacts"

    readonly property bool searching: ContactStore.filter !== ""
    property string pendingUid                 // contact a delete / menu is about to act on

    leading: NavButton {
        objectName: "moreButton"
        iconName: "ellipsis"
        onClicked: moreSheet.present()
    }
    trailing: NavButton {
        objectName: "addButton"
        iconName: "plus"
        onClicked: edit.openNew()
    }

    function openContact(uid) {
        stack.push(Qt.resolvedUrl("DetailPage.qml"), { uid: uid })
    }
    function openMyCard() {
        if (ContactStore.hasMe)
            openContact("me")
        else
            edit.openFor(ContactStore.me, true)
    }
    function askDelete(uid) {
        pendingUid = uid
        const c = ContactStore.contact(uid)
        confirmDelete.title = "Delete " + c.name + "?"
        confirmDelete.present()
    }
    function callContact(uid) {
        const c = ContactStore.contact(uid)
        if (c.phones && c.phones.length > 0)
            ContactStore.openUri(Util.phoneUri(c.phones[0].value))
    }
    // The list header (search, My Card) is laid out after the Page's own scroll-to-top has run,
    // which moves the list origin: stay at the top until the user touches the list.
    property bool touched: false
    function resetScroll() { list.contentY = list.originY - list.topMargin }
    Connections {
        target: list
        function onMovingChanged() { if (list.moving) page.touched = true }
        function onOriginYChanged() { if (!page.touched) Qt.callLater(page.resetScroll) }
    }
    function jumpTo(letter) {
        const i = ContactStore.indexOfSection(letter)
        if (i < 0)
            return
        touched = true
        if (i === 0) {
            resetScroll()           // the first section: show search and My Card too
            return
        }
        list.positionViewAtIndex(i, ListView.Beginning)
        // Land the section header just under the bar.
        list.contentY -= list.topMargin
    }

    ContactList {
        id: list
        objectName: "contactList"
        anchors.fill: parent
        model: ContactStore
        trailingMargin: scrubber.visible ? scrubber.width + 2 : 0
        sectionProperty: "section"
        // A ListView hands keyboard focus to its current row whenever the model changes, which
        // would pull focus out of the search field while it filters the list. No current row.
        currentIndex: -1
        onCurrentIndexChanged: if (currentIndex !== -1) currentIndex = -1

        header: Component {
            Item {
                id: head
                width: list.width
                height: col.height
                Column {
                    id: col
                    width: parent.width
                    Item {
                        width: parent.width
                        height: search.height + 2 * KitTheme.spacing.s
                        SearchField {
                            id: search
                            objectName: "searchField"
                            x: KitTheme.margin
                            y: KitTheme.spacing.s
                            width: parent.width - 2 * KitTheme.margin - list.trailingMargin
                            text: ContactStore.filter
                            placeholder: "Search contacts"
                            onTextEdited: (t) => {
                                ContactStore.filter = t
                                search.forceActiveFocus()
                            }
                            onCancelled: ContactStore.filter = ""
                        }
                    }
                    // My Card.
                    Item {
                        visible: !page.searching
                        width: parent.width
                        height: visible ? card.height + KitTheme.spacing.s : 0
                        Rectangle {
                            id: card
                            objectName: "myCard"
                            x: KitTheme.insetMargin
                            y: KitTheme.spacing.xs
                            width: parent.width - 2 * x - list.trailingMargin
                            height: 76
                            radius: KitTheme.radius.medium + 2
                            color: cardArea.pressed ? KitTheme.pressedFill : KitTheme.groupedRowBackground
                            Avatar {
                                x: KitTheme.margin
                                anchors.verticalCenter: parent.verticalCenter
                                size: 52
                                name: ContactStore.hasMe ? ContactStore.me.name : ""
                                visible: ContactStore.hasMe
                            }
                            Rectangle {
                                x: KitTheme.margin
                                anchors.verticalCenter: parent.verticalCenter
                                width: 52
                                height: 52
                                radius: 26
                                visible: !ContactStore.hasMe
                                color: KitTheme.tertiaryFill
                                KitIcon { anchors.centerIn: parent; name: "person"; size: 26; color: KitTheme.secondaryLabel }
                            }
                            Column {
                                x: KitTheme.margin + 52 + KitTheme.spacing.m
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - 40
                                KitText {
                                    objectName: "myCardName"
                                    width: parent.width
                                    text: ContactStore.hasMe ? ContactStore.me.name : "Add My Card"
                                    font: KitTheme.title3
                                    color: ContactStore.hasMe ? KitTheme.label : KitTheme.accent
                                }
                                KitText {
                                    width: parent.width
                                    text: ContactStore.hasMe ? "My Card" : "Your name and numbers"
                                    font: KitTheme.footnote
                                    color: KitTheme.secondaryLabel
                                }
                            }
                            KitIcon {
                                anchors.right: parent.right
                                anchors.rightMargin: KitTheme.margin
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chevron-right"
                                size: 16
                                strokeWidth: 2.6
                                color: KitTheme.tertiaryLabel
                            }
                            MouseArea {
                                id: cardArea
                                anchors.fill: parent
                                onClicked: page.openMyCard()
                            }
                        }
                    }
                }
            }
        }

        rowDelegate: Component {
            ContactRow {
                onClicked: page.openContact(model.uid)
                onLongPressed: (x, y) => {
                    page.pendingUid = model.uid
                    const rows = []
                    if (model.hasPhone)
                        rows.push({ text: "Call" }, { text: "Message" })
                    rows.push({ text: "Share" }, { text: "Delete", destructive: true })
                    rowMenu.popupFrom(this, x, y, rows)
                }
                onAction: (name) => {
                    if (name === "delete")
                        page.askDelete(model.uid)
                    else if (name === "call")
                        page.callContact(model.uid)
                }
            }
        }
    }

    Scrubber {
        id: scrubber
        anchors.right: parent.right
        anchors.rightMargin: 2
        y: page.headerHeight + (page.height - page.headerHeight - KitTheme.safeBottom - height) / 2
        visible: !page.searching && ContactStore.sections.length > 1
        sections: ContactStore.sections
        onScrubbed: (letter) => page.jumpTo(letter)
    }

    EmptyState {
        objectName: "emptyState"
        visible: ContactStore.count === 0
        x: 0
        y: page.headerHeight + 150
        width: parent.width
        height: 260
        iconName: page.searching ? "search" : "person"
        title: page.searching ? "No results" : "No contacts yet"
        message: page.searching ? "Nobody matches “" + ContactStore.filter + "”." : "Add a contact, or import a .vcf file."
        actionText: page.searching ? "" : "New Contact"
        onAction: edit.openNew()
    }

    ContextMenu {
        id: rowMenu
        objectName: "rowMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const label = _active[i].text
            if (label === "Call")
                page.callContact(page.pendingUid)
            else if (label === "Message") {
                const c = ContactStore.contact(page.pendingUid)
                ContactStore.openUri(Util.smsUri(c.phones[0].value))
            } else if (label === "Share") {
                const path = ContactStore.exportContact(page.pendingUid)
                notice.title = path !== "" ? "Contact saved" : "Could not save"
                notice.message = path !== "" ? path : "The folder is not writable."
                notice.present()
            } else if (label === "Delete") {
                page.askDelete(page.pendingUid)
            }
        }
    }
    ActionSheet {
        id: confirmDelete
        objectName: "confirmDelete"
        anchors.fill: parent
        actions: [{ text: "Delete Contact", destructive: true }]
        onTriggered: (i) => {
            KitHaptics.notification(KitHaptics.Warning)
            ContactStore.remove(page.pendingUid)
        }
    }
    ActionSheet {
        id: moreSheet
        objectName: "moreSheet"
        anchors.fill: parent
        actions: [{ text: "Import Contacts…" }, { text: "Export All Contacts" }]
        onTriggered: (i) => {
            if (i === 0) {
                importSheet.openSheet()
            } else {
                const path = ContactStore.exportAll()
                notice.title = path !== "" ? "Exported " + ContactStore.totalCount + " contacts" : "Could not export"
                notice.message = path !== "" ? path : "The folder is not writable."
                notice.present()
            }
        }
    }
    Alert {
        id: notice
        objectName: "notice"
        anchors.fill: parent
    }
    EditSheet {
        id: edit
        objectName: "listEdit"
        anchors.fill: parent
        onSaved: (uid) => { if (uid !== "me") ContactStore.filter = "" }
    }
    ImportSheet {
        id: importSheet
        anchors.fill: parent
        onFinished: (count, name) => {
            notice.title = count < 0 ? "Could not read " + name : (count === 1 ? "Imported 1 contact" : "Imported " + count + " contacts")
            notice.message = ""
            notice.present()
        }
    }
}
