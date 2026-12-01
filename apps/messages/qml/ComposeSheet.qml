import QtQuick
import Tessera.Kit
import TesseraApp.Messages

// "New Message" (spec 5.4): a To row of recipient tokens, live suggestions while typing, a "+"
// that lists every contact, and once there is a recipient the existing thread with them plus the
// message field. Send dismisses the sheet and lands in the thread.
//   Return, "," or ";" turn the typed text into a token; Backspace on an empty field selects the
//   last token, a second Backspace removes it.
Sheet {
    id: sheet
    property MessagesService service: null
    property alias query: toField.text
    property var tokens: []              // [{number, name, valid}]
    property int selectedToken: -1
    property bool picking: false         // "+" pressed: show every contact
    readonly property bool groupBlocked: tokens.length > 1
    readonly property string threadKey: tokens.length === 1 && tokens[0].valid && service ? service.keyFor(tokens[0].number) : ""
    readonly property alias messageField: inputBar
    signal sendRequested(string number, string text)

    title: qsTr("New Message")
    detents: ["large"]
    leading: NavButton { objectName: "composeCancel"; text: qsTr("Cancel"); onClicked: sheet.dismiss() }

    // Open with recipients already chosen (sms: with several numbers).
    function presentWith(numbers, body) {
        tokens = numbers.map(n => service.resolveRecipient(n))
        inputBar.text = body || ""
        present("large")
    }

    function _results() {
        const q = toField.text.trim()
        if (q === "" && !picking)
            return []
        const out = sheet.service ? sheet.service.suggest(q, picking && q === "" ? 1000 : 30) : []
        const typed = sheet.service ? sheet.service.resolveRecipient(q) : null
        if (typed && typed.valid && typed.name === "" && /^\+?[0-9]/.test(q))
            out.unshift({ "name": "", "number": typed.number, "label": "", "send": true })
        return out
    }
    function addToken(t) {
        if (!t || t.number === "" && t.text === "")
            return
        const list = tokens.slice()
        if (!list.some(x => x.number !== "" && x.number === t.number))
            list.push(t)
        tokens = list
        toField.text = ""
        selectedToken = -1
        picking = false
        KitHaptics.selection()
        if (tokens.length === 1)
            Qt.callLater(inputBar.focusField)
    }
    function commitTyped() {
        const q = toField.text.trim().replace(/[,;]+$/, "")
        if (q === "")
            return
        const r = sheet._results()
        if (r.length > 0 && !/^\+?[0-9]/.test(q))
            addToken({ "number": sheet.service.resolveRecipient(r[0].number).number, "name": r[0].name, "valid": true })
        else {
            const t = sheet.service.resolveRecipient(q)
            addToken(t.valid ? t : { "number": "", "name": q, "text": q, "valid": false })
        }
    }
    function removeToken(i) {
        const list = tokens.slice()
        list.splice(i, 1)
        tokens = list
        selectedToken = -1
    }
    function tokenLabel(t) {
        if (!t.valid)
            return t.text || t.name
        return t.name !== "" ? t.name : sheet.service.prettyNumber(t.number)
    }

    onPresentedChanged: {
        if (presented) {
            if (tokens.length === 0)
                toField.forceActiveFocus()
            else
                Qt.callLater(inputBar.focusField)
        } else {
            toField.text = ""
            tokens = []
            selectedToken = -1
            picking = false
            inputBar.clear()
        }
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: toBar
            objectName: "toRow"
            width: parent.width
            height: Math.max(KitTheme.rowHeight, flow.height + 2 * KitTheme.spacing.s)
            color: KitTheme.groupedRowBackground
            MouseArea {
                anchors.fill: parent
                onClicked: toField.forceActiveFocus()
            }
            KitText {
                id: toLabel
                x: KitTheme.margin
                y: (KitTheme.rowHeight - height) / 2
                text: qsTr("To:")
                color: KitTheme.secondaryLabel
            }
            Flow {
                id: flow
                x: toLabel.x + toLabel.width + KitTheme.spacing.s
                y: KitTheme.spacing.s
                width: plus.x - x - KitTheme.spacing.xs
                spacing: KitTheme.spacing.xs
                Repeater {
                    id: tokenRep
                    model: sheet.tokens
                    delegate: Rectangle {
                        id: token
                        required property var modelData
                        required property int index
                        readonly property bool selected: sheet.selectedToken === index
                        objectName: "token" + index
                        height: MessagesTokens.tokenHeight
                        width: tokenText.implicitWidth + 2 * KitTheme.spacing.s + 2
                        radius: height / 2
                        color: selected ? KitTheme.accent : Qt.alpha(KitTheme.accent, 0.12)
                        KitText {
                            id: tokenText
                            anchors.centerIn: parent
                            text: sheet.tokenLabel(token.modelData)
                            font: KitTheme.subheadline
                            color: token.selected ? MessagesTokens.onAccent
                                                  : (token.modelData.valid ? KitTheme.accent : KitTheme.red)
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: { sheet.selectedToken = token.index; toField.forceActiveFocus() }
                        }
                    }
                }
                TextInput {
                    id: toField
                    objectName: "toField"
                    // The rest of the last token line; a line of its own when less than 60 pt is left.
                    readonly property Item lastToken: tokenRep.count > 0 ? tokenRep.itemAt(tokenRep.count - 1) : null
                    readonly property real rest: lastToken ? flow.width - (lastToken.x + lastToken.width + flow.spacing) : flow.width
                    width: rest >= 60 ? rest : flow.width
                    height: MessagesTokens.tokenHeight
                    verticalAlignment: TextInput.AlignVCenter
                    font: KitTheme.body
                    color: KitTheme.label
                    selectionColor: KitTheme.accent
                    clip: true
                    inputMethodHints: Qt.ImhNoPredictiveText
                    Accessible.role: Accessible.EditableText
                    Accessible.name: qsTr("To")
                    onTextEdited: {
                        sheet.selectedToken = -1
                        if (/[,;]$/.test(text))
                            sheet.commitTyped()
                    }
                    onAccepted: sheet.commitTyped()
                    Keys.onPressed: (e) => {
                        if (e.key !== Qt.Key_Backspace || text !== "" || sheet.tokens.length === 0)
                            return
                        e.accepted = true
                        if (sheet.selectedToken >= 0)
                            sheet.removeToken(sheet.selectedToken)
                        else
                            sheet.selectedToken = sheet.tokens.length - 1
                    }
                }
            }
            Item {
                id: plus
                objectName: "composeAddContact"
                x: parent.width - width - KitTheme.spacing.xs
                y: (KitTheme.rowHeight - height) / 2
                width: 44
                height: 44
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Add contact")
                KitIcon {
                    anchors.centerIn: parent
                    name: "plus"
                    size: 22
                    color: KitTheme.accent
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { sheet.picking = !sheet.picking; toField.forceActiveFocus() }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: KitTheme.hairline
                color: KitTheme.separator
            }
        }

        KitText {
            id: groupNote
            objectName: "groupNote"
            visible: sheet.groupBlocked
            anchors.top: toBar.bottom
            width: parent.width
            topPadding: KitTheme.spacing.s
            bottomPadding: KitTheme.spacing.s
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Group messages are not supported yet")
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }

        // Suggestions while typing (or every contact after "+").
        Flickable {
            id: resultList
            objectName: "recipientList"
            anchors.top: groupNote.visible ? groupNote.bottom : toBar.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            visible: count > 0
            z: 2
            clip: true
            contentWidth: width
            contentHeight: resultCol.height + KitTheme.safeBottom
            boundsBehavior: Flickable.StopAtBounds
            readonly property int count: rep.count
            Rectangle {
                width: resultList.width
                height: Math.max(resultList.height, resultList.contentHeight)
                color: KitTheme.background
            }
            Column {
                id: resultCol
                width: parent.width
                Repeater {
                    id: rep
                    // Re-evaluated whenever the text changes.
                    model: { toField.text; sheet.picking; sheet.service ? sheet.service.totalConversations : 0; return sheet._results() }
                    delegate: Item {
                        id: del
                        required property var modelData
                        required property int index
                        objectName: "recipientRow"
                        width: resultList.width
                        height: 60
                        function pick() {
                            sheet.addToken({ "number": sheet.service.resolveRecipient(del.modelData.number).number,
                                             "name": del.modelData.name, "valid": true })
                        }
                        function _bold(name) {
                            const q = toField.text.trim()
                            const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                            const i = q === "" ? -1 : name.toLowerCase().indexOf(q.toLowerCase())
                            if (i < 0)
                                return esc(name)
                            return esc(name.substring(0, i)) + "<b>" + esc(name.substring(i, i + q.length)) + "</b>" + esc(name.substring(i + q.length))
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: KitTheme.pressedFill
                            opacity: ma.pressed ? 1 : 0
                        }
                        PersonAvatar {
                            id: pic
                            x: KitTheme.margin
                            anchors.verticalCenter: parent.verticalCenter
                            size: 40
                            name: del.modelData.name
                            known: del.modelData.name !== ""
                        }
                        Column {
                            anchors.left: pic.right
                            anchors.leftMargin: KitTheme.spacing.m
                            anchors.right: parent.right
                            anchors.rightMargin: KitTheme.margin
                            anchors.verticalCenter: parent.verticalCenter
                            KitText {
                                width: parent.width
                                textFormat: Text.StyledText
                                text: del.modelData.send ? qsTr("Send to %1").arg(sheet.service.prettyNumber(del.modelData.number))
                                                         : del._bold(del.modelData.name)
                            }
                            KitText {
                                width: parent.width
                                visible: !del.modelData.send
                                font: KitTheme.footnote
                                color: KitTheme.secondaryLabel
                                text: del.modelData.label + "  " + sheet.service.prettyNumber(del.modelData.number)
                            }
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            x: KitTheme.margin + 40 + KitTheme.spacing.m
                            width: parent.width - x
                            height: KitTheme.hairline
                            color: KitTheme.separator
                        }
                        MouseArea {
                            id: ma
                            anchors.fill: parent
                            onClicked: del.pick()
                            onDoubleClicked: del.pick()
                        }
                    }
                }
            }
        }

        // The existing conversation with exactly this recipient, if any. A Flickable + Repeater,
        // not a ListView: see the note on ListViews in sheets in the README.
        Flickable {
            id: existing
            objectName: "composeThread"
            readonly property int count: historyRep.count
            anchors.top: groupNote.visible ? groupNote.bottom : toBar.bottom
            anchors.bottom: inputBar.top
            width: parent.width
            visible: sheet.threadKey !== "" && count > 0 && !resultList.visible
            clip: true
            contentWidth: width
            contentHeight: historyCol.height + KitTheme.spacing.s
            boundsBehavior: Flickable.DragAndOvershootBounds
            function toEnd() { contentY = Math.max(0, contentHeight - height) }
            onContentHeightChanged: Qt.callLater(toEnd)
            onHeightChanged: Qt.callLater(toEnd)
            Column {
                id: historyCol
                width: parent.width
                Repeater {
                    id: historyRep
                    model: ThreadModel {
                        service: sheet.service
                        key: sheet.threadKey
                    }
                    delegate: MessageBubble {
                        required property var model
                        required property int index
                        width: existing.width
                        text: model.text
                        outgoing: model.outgoing
                        status: model.status
                        header: model.header
                        headerDay: model.headerDay
                        headerClock: model.headerClock
                        startsRun: model.startsRun
                        endsRun: model.endsRun
                    }
                }
            }
        }

        EmptyState {
            anchors.top: toBar.bottom
            anchors.bottom: inputBar.top
            width: parent.width
            visible: sheet.tokens.length === 0 && !resultList.visible
            iconName: "person"
            title: toField.text.trim() !== "" ? qsTr("No contacts found") : ""
            message: toField.text.trim() !== "" ? qsTr("Type a phone number to message someone new.") : ""
        }

        InputBar {
            id: inputBar
            objectName: "composeInput"
            width: parent.width
            anchors.bottom: parent.bottom
            visible: sheet.tokens.length > 0
            service: sheet.service
            enabledSend: !sheet.groupBlocked && sheet.tokens.length === 1 && sheet.tokens[0].valid
                         && sheet.service !== null && sheet.service.radioAvailable
            onSendRequested: (t) => sheet.sendRequested(sheet.tokens[0].number, t)
        }
    }
}
