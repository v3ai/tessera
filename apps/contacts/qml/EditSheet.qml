import QtQuick
import Tessera.Kit
import "Util.js" as Util

// Create / edit sheet. Works on a copy of the contact map; Done writes it to the store.
//   EditSheet { id: edit; anchors.fill: parent; onSaved: (uid) => ... }
//   edit.openNew()  /  edit.openFor(ContactStore.contact(uid), false)  /  edit.openFor(ContactStore.me, true)
Sheet {
    id: sheet
    objectName: "editSheet"
    detents: ["large"]
    title: isNew ? "New Contact" : (isMe ? "My Card" : "Edit Contact")

    property bool isMe: false
    property var source: ({})
    readonly property bool isNew: !isMe && (source.uid === undefined || source.uid === "")

    property string given
    property string family
    property string company
    property string jobTitle
    property string note
    property bool hasBirthday: false
    property int bdMonth: 1
    property int bdDay: 1
    property int bdYear: 0              // 0 = no year

    readonly property bool canSave: given.trim() !== "" || family.trim() !== "" || company.trim() !== ""
        || _anyValue(phones) || _anyValue(emails)

    signal saved(string uid)
    signal deleteRequested()

    leading: NavButton {
        objectName: "editCancel"
        text: "Cancel"
        onClicked: sheet.dismiss()
    }
    trailing: NavButton {
        objectName: "editDone"
        text: "Done"
        bold: true
        enabled: sheet.canSave
        onClicked: sheet.commit()
    }

    ListModel { id: phones }
    ListModel { id: emails }
    ListModel { id: addresses }

    function _anyValue(model) {
        for (let i = 0; i < model.count; ++i)
            if (String(model.get(i).value).trim() !== "")
                return true
        return false
    }

    function _load(c, me) {
        isMe = me
        source = c
        let g = c.given || "", f = c.family || ""
        if (g === "" && f === "" && c.fn) {
            const s = Util.splitName(c.fn)
            g = s.given
            f = s.family
        }
        given = g
        family = f
        company = c.org || ""
        jobTitle = c.title || ""
        note = c.note || ""
        phones.clear()
        for (const p of (c.phones || []))
            phones.append({ type: p.type, value: p.value })
        emails.clear()
        for (const e of (c.emails || []))
            emails.append({ type: e.type, value: e.value })
        addresses.clear()
        for (const a of (c.addresses || []))
            addresses.append({ type: a.type, street: a.street, city: a.city, region: a.region, postcode: a.postcode, country: a.country })
        const b = Util.parseBirthday(c.birthday)
        hasBirthday = b !== null
        bdMonth = b ? b.month : 1
        bdDay = b ? b.day : 1
        bdYear = b ? b.year : 0
        form.contentY = form.originY
    }

    function openNew() {
        _load(ContactStore.blank(), false)
        present("large")
        focusTimer.restart()
    }
    function openFor(c, me) {
        _load(c, me)
        present("large")
    }

    function _collect(model, hasType) {
        const out = []
        for (let i = 0; i < model.count; ++i) {
            const r = model.get(i)
            out.push(hasType ? { type: r.type, value: r.value }
                             : { type: r.type, street: r.street, city: r.city, region: r.region, postcode: r.postcode, country: r.country })
        }
        return out
    }

    function commit() {
        if (!canSave)
            return
        const m = Object.assign({}, source)
        m.given = given.trim()
        m.family = family.trim()
        m.org = company.trim()
        m.title = jobTitle.trim()
        m.note = note.trim()
        m.phones = _collect(phones, true)
        m.emails = _collect(emails, true)
        m.addresses = _collect(addresses, false)
        m.birthday = hasBirthday ? Util.composeBirthday(bdMonth, bdDay, bdYear) : ""
        let uid
        if (isMe) {
            ContactStore.saveMe(m)
            uid = "me"
        } else {
            uid = ContactStore.save(m)
        }
        KitHaptics.notification(KitHaptics.Success)
        saved(uid)
        dismiss()
    }

    // Which list the open label picker edits.
    property var _pick: null
    ActionSheet {
        id: typePicker
        objectName: "typePicker"
        anchors.fill: parent
        z: 10               // above the form while it still sits in the sheet (it moves to the window overlay when shown)
        title: "Label"
        actions: {
            const out = []
            const types = sheet._pick && sheet._pick.kind === "address" ? ContactStore.addressTypes() : ContactStore.phoneTypes()
            for (const t of types)
                out.push({ text: Util.typeLabel(t) })
            return out
        }
        onTriggered: (i) => {
            const types = sheet._pick.kind === "address" ? ContactStore.addressTypes() : ContactStore.phoneTypes()
            sheet._pick.model.setProperty(sheet._pick.index, "type", types[i])
        }
    }
    function pickType(kind, model, index) {
        _pick = { kind: kind, model: model, index: index }
        typePicker.present()
    }

    Timer {
        id: focusTimer
        interval: 420
        onTriggered: firstName.focusField()
    }

    InsetGroupedList {
        id: form
        objectName: "editForm"
        anchors.fill: parent
        // KitIcon's curve-rendered shapes ignore the Flickable clip and would paint over the
        // sheet header while scrolling; rendering the list into a layer clips them too.
        layer.enabled: true
        topPadding: KitTheme.spacing.xs
        bottomPadding: KitTheme.safeBottom + KitTheme.spacing.xxxl

        ListSection {
            FormField {
                id: firstName
                objectName: "fieldGiven"
                placeholder: "First name"
                text: sheet.given
                onEdited: (t) => sheet.given = t
            }
            FormField {
                objectName: "fieldFamily"
                placeholder: "Last name"
                text: sheet.family
                onEdited: (t) => sheet.family = t
            }
            FormField {
                objectName: "fieldCompany"
                placeholder: "Company"
                text: sheet.company
                onEdited: (t) => sheet.company = t
            }
            FormField {
                objectName: "fieldJobTitle"
                placeholder: "Job title"
                text: sheet.jobTitle
                onEdited: (t) => sheet.jobTitle = t
            }
        }

        ListSection {
            Repeater {
                model: phones
                delegate: FormField {
                    required property int index
                    required property string type
                    required property string value
                    objectName: "phoneField" + index
                    removable: true
                    typeText: Util.typeLabel(type)
                    placeholder: "Phone"
                    inputHints: Qt.ImhDialableCharactersOnly
                    text: value
                    onEdited: (t) => phones.setProperty(index, "value", t)
                    onRemoveClicked: phones.remove(index)
                    onTypeClicked: sheet.pickType("phone", phones, index)
                }
            }
            AddRow {
                objectName: "addPhone"
                text: "add phone"
                onClicked: phones.append({ type: phones.count === 0 ? "mobile" : "home", value: "" })
            }
        }

        ListSection {
            Repeater {
                model: emails
                delegate: FormField {
                    required property int index
                    required property string type
                    required property string value
                    objectName: "emailField" + index
                    removable: true
                    typeText: Util.typeLabel(type)
                    placeholder: "Email"
                    inputHints: Qt.ImhEmailCharactersOnly
                    text: value
                    onEdited: (t) => emails.setProperty(index, "value", t)
                    onRemoveClicked: emails.remove(index)
                    onTypeClicked: sheet.pickType("email", emails, index)
                }
            }
            AddRow {
                objectName: "addEmail"
                text: "add email"
                onClicked: emails.append({ type: emails.count === 0 ? "home" : "work", value: "" })
            }
        }

        // One section per address: the five lines belong together.
        Column {
            width: form.width
            spacing: 0
            Repeater {
                model: addresses
                delegate: ListSection {
                    id: sec
                    required property int index
                    required property string type
                    required property string street
                    required property string city
                    required property string region
                    required property string postcode
                    required property string country
                    AddressForm {
                        objectName: "addressForm" + sec.index
                        type: sec.type
                        street: sec.street
                        city: sec.city
                        region: sec.region
                        postcode: sec.postcode
                        country: sec.country
                        onChanged: (key, value) => addresses.setProperty(sec.index, key, value)
                        onRemoveClicked: addresses.remove(sec.index)
                        onTypeClicked: sheet.pickType("address", addresses, sec.index)
                    }
                }
            }
        }
        ListSection {
            AddRow {
                objectName: "addAddress"
                text: "add address"
                onClicked: addresses.append({ type: "home", street: "", city: "", region: "", postcode: "", country: "" })
            }
        }

        ListSection {
            AddRow {
                objectName: "addBirthday"
                visible: !sheet.hasBirthday
                text: "add birthday"
                onClicked: {
                    sheet.hasBirthday = true
                    sheet.bdMonth = 1
                    sheet.bdDay = 1
                    sheet.bdYear = 0
                }
            }
            ListRow {
                objectName: "bdMonthRow"
                visible: sheet.hasBirthday
                title: "Month"
                value: Util.monthNames[sheet.bdMonth - 1]
                selectable: false
                Stepper {
                    objectName: "bdMonthStepper"
                    from: 1
                    to: 12
                    value: sheet.bdMonth
                    onValueModified: sheet.bdMonth = value
                }
            }
            ListRow {
                objectName: "bdDayRow"
                visible: sheet.hasBirthday
                title: "Day"
                value: String(Math.min(sheet.bdDay, Util.daysIn(sheet.bdMonth, sheet.bdYear)))
                selectable: false
                Stepper {
                    objectName: "bdDayStepper"
                    from: 1
                    to: Util.daysIn(sheet.bdMonth, sheet.bdYear)
                    value: Math.min(sheet.bdDay, to)
                    onValueModified: sheet.bdDay = value
                }
            }
            ListRow {
                objectName: "bdYearToggle"
                visible: sheet.hasBirthday
                title: "Include year"
                showSwitch: true
                checked: sheet.bdYear > 0
                onToggled: (on) => sheet.bdYear = on ? 1990 : 0
            }
            FormField {
                objectName: "bdYearField"
                visible: sheet.hasBirthday && sheet.bdYear > 0
                label: "Year"
                placeholder: "1990"
                inputHints: Qt.ImhDigitsOnly
                text: String(sheet.bdYear)
                onEdited: (t) => {
                    const y = parseInt(t, 10)
                    if (y >= 1 && y <= 9999)
                        sheet.bdYear = y
                }
            }
            ListRow {
                objectName: "bdRemove"
                visible: sheet.hasBirthday
                title: "Remove birthday"
                destructive: true
                onClicked: sheet.hasBirthday = false
            }
        }

        ListSection {
            NoteField {
                objectName: "fieldNote"
                text: sheet.note
                onEdited: (t) => sheet.note = t
            }
        }

        ListSection {
            visible: !sheet.isNew && !sheet.isMe
            ListRow {
                objectName: "editDelete"
                title: "Delete Contact"
                destructive: true
                onClicked: sheet.deleteRequested()
            }
        }
    }
}
