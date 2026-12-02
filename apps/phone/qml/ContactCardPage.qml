import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// The contact card (spec 4.3 + 3.6), the Contacts app's card drawn by Phone: avatar, name,
// message / call / video / mail tiles, a "Recent calls" group when opened from Recents, the
// fields, and Phone's actions (favorites, message, share). An unknown number gets the
// Unknown-number card: the number as the title and Create New / Add to Existing Contact.
// Contacts owns editing: "Edit" opens it on this card.
Page {
    id: page
    objectName: "contactCard"
    property var app: null
    property string uid
    property string number
    property var calls: []                   // the Recents row's calls (newest first), or []
    largeTitle: false
    title: ""
    backgroundColor: KitTheme.groupedBackground

    property int revision: 0                 // bumped when favorites change
    Connections {
        target: page.app ? page.app.favorites : null
        function onCountChanged() { page.revision++ }
    }
    readonly property var contact: {
        if (!app)
            return ({})
        app.contacts.revision
        if (uid !== "") {
            const c = app.contactByUid(uid)
            if (c.uid !== undefined)
                return c
        }
        const m = number !== "" ? app.lookup(number) : ({})
        return m.uid ? app.contactByUid(m.uid) : ({})
    }
    readonly property bool known: contact.uid !== undefined
    readonly property bool isMe: known && contact.uid === "me"
    readonly property string displayName: known ? contact.name : Fmt.formatNumber(number)
    readonly property var numbers: known ? contact.numbers : (number !== "" ? [{ label: "", number: number }] : [])
    readonly property var emails: known ? contact.emails : []
    readonly property string subtitleLine: {
        if (!known)
            return ""
        const parts = []
        for (const p of [contact.org, contact.title, contact.nickname])
            if (p)
                parts.push(p)
        return parts.join(" · ")
    }
    readonly property string favNumber: numbers.length > 0 ? numbers[0].number : ""
    readonly property bool isFavorite: { revision; return app && favNumber !== "" ? app.favorites.contains(favNumber) : false }

    trailing: NavButton {
        objectName: "cardEdit"
        visible: page.known
        text: "Edit"
        onClicked: page.app.links.open("x-tessera-contact:" + page.contact.uid + "?edit=1")
    }

    // Inline title: fades in (1:1 with the scroll, over 20 pt) once the name is under the bar.
    KitText {
        objectName: "cardInlineTitle"
        parent: page
        z: 20
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.safeTop + (KitTheme.navBarHeight - height) / 2
        width: Math.min(implicitWidth, page.width - 2 * 100)
        text: page.displayName
        font: KitTheme.headline
        opacity: KitMotion.clamp((page.scrollOffset - nameText.y - list.topPadding) / 20, 0, 1)
    }

    function call(n) { app.call(n) }
    function message(n) { app.links.open(app.links.smsUri(n)) }
    function toast(text) {
        toastText.text = text
        toastBox.shown = true
        toastTimer.restart()
    }
    function birthdayText(b) {
        if (!b)
            return ""
        const noYear = b.startsWith("--")
        const parts = (noYear ? b.slice(2) : b).split("-")
        const d = noYear ? new Date(2000, Number(parts[0]) - 1, Number(parts[1]))
                         : new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
        return d.toLocaleDateString(Qt.locale(), noYear ? "d MMMM" : "d MMMM yyyy")
    }
    function vcard() {
        const c = contact
        const lines = ["BEGIN:VCARD", "VERSION:4.0", "FN:" + c.name, "N:" + (c.family || "") + ";" + (c.given || "") + ";;;"]
        if (c.org)
            lines.push("ORG:" + c.org)
        for (const n of c.numbers)
            lines.push("TEL;TYPE=" + (n.label === "mobile" ? "cell" : n.label) + ":" + n.number)
        for (const e of c.emails)
            lines.push("EMAIL;TYPE=" + e.label + ":" + e.value)
        lines.push("END:VCARD")
        return lines.join("\r\n") + "\r\n"
    }

    InsetGroupedList {
        id: list
        objectName: "cardList"
        anchors.fill: parent

        // ---- header: avatar, name, subtitle, tiles
        Item {
            id: head
            width: list.width
            height: tiles.y + tiles.height + 20
            PersonAvatar {
                id: avatar
                objectName: "cardAvatar"
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                size: PhoneTokens.cardAvatar
                name: page.known ? page.contact.name : ""
                given: page.known ? page.contact.given : ""
                family: page.known ? page.contact.family : ""
            }
            KitText {
                id: nameText
                objectName: "cardName"
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                y: avatar.y + avatar.height + 14
                text: page.displayName
                font: KitTheme.title1
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            KitText {
                id: subText
                objectName: "cardSubtitle"
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                y: nameText.y + nameText.height + 4
                height: text !== "" ? implicitHeight : 0
                text: page.subtitleLine
                font: KitTheme.subheadline
                color: KitTheme.secondaryLabel
                horizontalAlignment: Text.AlignHCenter
            }
            Row {
                id: tiles
                objectName: "cardTiles"
                x: KitTheme.margin
                y: subText.y + subText.height + 20
                spacing: PhoneTokens.tileGap
                readonly property real tileW: (head.width - 2 * KitTheme.margin - 3 * spacing) / 4
                ActionTile {
                    id: messageTile
                    objectName: "tileMessage"
                    width: tiles.tileW
                    text: "message"
                    glyph: Glyphs.message
                    enabled: page.numbers.length > 0
                    onClicked: page.numbers.length === 1 ? page.message(page.numbers[0].number)
                                                         : page.chooseNumber(messageTile, "message")
                }
                ActionTile {
                    id: callTile
                    objectName: "tileCall"
                    width: tiles.tileW
                    text: "call"
                    glyph: Glyphs.phone
                    enabled: page.numbers.length > 0
                    onClicked: page.numbers.length === 1 ? page.call(page.numbers[0].number)
                                                         : page.chooseNumber(callTile, "call")
                }
                ActionTile {
                    objectName: "tileVideo"
                    width: tiles.tileW
                    text: "video"
                    glyph: Glyphs.video
                    enabled: false           // no video calls yet
                }
                ActionTile {
                    id: mailTile
                    objectName: "tileMail"
                    width: tiles.tileW
                    text: "mail"
                    glyph: Glyphs.mail
                    enabled: page.emails.length > 0
                    onClicked: page.app.links.open("mailto:" + page.emails[0].value)
                }
            }
        }

        // ---- the calls of the Recents row
        ListSection {
            objectName: "recentCallsGroup"
            visible: page.calls.length > 0
            Item {
                id: callsBlock
                property bool isLast: true
                width: parent ? parent.width : 0
                height: callsCol.height + 2 * KitTheme.spacing.m
                Column {
                    id: callsCol
                    x: KitTheme.margin
                    y: KitTheme.spacing.m
                    width: parent.width - 2 * KitTheme.margin
                    spacing: KitTheme.spacing.xs
                    KitText {
                        objectName: "recentCallsDay"
                        text: page.calls.length > 0 ? Fmt.day(page.calls[0].time, new Date(), Qt.locale()) : ""
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.subheadline.pixelSize
                        font.weight: Font.DemiBold
                    }
                    Repeater {
                        model: page.calls
                        delegate: Item {
                            required property var modelData
                            required property int index
                            objectName: "recentCall" + index
                            width: callsCol.width
                            height: kindText.implicitHeight
                            readonly property color ink: modelData.direction === "missed" ? KitTheme.red : KitTheme.label
                            KitText {
                                width: 64
                                text: Fmt.time(modelData.time, Qt.locale())
                                font: KitTheme.subheadline
                                color: parent.ink
                            }
                            KitText {
                                id: kindText
                                objectName: "recentCallKind"
                                x: 72
                                width: parent.width - x - 110
                                text: Fmt.kind(modelData)
                                font: KitTheme.subheadline
                                color: parent.ink
                            }
                            KitText {
                                anchors.right: parent.right
                                width: Math.min(implicitWidth, 110)
                                horizontalAlignment: Text.AlignRight
                                text: modelData.duration > 0 ? Fmt.duration(modelData.duration) : ""
                                font: KitTheme.subheadline
                                color: KitTheme.secondaryLabel
                            }
                        }
                    }
                }
            }
        }

        // ---- numbers
        ListSection {
            objectName: "numbersGroup"
            visible: page.numbers.length > 0
            Repeater {
                model: page.numbers
                delegate: FieldRow {
                    required property var modelData
                    required property int index
                    objectName: "cardNumber" + index
                    label: modelData.label !== "" ? modelData.label : "phone"
                    value: page.known ? modelData.number : Fmt.formatNumber(modelData.number)
                    accent: true
                    onClicked: page.call(modelData.number)
                    onLongPressed: (x, y) => page.valueMenu(this, x, y, modelData.number, true)
                }
            }
        }
        ListSection {
            objectName: "emailsGroup"
            visible: page.emails.length > 0
            Repeater {
                model: page.emails
                delegate: FieldRow {
                    required property var modelData
                    required property int index
                    objectName: "cardEmail" + index
                    label: modelData.label
                    value: modelData.value
                    accent: true
                    onClicked: page.app.links.open("mailto:" + modelData.value)
                    onLongPressed: (x, y) => page.valueMenu(this, x, y, modelData.value, false)
                }
            }
        }
        ListSection {
            objectName: "addressesGroup"
            visible: page.known && page.contact.addresses.length > 0
            Repeater {
                model: page.known ? page.contact.addresses : []
                delegate: FieldRow {
                    required property var modelData
                    required property int index
                    objectName: "cardAddress" + index
                    label: modelData.label
                    value: modelData.value
                    onClicked: { page.app.links.copy(modelData.value); page.toast("Copied") }
                    onLongPressed: (x, y) => page.valueMenu(this, x, y, modelData.value, false)
                }
            }
        }
        ListSection {
            objectName: "birthdayGroup"
            visible: page.known && page.contact.birthday !== ""
            FieldRow {
                objectName: "cardBirthday"
                label: "birthday"
                value: page.known ? page.birthdayText(page.contact.birthday) : ""
                onLongPressed: (x, y) => page.valueMenu(this, x, y, value, false)
            }
        }
        ListSection {
            objectName: "notesGroup"
            visible: page.known
            FieldRow {
                objectName: "cardNotes"
                label: "Notes"
                value: page.known && page.contact.note !== "" ? page.contact.note : "Add Notes"
                placeholder: !page.known || page.contact.note === ""
                onClicked: if (placeholder) page.app.links.open("x-tessera-contact:" + page.contact.uid + "?edit=1")
                onLongPressed: (x, y) => { if (!placeholder) page.valueMenu(this, x, y, value, false) }
            }
        }

        // ---- actions
        ListSection {
            objectName: "actionsGroup"
            visible: page.known
            FieldRow {
                objectName: "sendMessage"
                visible: page.numbers.length > 0
                value: "Send Message"
                accent: true
                onClicked: page.numbers.length === 1 ? page.message(page.numbers[0].number)
                                                     : page.chooseNumber(messageTile, "message")
            }
            FieldRow {
                objectName: "shareContact"
                value: "Share Contact"
                accent: true
                onClicked: { page.app.links.copy(page.vcard()); page.toast("Contact copied") }
            }
            FieldRow {
                objectName: "favoriteToggle"
                visible: page.numbers.length > 0 && !page.isMe
                value: page.isFavorite ? "Remove from Favorites" : "Add to Favorites"
                valueColor: page.isFavorite ? KitTheme.red : KitTheme.accent
                onClicked: {
                    if (page.isFavorite)
                        page.app.favorites.removeNumber(page.favNumber)
                    else
                        page.app.favorites.add(page.contact.uid, page.contact.name, page.favNumber, page.numbers[0].label, "call")
                    KitHaptics.notification(KitHaptics.Success)
                }
            }
        }
        ListSection {
            objectName: "unknownGroup"
            visible: !page.known && page.number !== ""
            FieldRow {
                objectName: "createContact"
                value: "Create New Contact"
                accent: true
                onClicked: page.app.links.open(page.app.links.contactUri("new", page.number))
            }
            FieldRow {
                objectName: "addToContact"
                value: "Add to Existing Contact"
                accent: true
                onClicked: page.app.links.open(page.app.links.contactUri("add", page.number))
            }
        }
    }

    // ----- menus
    property string _value: ""
    property bool _valueIsNumber: false
    function valueMenu(item, x, y, value, isNumber) {
        _value = value
        _valueIsNumber = isNumber
        menu.popupFrom(item, x, y, isNumber ? [{ text: "Copy", icon: "copy" }, { text: "Send Message" }, { text: "Call" }]
                                            : [{ text: "Copy", icon: "copy" }])
    }
    property string _chooseFor: ""
    function chooseNumber(tile, what) {
        _chooseFor = what
        const rows = []
        for (const n of numbers)
            rows.push({ text: n.label + "  " + n.number })
        numberMenu.popupFrom(tile, tile.width / 2, tile.height, rows)
    }
    ContextMenu {
        id: menu
        objectName: "valueMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            if (i === 0) {
                page.app.links.copy(page._value)
                page.toast("Copied")
            } else if (i === 1) {
                page.message(page._value)
            } else {
                page.call(page._value)
            }
        }
    }
    ContextMenu {
        id: numberMenu
        objectName: "numberChooser"
        anchors.fill: parent
        onTriggered: (i) => {
            const n = page.numbers[i].number
            if (page._chooseFor === "message")
                page.message(n)
            else
                page.call(n)
        }
    }

    // ----- toast ("Copied")
    Rectangle {
        id: toastBox
        objectName: "toast"
        property bool shown: false
        parent: page
        z: 30
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.height - KitTheme.safeBottom - height - KitTheme.spacing.xxl
        width: toastText.implicitWidth + 2 * KitTheme.spacing.l
        height: toastText.implicitHeight + 2 * KitTheme.spacing.s
        radius: height / 2
        color: KitTheme.chromeFill
        border.color: KitTheme.separator
        border.width: KitTheme.hairline
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
        KitText {
            id: toastText
            anchors.centerIn: parent
            font: KitTheme.subheadline
        }
        Timer {
            id: toastTimer
            interval: 1400
            onTriggered: toastBox.shown = false
        }
    }
}
