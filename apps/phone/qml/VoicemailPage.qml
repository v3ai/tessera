import QtQuick
import Tessera.Kit
import "PhoneFormat.js" as Fmt

// Voicemail (spec 3.9). Visual voicemail needs carrier support Tessera does not have; what works
// everywhere: store the carrier's voicemail number and call it (here, or long press 1 on the keypad).
Page {
    id: page
    objectName: "voicemailPage"
    property var app: null
    title: "Voicemail"
    backgroundColor: KitTheme.background
    readonly property string number: app ? app.settings.voicemailNumber : ""

    trailing: NavButton {
        objectName: "voicemailEdit"
        visible: page.number !== ""
        text: "Edit"
        onClicked: page.openSetNumber()
    }

    Item {
        anchors.fill: parent
        EmptyState {
            objectName: "voicemailEmpty"
            visible: page.number === ""
            x: 0
            y: page.headerHeight
            width: parent.width
            height: parent.height - page.headerHeight
            iconName: "tray"
            title: "Voicemail"
            message: "Set your carrier's voicemail number to call it from here."
            actionText: "Set Number"
            onAction: page.openSetNumber()
        }
        Column {
            objectName: "voicemailSet"
            visible: page.number !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            y: page.headerHeight + (parent.height - page.headerHeight - height) / 2
            spacing: KitTheme.spacing.m
            KitButton {
                objectName: "callVoicemailButton"
                anchors.horizontalCenter: parent.horizontalCenter
                width: 240
                height: 50
                text: "Call Voicemail"
                style: "filled"
                tint: KitTheme.green
                onClicked: page.app.call(page.number)
            }
            KitText {
                objectName: "voicemailNumber"
                anchors.horizontalCenter: parent.horizontalCenter
                text: Fmt.formatNumber(page.number)
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
        }
    }

    function openSetNumber() {
        field.text = page.number
        sheet.present("medium")
        field.forceActiveFocus()
    }

    Sheet {
        id: sheet
        objectName: "voicemailSheet"
        anchors.fill: parent
        title: "Voicemail Number"
        detents: ["medium"]
        leading: NavButton {
            objectName: "voicemailCancel"
            text: "Cancel"
            onClicked: sheet.dismiss()
        }
        trailing: NavButton {
            objectName: "voicemailSave"
            text: "Save"
            bold: true
            enabled: Fmt.digits(field.text).length > 0
            onClicked: page.save()
        }
        InsetGroupedList {
            anchors.fill: parent
            ListSection {
                Item {
                    property bool isLast: true
                    width: parent ? parent.width : 0
                    height: KitTheme.rowHeight
                    TextInput {
                        id: field
                        objectName: "voicemailField"
                        x: KitTheme.margin
                        width: parent.width - 2 * KitTheme.margin
                        anchors.verticalCenter: parent.verticalCenter
                        font: KitTheme.body
                        color: KitTheme.label
                        selectionColor: KitTheme.accent
                        inputMethodHints: Qt.ImhDialableCharactersOnly
                        validator: RegularExpressionValidator { regularExpression: /[0-9+*#,; ()-]*/ }
                        onAccepted: page.save()
                        KitText {
                            anchors.fill: parent
                            visible: field.text === ""
                            text: "Number"
                            font: KitTheme.body
                            color: KitTheme.tertiaryLabel
                        }
                    }
                }
            }
            KitText {
                x: KitTheme.margin + KitTheme.spacing.l
                width: parent ? parent.width - 2 * x : 0
                text: "The number your carrier gives for listening to voicemail."
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }
    }
    function save() {
        if (Fmt.digits(field.text).length === 0)
            return
        app.settings.voicemailNumber = field.text
        KitHaptics.notification(KitHaptics.Success)
        sheet.dismiss()
    }
}
