import QtQuick
import Tessera.Kit
import "Util.js" as Util

// One contact: avatar, quick actions, numbers, emails, addresses, birthday, notes.
// `uid` "me" shows the owner's card.
Page {
    id: page
    objectName: "detailPage"
    title: ""
    largeTitle: false

    property string uid
    readonly property bool isMe: uid === "me"
    property var contact: ({})
    readonly property var phones: contact.phones || []
    readonly property var emails: contact.emails || []
    readonly property var addresses: contact.addresses || []
    readonly property string displayName: contact.name || ""

    function reload() {
        const c = isMe ? ContactStore.me : ContactStore.contact(uid)
        if (!isMe && (!c || c.uid === undefined)) {
            if (stack && stack.currentPage === page)
                stack.pop()
            return
        }
        contact = c
    }
    onUidChanged: reload()
    Component.onCompleted: reload()
    Connections {
        target: ContactStore
        function onMeChanged() { if (page.isMe) page.reload() }
        function onTotalCountChanged() { page.reload() }
        function onChangedExternally() { page.reload() }
    }

    trailing: NavButton {
        objectName: "editButton"
        text: "Edit"
        onClicked: edit.openFor(page.contact, page.isMe)
    }

    // Which kind of action the number / address chooser is for.
    property string _chooseKind: ""
    function act(kind) {
        const list = kind === "mail" ? emails : phones
        if (list.length === 0)
            return
        if (list.length === 1) {
            _run(kind, list[0].value)
            return
        }
        _chooseKind = kind
        chooser.actions = list.map(function (e) { return { text: Util.typeLabel(e.type) + "  " + e.value } })
        chooser.present()
    }
    function _run(kind, value) {
        ContactStore.openUri(kind === "call" ? Util.phoneUri(value) : kind === "message" ? Util.smsUri(value) : Util.mailUri(value))
    }

    InsetGroupedList {
        id: list
        objectName: "detailList"
        anchors.fill: parent

        // Header: avatar, name, organisation.
        Item {
            width: list.width
            height: head.height + KitTheme.spacing.l
            Column {
                id: head
                width: parent.width
                spacing: KitTheme.spacing.s
                Avatar {
                    objectName: "detailAvatar"
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: page.displayName
                    size: 96
                }
                KitText {
                    objectName: "detailName"
                    width: parent.width - 2 * KitTheme.margin
                    anchors.horizontalCenter: parent.horizontalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: page.displayName
                    font: KitTheme.title1
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                KitText {
                    objectName: "detailSubtitle"
                    visible: text !== ""
                    width: parent.width - 2 * KitTheme.margin
                    anchors.horizontalCenter: parent.horizontalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: [page.contact.title, page.contact.org].filter(function (s) { return s }).join(", ")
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

        // Quick actions.
        Item {
            width: list.width
            height: 62 + KitTheme.spacing.xl
            Row {
                x: KitTheme.insetMargin
                width: parent.width - 2 * x
                spacing: KitTheme.spacing.s
                readonly property real cell: (width - 2 * spacing) / 3
                QuickAction {
                    objectName: "actionMessage"
                    width: parent.cell
                    text: "message"
                    iconPath: Util.chatPath
                    enabled: page.phones.length > 0
                    onClicked: page.act("message")
                }
                QuickAction {
                    objectName: "actionCall"
                    width: parent.cell
                    text: "call"
                    iconPath: Util.phonePath
                    enabled: page.phones.length > 0
                    onClicked: page.act("call")
                }
                QuickAction {
                    objectName: "actionMail"
                    width: parent.cell
                    text: "mail"
                    iconName: "mail"
                    enabled: page.emails.length > 0
                    onClicked: page.act("mail")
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
                    onClicked: ContactStore.openUri(Util.phoneUri(modelData.value))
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
                    onLongPressed: (x, y) => rowMenu.openFor(dr, x, y, Util.formatAddress(modelData), "address")
                }
            }
        }
        ListSection {
            objectName: "extraSection"
            visible: extraNickname.visible || extraBirthday.visible
            DetailRow {
                id: extraNickname
                objectName: "nicknameRow"
                visible: (page.contact.nickname || "") !== ""
                label: "Nickname"
                value: page.contact.nickname || ""
            }
            DetailRow {
                id: extraBirthday
                objectName: "birthdayRow"
                visible: (page.contact.birthday || "") !== ""
                label: "Birthday"
                value: ContactStore.formatBirthday(page.contact.birthday || "")
            }
        }
        ListSection {
            objectName: "noteSection"
            visible: (page.contact.note || "") !== ""
            DetailRow {
                objectName: "noteRow"
                label: "Notes"
                value: page.contact.note || ""
            }
        }
        ListSection {
            visible: !page.isMe
            ListRow {
                objectName: "shareRow"
                title: "Share Contact"
                onClicked: {
                    const path = ContactStore.exportContact(page.uid)
                    notice.title = path !== "" ? "Contact saved" : "Could not save"
                    notice.message = path !== "" ? path : "The folder is not writable."
                    notice.present()
                }
            }
        }
        ListSection {
            visible: !page.isMe
            ListRow {
                objectName: "deleteRow"
                title: "Delete Contact"
                destructive: true
                onClicked: confirmDelete.present()
            }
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
                rows.unshift({ text: "Call" }, { text: "Message" })
            if (k === "mail")
                rows.unshift({ text: "Write" })
            popupFrom(item, x, y, rows)
        }
        onTriggered: (i) => {
            const label = _active[i].text
            if (label === "Copy")
                ContactStore.copyText(text)
            else if (label === "Call")
                ContactStore.openUri(Util.phoneUri(text))
            else if (label === "Message")
                ContactStore.openUri(Util.smsUri(text))
            else if (label === "Write")
                ContactStore.openUri(Util.mailUri(text))
        }
    }

    ActionSheet {
        id: chooser
        objectName: "numberChooser"
        anchors.fill: parent
        title: page._chooseKind === "mail" ? "Choose address" : "Choose number"
        onTriggered: (i) => {
            const list = page._chooseKind === "mail" ? page.emails : page.phones
            page._run(page._chooseKind, list[i].value)
        }
    }
    ActionSheet {
        id: confirmDelete
        objectName: "confirmDelete"
        anchors.fill: parent
        title: "Delete " + page.displayName + "?"
        actions: [{ text: "Delete Contact", destructive: true }]
        onTriggered: (i) => {
            KitHaptics.notification(KitHaptics.Warning)
            ContactStore.remove(page.uid)       // the page pops itself when the contact disappears
        }
    }
    Alert {
        id: notice
        objectName: "notice"
        anchors.fill: parent
    }
    EditSheet {
        id: edit
        anchors.fill: parent
        onSaved: page.reload()
        onDeleteRequested: { edit.dismiss(); confirmDelete.present() }
    }
}
