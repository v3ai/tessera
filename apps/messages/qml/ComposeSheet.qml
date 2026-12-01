import QtQuick
import Tessera.Kit
import TesseraApp.Messages

// "New Message": a To field that resolves contacts as you type; a typed number works too.
Sheet {
    id: sheet
    property MessagesService service: null
    property alias query: toField.text
    signal recipientChosen(string number)

    title: qsTr("New Message")
    detents: ["large"]
    leading: NavButton { objectName: "composeCancel"; text: qsTr("Cancel"); onClicked: sheet.dismiss() }

    function _looksLikeNumber(t) { return /^\+?[0-9][0-9 ()\-.]{2,}$/.test(t.trim()) }
    function _choose(number) {
        KitHaptics.selection()
        sheet.recipientChosen(number)
    }
    function _results() {
        const q = toField.text.trim()
        const out = sheet.service ? sheet.service.suggest(q) : []
        if (_looksLikeNumber(q))
            out.unshift({ "name": "", "number": q, "label": qsTr("Send to this number") })
        return out
    }

    onPresentedChanged: {
        if (presented)
            toField.forceActiveFocus()
        else
            toField.text = ""
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: toBar
            width: parent.width
            height: 48
            color: KitTheme.groupedRowBackground
            KitText {
                id: toLabel
                x: KitTheme.margin
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("To:")
                color: KitTheme.secondaryLabel
            }
            TextInput {
                id: toField
                objectName: "toField"
                anchors.left: toLabel.right
                anchors.leftMargin: KitTheme.spacing.s
                anchors.right: parent.right
                anchors.rightMargin: KitTheme.margin
                anchors.verticalCenter: parent.verticalCenter
                font: KitTheme.body
                color: KitTheme.label
                selectionColor: KitTheme.accent
                clip: true
                inputMethodHints: Qt.ImhNoPredictiveText
                onAccepted: {
                    const r = sheet._results()
                    if (r.length >= 1)
                        sheet._choose(r[0].number)
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: KitTheme.hairline
                color: KitTheme.separator
            }
        }

        Flickable {
            id: resultList
            objectName: "recipientList"
            anchors.top: toBar.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            clip: true
            contentWidth: width
            contentHeight: resultCol.height + KitTheme.safeBottom
            boundsBehavior: Flickable.StopAtBounds
            readonly property int count: rep.count
            Column {
                id: resultCol
                width: parent.width
                Repeater {
                    id: rep
                    // Re-evaluated whenever the text changes.
                    model: { toField.text; sheet.service; sheet.service ? sheet.service.totalConversations : 0; return sheet._results() }
                    delegate: Item {
                        id: del
                        required property var modelData
                        required property int index
                        objectName: "recipientRow"
                        width: resultList.width
                        height: 60
                        Rectangle {
                            anchors.fill: parent
                            color: KitTheme.pressedFill
                            opacity: ma.pressed ? 1 : 0
                        }
                        Item {
                            id: pic
                            x: KitTheme.margin
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40
                            height: 40
                            Avatar { anchors.fill: parent; visible: del.modelData.name !== ""; name: del.modelData.name; size: 40 }
                            Rectangle {
                                anchors.fill: parent
                                visible: del.modelData.name === ""
                                radius: width / 2
                                color: KitTheme.accent
                                KitIcon { anchors.centerIn: parent; name: "arrow-up"; size: 20; color: "white" }
                            }
                        }
                        Column {
                            anchors.left: pic.right
                            anchors.leftMargin: KitTheme.spacing.m
                            anchors.right: parent.right
                            anchors.rightMargin: KitTheme.margin
                            anchors.verticalCenter: parent.verticalCenter
                            KitText {
                                width: parent.width
                                text: del.modelData.name !== "" ? del.modelData.name : del.modelData.number
                            }
                            KitText {
                                width: parent.width
                                font: KitTheme.footnote
                                color: KitTheme.secondaryLabel
                                text: del.modelData.name !== "" ? del.modelData.label + "  " + del.modelData.number : del.modelData.label
                            }
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            x: 68
                            width: parent.width - x
                            height: KitTheme.hairline
                            color: KitTheme.separator
                        }
                        MouseArea {
                            id: ma
                            anchors.fill: parent
                            onClicked: sheet._choose(del.modelData.number)
                            onDoubleClicked: sheet._choose(del.modelData.number)
                        }
                    }
                }
            }
        }

        EmptyState {
            anchors.fill: resultList
            visible: resultList.count === 0
            iconName: "person"
            title: qsTr("No contacts found")
            message: qsTr("Type a phone number to message someone new.")
        }
    }
}
