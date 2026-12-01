import QtQuick
import Tessera.Kit
import "Util.js" as Util

// Create / edit sheet (spec 4.4). Works on a copy of the contact map; Done writes it to the store.
//   EditSheet { id: edit; anchors.fill: parent; onSaved: (uid) => ... }
//   edit.openNew({ tel, name })  /  edit.openFor(ContactStore.contact(uid), false)  /  edit.openFor(ContactStore.me, true)
// With unsaved changes neither Cancel nor a drag down closes it: an action sheet asks
// "Discard Changes" / "Keep Editing". Return in a field moves to the next one.
Sheet {
    id: sheet
    objectName: "editSheet"
    detents: ["large"]
    title: isNew ? "New Contact" : (isMe ? "My Card" : "")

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

    readonly property bool hasContent: given.trim() !== "" || family.trim() !== "" || company.trim() !== ""
        || (_rev, _anyValue(phones) || _anyValue(emails))
    // Edits since opening: compared with the snapshot taken when the sheet was filled.
    property int _rev: 0
    property string _snapshot: ""
    readonly property bool dirty: (_rev, given, family, company, jobTitle, note, hasBirthday, bdMonth, bdDay, bdYear,
                                   _snapshot !== "" && JSON.stringify(_state()) !== _snapshot)
    // New: anything to save. Edit: something changed (and it is not emptied out).
    readonly property bool canSave: hasContent && (isNew || dirty)
    property bool _closing: false

    function _state() {
        return [given, family, company, jobTitle, note, hasBirthday ? Util.composeBirthday(bdMonth, bdDay, bdYear) : "",
                _collect(phones, true), _collect(emails, true), _collect(addresses, false)]
    }
    function _touch() { ++_rev }
    Connections { target: phones; function onDataChanged() { sheet._touch() } function onCountChanged() { sheet._touch() } }
    Connections { target: emails; function onDataChanged() { sheet._touch() } function onCountChanged() { sheet._touch() } }
    Connections { target: addresses; function onDataChanged() { sheet._touch() } function onCountChanged() { sheet._touch() } }

    // Close without asking (after Done, Discard or a delete).
    function close() {
        _closing = true
        dismiss()
        _closing = false
    }
    // Cancel / drag down: ask first when there are changes.
    function requestCancel() {
        if (dirty && !discardSheet.presented)
            discardSheet.present()
        else if (!dirty)
            close()
    }
    onDismissed: {
        if (_closing || !dirty)
            return
        // Dragged down with unsaved changes: back up, and ask.
        present("large")
        discardSheet.present()
    }

    signal saved(string uid)
    signal deleteRequested()            // kept for callers; the sheet confirms and deletes itself
    signal deleted(string uid)

    leading: NavButton {
        objectName: "editCancel"
        text: "Cancel"
        onClicked: sheet.requestCancel()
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
        _snapshot = JSON.stringify(_state())
        ++_rev
    }

    // `prefill`: { tel, name } from x-tessera-contact:new (both optional).
    function openNew(prefill) {
        _load(ContactStore.blank(), false)
        const p = prefill || {}
        if (p.name) {
            const n = Util.splitName(p.name)
            given = n.given
            family = n.family
        }
        if (p.tel)
            phones.append({ type: "mobile", value: p.tel })
        present("large")
        focusTimer.restart()
    }
    // Adds a number to the open sheet (x-tessera-contact:add, "Add to Contacts").
    function appendPhone(n) {
        phones.append({ type: _nextType(phones, ["mobile", "home", "work", "other"]), value: n })
    }
    function _nextType(model, order) {
        const used = []
        for (let i = 0; i < model.count; ++i)
            used.push(model.get(i).type)
        for (const t of order)
            if (used.indexOf(t) < 0)
                return t
        return order[order.length - 1]
    }
    function _addAndFocus(model, order, prefix) {
        model.append({ type: _nextType(model, order), value: "" })
        const name = prefix + (model.count - 1)
        Qt.callLater(() => {
            const f = _findField(form, name)
            if (f)
                f.focusField()
        })
    }
    function _findField(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = _findField(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    // Return in a field: the next visible text field of the form, top to bottom.
    function focusNext(from) {
        const all = []
        const walk = (it) => {
            if (!it.visible)
                return
            if (it.focusField !== undefined && it.input !== undefined)
                all.push(it)
            for (let i = 0; i < it.children.length; ++i)
                walk(it.children[i])
        }
        walk(form.contentItem)
        all.sort((a, b) => a.mapToItem(form.contentItem, 0, 0).y - b.mapToItem(form.contentItem, 0, 0).y)
        const i = all.indexOf(from)
        if (i >= 0 && i + 1 < all.length)
            all[i + 1].focusField()
        else
            from.input.focus = false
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
        close()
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

    ActionSheet {
        id: discardSheet
        objectName: "discardSheet"
        anchors.fill: parent
        z: 10
        actions: [{ text: "Discard Changes", destructive: true }]
        cancelText: "Keep Editing"
        onTriggered: (i) => sheet.close()
    }
    ActionSheet {
        id: confirmDelete
        objectName: "confirmDeleteContact"
        anchors.fill: parent
        z: 10
        actions: [{ text: "Delete Contact", destructive: true }]
        onTriggered: (i) => {
            KitHaptics.notification(KitHaptics.Warning)
            const uid = sheet.source.uid
            sheet.close()
            ContactStore.remove(uid)            // the card pops itself when the contact disappears
            sheet.deleted(uid)
        }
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
        // No layer here: a layered list renders solid black on the software renderer. The form's
        // own glyphs are FormGlyphs (geometry renderer, clipped by the list).
        topPadding: KitTheme.spacing.xs
        bottomPadding: KitTheme.safeBottom + KitTheme.spacing.xxxl

        ListSection {
            FormField {
                id: firstName
                objectName: "fieldGiven"
                placeholder: "First name"
                contentType: "name"
                text: sheet.given
                onEdited: (t) => sheet.given = t
                onAccepted: sheet.focusNext(this)
            }
            FormField {
                objectName: "fieldFamily"
                placeholder: "Last name"
                contentType: "name"
                text: sheet.family
                onEdited: (t) => sheet.family = t
                onAccepted: sheet.focusNext(this)
            }
            FormField {
                objectName: "fieldCompany"
                placeholder: "Company"
                contentType: "name"
                text: sheet.company
                onEdited: (t) => sheet.company = t
                onAccepted: sheet.focusNext(this)
            }
            FormField {
                objectName: "fieldJobTitle"
                placeholder: "Job title"
                text: sheet.jobTitle
                onEdited: (t) => sheet.jobTitle = t
                onAccepted: sheet.focusNext(this)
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
                    contentType: "phone"
                    text: value
                    onEdited: (t) => phones.setProperty(index, "value", t)
                    onAccepted: sheet.focusNext(this)
                    onRemoveClicked: phones.remove(index)
                    onTypeClicked: sheet.pickType("phone", phones, index)
                }
            }
            AddRow {
                objectName: "addPhone"
                text: "add phone"
                onClicked: sheet._addAndFocus(phones, ["mobile", "home", "work", "other"], "phoneField")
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
                    contentType: "email"
                    text: value
                    onEdited: (t) => emails.setProperty(index, "value", t)
                    onAccepted: sheet.focusNext(this)
                    onRemoveClicked: emails.remove(index)
                    onTypeClicked: sheet.pickType("email", emails, index)
                }
            }
            AddRow {
                objectName: "addEmail"
                text: "add email"
                onClicked: sheet._addAndFocus(emails, ["home", "work", "other"], "emailField")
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
                contentType: "digits"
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
                onClicked: { sheet.deleteRequested(); confirmDelete.present() }
            }
        }
    }
}
