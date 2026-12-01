import QtQuick
import Tessera.Kit
import "Util.js" as Util

// One contact (spec 4.3): 120 pt avatar, name, subtitle, message / call / video / mail tiles,
// numbers, emails, addresses, birthday, notes (always, with a placeholder), then Send Message and
// Share Contact. Deleting lives in the edit sheet. `uid` "me" shows the owner's card.
Page {
    id: page
    objectName: "detailPage"
    // The name becomes the inline title once it has scrolled under the bar.
    title: displayName
    largeTitle: false
    backgroundColor: KitTheme.groupedBackground

    property string uid
    readonly property bool isMe: uid === "me"
    property var contact: ({})
    readonly property var phones: contact.phones || []
    readonly property var emails: contact.emails || []
    readonly property var addresses: contact.addresses || []
    readonly property string displayName: contact.name || ""
    readonly property string contactSubtitle: [contact.title, contact.org, contact.nickname ? "“" + contact.nickname + "”" : ""]
                                       .filter(function (s) { return s }).join(" · ")
    // 0..1: how far the inline title has faded in (1:1 with the scroll over 20 pt).
    readonly property real titleProgress: {
        // The name's bottom edge in page coordinates: the list content starts under the bar.
        const bottom = KitTheme.navBarHeight + head.y + nameLabel.y + nameLabel.height - page.scrollOffset
        return KitMotion.clamp((KitTheme.navBarHeight - bottom) / 20 + 1, 0, 1)
    }

    function reload() {
        const c = isMe ? ContactStore.me : ContactStore.contact(uid)
        if (!isMe && (!c || c.uid === undefined)) {
            if (stack && stack.currentPage === page)
                stack.pop()
            return
        }
        contact = c
    }
    // Opened by x-tessera-contact:<uid>?edit=1, or by "add to existing contact".
    function openEdit(extraPhone) {
        edit.openFor(contact, isMe)
        if (extraPhone)
            edit.appendPhone(extraPhone)
    }
    onUidChanged: reload()
    Component.onCompleted: {
        reload()
        // The Page's own inline title: fade it with the scroll instead of showing it at once.
        const t = _find(page, "inlineTitle")
        if (t)
            titleBinding.target = t
    }
    function _find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = _find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    Binding {
        id: titleBinding
        property: "opacity"
        value: page.titleProgress
        when: target !== null
    }
    Connections {
        target: ContactStore
        function onMeChanged() { if (page.isMe) page.reload() }
        function onTotalCountChanged() { page.reload() }
        function onChangedExternally() { page.reload() }
    }

    trailing: NavButton {
        objectName: "editButton"
        text: "Edit"
        onClicked: page.openEdit()
    }

    // Which kind of action the number / address chooser is for.
    property string _chooseKind: ""
    function act(kind, tile) {
        const list = kind === "mail" ? emails : phones
        if (list.length === 0)
            return
        if (list.length === 1) {
            _run(kind, list[0].value)
            return
        }
        // Several targets: a menu under the tile, one line per number / address.
        _chooseKind = kind
        chooser.popupFrom(tile, tile.width / 2, tile.height, list.map(function (e) {
            return { text: Util.typeLabel(e.type) + "  " + e.value }
        }))
    }
    function _run(kind, value) {
        ContactStore.openUri(kind === "call" ? Util.callUri(value) : kind === "message" ? Util.smsUri(value) : Util.mailUri(value))
    }
    function share() {
        const path = ContactStore.exportContact(page.uid)
        notice.title = path !== "" ? "Contact saved" : "Could not save"
        notice.message = path !== "" ? path : "The folder is not writable."
        notice.present()
    }
    function copy(text) {
        ContactStore.copyText(text)
        toast.show("Copied")
    }

    InsetGroupedList {
        id: list
        objectName: "detailList"
        anchors.fill: parent

        // Header: avatar, name, subtitle.
        Item {
            width: list.width
            height: head.height + 20
            Column {
                id: head
                width: parent.width
                topPadding: KitTheme.spacing.s
                Avatar {
                    objectName: "detailAvatar"
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: page.displayName
                    size: ContactsTokens.avatarCard
                }
                Item { width: 1; height: 14 }
                KitText {
                    id: nameLabel
                    objectName: "detailName"
                    width: parent.width - 2 * KitTheme.margin
                    anchors.horizontalCenter: parent.horizontalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: page.displayName
                    font: KitTheme.title1
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Item { width: 1; height: KitTheme.spacing.xs; visible: subtitleText.visible }
                KitText {
                    id: subtitleText
                    objectName: "detailSubtitle"
                    visible: text !== ""
                    width: parent.width - 2 * KitTheme.margin
                    anchors.horizontalCenter: parent.horizontalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: page.contactSubtitle
                    font: KitTheme.subheadline
                    color: KitTheme.secondaryLabel
                }
                KitText {
                    visible: page.isMe
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "My Card"
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                }
            }
        }

        // Quick actions: four equal tiles.
        Item {
            width: list.width
            height: ContactsTokens.tileHeight + KitTheme.spacing.xl
            Row {
                x: KitTheme.insetMargin
                width: parent.width - 2 * x
                spacing: ContactsTokens.tileGap
                readonly property real cell: (width - 3 * spacing) / 4
                QuickAction {
                    id: messageTile
                    objectName: "actionMessage"
                    width: parent.cell
                    text: "message"
                    iconPath: Util.chatPath
                    enabled: page.phones.length > 0
                    onClicked: page.act("message", messageTile)
                }
                QuickAction {
                    id: callTile
                    objectName: "actionCall"
                    width: parent.cell
                    text: "call"
                    iconPath: Util.phonePath
                    enabled: page.phones.length > 0
                    onClicked: page.act("call", callTile)
                }
                QuickAction {
                    objectName: "actionVideo"
                    width: parent.cell
                    text: "video"
                    iconPath: Util.videoPath
                    enabled: false            // no video calls yet
                }
                QuickAction {
                    id: mailTile
                    objectName: "actionMail"
                    width: parent.cell
                    text: "mail"
                    iconName: "mail"
                    enabled: page.emails.length > 0
                    onClicked: page.act("mail", mailTile)
                }
            }
        }

        ListSection {
            objectName: "phoneSection"
            visible: page.phones.length > 0
            Repeater {
                model: page.phones
                delegate: DetailRow {
                    id: dr
                    required property var modelData
                    objectName: "phoneRow"
                    label: Util.typeLabel(modelData.type)
                    value: modelData.value
                    actionable: true
                    onClicked: ContactStore.openUri(Util.callUri(modelData.value))
                    onLongPressed: (x, y) => rowMenu.openFor(dr, x, y, modelData.value, "call")
                }
            }
        }
        ListSection {
            objectName: "emailSection"
            visible: page.emails.length > 0
            Repeater {
                model: page.emails
                delegate: DetailRow {
                    id: dr
                    required property var modelData
                    objectName: "emailRow"
                    label: Util.typeLabel(modelData.type)
                    value: modelData.value
                    actionable: true
                    onClicked: ContactStore.openUri(Util.mailUri(modelData.value))
                    onLongPressed: (x, y) => rowMenu.openFor(dr, x, y, modelData.value, "mail")
                }
            }
        }
        ListSection {
            objectName: "addressSection"
            visible: page.addresses.length > 0
            Repeater {
                model: page.addresses
                delegate: DetailRow {
                    id: dr
                    required property var modelData
                    objectName: "addressRow"
                    label: Util.typeLabel(modelData.type)
                    value: Util.formatAddress(modelData)
                    onClicked: page.copy(Util.formatAddress(modelData))      // no maps app yet
                    onLongPressed: (x, y) => rowMenu.openFor(dr, x, y, Util.formatAddress(modelData), "address")
                }
            }
        }
        ListSection {
            objectName: "birthdaySection"
            visible: (page.contact.birthday || "") !== ""
            DetailRow {
                objectName: "birthdayRow"
                label: "birthday"
                value: ContactStore.formatBirthday(page.contact.birthday || "")
                onLongPressed: (x, y) => rowMenu.openFor(this, x, y, value, "text")
            }
        }
        // Notes: always there; empty shows a placeholder that opens the edit sheet.
        ListSection {
            objectName: "noteSection"
            DetailRow {
                objectName: "noteRow"
                label: "Notes"
                value: page.contact.note || ""
                placeholder: " "
                onClicked: if (value === "") page.openEdit()
                onLongPressed: (x, y) => { if (value !== "") rowMenu.openFor(this, x, y, value, "text") }
            }
        }
        ListSection {
            objectName: "actionGroup"
            visible: !page.isMe
            AccentRow {
                objectName: "sendMessageRow"
                visible: page.phones.length > 0
                text: "Send Message"
                onClicked: page.act("message", this)
            }
            AccentRow {
                objectName: "shareRow"
                text: "Share Contact"
                onClicked: page.share()
            }
        }
        Item { width: 1; height: KitTheme.spacing.l }
    }

    // A plain accent text row of the action group (44 pt).
    component AccentRow: Item {
        id: ar
        property string text
        property bool isLast: false
        property bool isFirst: false
        property real cornerRadius: 0
        signal clicked()
        width: parent ? parent.width : 320
        height: visible ? KitTheme.rowHeight : 0
        Accessible.role: Accessible.Button
        Accessible.name: text
        Rectangle {
            anchors.fill: parent
            topLeftRadius: ar.isFirst ? ar.cornerRadius : 0
            topRightRadius: ar.isFirst ? ar.cornerRadius : 0
            bottomLeftRadius: ar.isLast ? ar.cornerRadius : 0
            bottomRightRadius: ar.isLast ? ar.cornerRadius : 0
            color: KitTheme.pressedFill
            opacity: arArea.pressed ? 1 : 0
        }
        KitText {
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            text: ar.text
            color: KitTheme.accent
        }
        Rectangle {
            visible: !ar.isLast
            anchors.bottom: parent.bottom
            x: KitTheme.margin
            width: parent.width - x
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        MouseArea {
            id: arArea
            anchors.fill: parent
            onClicked: ar.clicked()
        }
    }

    ContextMenu {
        id: rowMenu
        objectName: "rowMenu"
        anchors.fill: parent
        property string text
        property string kind
        function openFor(item, x, y, value, k) {
            text = value
            kind = k
            const rows = [{ text: "Copy", icon: "copy" }]
            if (k === "call")
                rows.push({ text: "Call" }, { text: "Send Message" })
            if (k === "mail")
                rows.push({ text: "Write" })
            popupFrom(item, x, y, rows)
        }
        onTriggered: (i) => {
            const label = _active[i].text
            if (label === "Copy")
                page.copy(text)
            else if (label === "Call")
                ContactStore.openUri(Util.callUri(text))
            else if (label === "Send Message")
                ContactStore.openUri(Util.smsUri(text))
            else if (label === "Write")
                ContactStore.openUri(Util.mailUri(text))
        }
    }

    // Several numbers / addresses: one line each, under the tile.
    ContextMenu {
        id: chooser
        objectName: "numberChooser"
        anchors.fill: parent
        onTriggered: (i) => {
            const list = page._chooseKind === "mail" ? page.emails : page.phones
            page._run(page._chooseKind, list[i].value)
        }
    }
    Alert {
        id: notice
        objectName: "notice"
        anchors.fill: parent
    }
    Toast {
        id: toast
        anchors.fill: parent
    }
    EditSheet {
        id: edit
        anchors.fill: parent
        objectName: "cardEdit"
        onSaved: page.reload()
    }
}
