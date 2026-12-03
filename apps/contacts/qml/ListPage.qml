import QtQuick
import Tessera.Kit
import "Util.js" as Util

// Home screen (spec 4.2): search, My Card, plain alphabetical list with sticky section headers,
// an index column overlaying the rows and a "N Contacts" footer.
Page {
    id: page
    objectName: "listPage"
    title: "Contacts"
    backgroundColor: KitTheme.background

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
        onClicked: _edit().openNew()
    }

    function openContact(uid) {
        if (pickNumber !== "") {                 // "add to existing contact": the card, then its edit sheet
            const n = pickNumber
            pickNumber = ""
            const card = stack.push(Qt.resolvedUrl("DetailPage.qml"), { uid: uid })
            if (card)
                card.openEdit(n)
            return card
        }
        return stack.push(Qt.resolvedUrl("DetailPage.qml"), { uid: uid })
    }

    // A number waiting for "add to existing contact" (x-tessera-contact:add?tel=).
    property string pickNumber: ""
    // Links into the app (spec 4.1). Returns the card it opened, if any.
    function openUri(uri) {
        const r = ContactStore.parseContactUri(uri)
        if (r.action === "new") {
            stack.popToRoot()
            _edit().openNew({ tel: r.tel, name: r.name })
            return null
        }
        if (r.action === "add") {
            stack.popToRoot()
            ContactStore.filter = ""
            pickNumber = r.tel
            return null
        }
        if (r.action !== "show" && r.action !== "edit")
            return null
        if (r.uid !== "me" && ContactStore.contact(r.uid).uid === undefined)
            return null
        stack.popToRoot()
        const card = stack.push(Qt.resolvedUrl("DetailPage.qml"), { uid: r.uid })
        if (card && r.action === "edit")
            card.openEdit()
        return card
    }
    function openMyCard() {
        if (ContactStore.hasMe)
            openContact("me")
        else
            _edit().openFor(ContactStore.me, true)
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
            ContactStore.openUri(Util.callUri(c.phones[0].value))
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
        // Land the section header just under the (collapsed) bar.
        list.contentY -= page.barBottom      // positionViewAtIndex puts the header at the top
    }

    ContactList {
        id: list
        objectName: "contactList"
        anchors.fill: parent
        model: ContactStore
        trailingMargin: 0                 // the index overlays the rows (4.2)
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
                    // x-tessera-contact:add: choose the contact the number goes to.
                    Item {
                        objectName: "pickBanner"
                        visible: page.pickNumber !== ""
                        width: parent.width
                        height: visible ? KitTheme.rowHeight + KitTheme.spacing.s : 0
                        KitText {
                            x: KitTheme.margin
                            width: parent.width - x - pickCancel.width - KitTheme.margin
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Choose a contact to add " + page.pickNumber + " to"
                            font: KitTheme.subheadline
                            color: KitTheme.secondaryLabel
                            wrapMode: Text.WordWrap
                        }
                        NavButton {
                            id: pickCancel
                            objectName: "pickCancel"
                            anchors.right: parent.right
                            anchors.rightMargin: KitTheme.spacing.xs
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Cancel"
                            onClicked: page.pickNumber = ""
                        }
                    }
                    Item {
                        width: parent.width
                        height: search.height + 2 * KitTheme.spacing.s
                        visible: page.pickNumber === ""
                        SearchField {
                            id: search
                            objectName: "searchField"
                            x: KitTheme.margin
                            y: KitTheme.spacing.s
                            width: parent.width - 2 * KitTheme.margin
                            text: ContactStore.filter
                            placeholder: "Search"
                            onTextEdited: (t) => {
                                ContactStore.filter = t
                                search.forceActiveFocus()
                            }
                            onCancelled: ContactStore.filter = ""
                        }
                    }
                    // My Card (4.2): 84 pt row, 60 pt avatar, name in title3, "My Card" below,
                    // full-width separator. Hidden while searching or picking.
                    Item {
                        visible: !page.searching && page.pickNumber === ""
                        width: parent.width
                        height: visible ? ContactsTokens.myCardRowHeight : 0
                        Rectangle {
                            id: card
                            objectName: "myCard"
                            anchors.fill: parent
                            color: cardArea.pressed ? KitTheme.pressedFill : KitTheme.background
                            Avatar {
                                id: meAvatar
                                x: KitTheme.margin
                                anchors.verticalCenter: parent.verticalCenter
                                size: ContactsTokens.avatarMyCard
                                name: ContactStore.hasMe ? ContactStore.me.name : ""
                                visible: ContactStore.hasMe
                            }
                            Rectangle {
                                x: KitTheme.margin
                                anchors.verticalCenter: parent.verticalCenter
                                width: ContactsTokens.avatarMyCard
                                height: width
                                radius: width / 2
                                visible: !ContactStore.hasMe
                                color: KitTheme.tertiaryFill
                                KitIcon { anchors.centerIn: parent; name: "person"; size: 30; color: KitTheme.secondaryLabel }
                            }
                            Column {
                                x: KitTheme.margin + ContactsTokens.avatarMyCard + KitTheme.spacing.m
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - KitTheme.margin - ContactsTokens.indexWidth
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
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: KitTheme.hairline
                                color: KitTheme.separator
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

        footer: Component {
            Item {
                width: list.width
                height: ContactStore.count > 0 ? countText.implicitHeight + 2 * KitTheme.spacing.xl : 0
                KitText {
                    id: countText
                    objectName: "contactCount"
                    visible: ContactStore.count > 0
                    anchors.centerIn: parent
                    text: ContactStore.count === 1 ? "1 Contact" : ContactStore.count + " Contacts"
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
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
                    rows.push({ text: "Share" }, { text: "Delete Contact", destructive: true })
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

    // Sticky header: the section of the topmost row, pinned under the bar, pushed up by the next
    // section's header.
    Rectangle {
        id: sticky
        objectName: "stickyHeader"
        readonly property real barY: page.barBottom
        property string letter: ""
        property real pushUp: 0
        function refresh() {
            const yTop = list.contentY + barY + 1
            let it = list.itemAt(KitTheme.margin, yTop)
            if (!it || it.model === undefined)
                it = list.itemAt(KitTheme.margin, yTop + ContactsTokens.sectionHeaderHeight)
            if (!it || it.model === undefined) {
                letter = ""
                return
            }
            const sec = it.model.section
            const first = list.itemAtIndex(ContactStore.indexOfSection(sec))
            // Only once the section's own header has scrolled under the bar.
            if (first && first.y - ContactsTokens.sectionHeaderHeight - list.contentY >= barY) {
                letter = ""
                return
            }
            letter = sec
            const nextIdx = ContactStore.sections.indexOf(sec) + 1
            const next = nextIdx < ContactStore.sections.length ? list.itemAtIndex(ContactStore.indexOfSection(ContactStore.sections[nextIdx])) : null
            const nextHeaderTop = next ? next.y - ContactsTokens.sectionHeaderHeight - list.contentY : 1e9
            pushUp = Math.min(0, nextHeaderTop - barY - height)
        }
        y: barY + pushUp
        width: parent.width
        height: ContactsTokens.sectionHeaderHeight
        visible: letter !== ""
        color: KitTheme.background
        KitText {
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            text: sticky.letter
            font.family: KitTheme.subheadline.family
            font.pixelSize: KitTheme.subheadline.pixelSize
            font.weight: Font.DemiBold
            color: KitTheme.secondaryLabel
        }
        Connections {
            target: list
            function onContentYChanged() { sticky.refresh() }
            function onCountChanged() { Qt.callLater(sticky.refresh) }
        }
    }

    Scrubber {
        id: scrubber
        anchors.right: parent.right
        availableHeight: page.height - page.barBottom - KitTheme.safeBottom
        y: page.barBottom + (availableHeight - height) / 2
        visible: !page.searching && page.pickNumber === "" && ContactStore.totalCount >= ContactsTokens.indexMinContacts
                 && ContactStore.sections.length > 1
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
        title: page.searching ? "No Results for “" + ContactStore.filter + "”" : "No contacts yet"
        message: page.searching ? "Check the spelling or try a new search." : "Add a contact, or import a .vcf file."
        actionText: page.searching ? "" : "New Contact"
        onAction: _edit().openNew()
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
            } else if (label === "Delete Contact") {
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
                _importSheet().openSheet()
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
    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _edit() {
        editLoader.active = true
        return editLoader.item
    }
    Loader {
        id: editLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: EditSheet {
            id: edit
            objectName: "listEdit"
            anchors.fill: parent
            // New contact: show its card after Done (4.4).
            onSaved: (uid) => {
                if (uid === "me" || uid === "")
                    return
                ContactStore.filter = ""
                page.openContact(uid)
            }
        }
    }
    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _importSheet() {
        importSheetLoader.active = true
        return importSheetLoader.item
    }
    Loader {
        id: importSheetLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: ImportSheet {
            id: importSheet
            anchors.fill: parent
            onFinished: (count, name) => {
                notice.title = count < 0 ? "Could not read " + name : (count === 1 ? "Imported 1 contact" : "Imported " + count + " contacts")
                notice.message = ""
                notice.present()
            }
        }
    }
}
