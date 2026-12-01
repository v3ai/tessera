import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Share sheet placeholder: copying works, the other targets wait for a system share service.
Sheet {
    id: sheet
    property string text
    property bool copied: false
    signal copiedToClipboard()

    title: "Share"
    detents: ["medium"]

    trailing: NavButton {
        tint: NotesTheme.barTint
        objectName: "shareDone"
        text: "Done"
        bold: true
        onClicked: sheet.dismiss()
    }

    function open(body) {
        text = body
        copied = false
        present("medium")
    }
    function copyText() {
        clipboard.text = sheet.text
        clipboard.selectAll()
        clipboard.copy()
        copied = true
        KitHaptics.notification(KitHaptics.Success)
        copiedToClipboard()
    }

    TextEdit {
        id: clipboard
        visible: false
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.m
        ListSection {
            ListRow {
                objectName: "shareCopy"
                iconName: "copy"
                iconColor: KitTheme.blue
                title: sheet.copied ? "Copied" : "Copy as text"
                checkmark: sheet.copied
                onClicked: sheet.copyText()
            }
            ListRow {
                objectName: "shareNearby"
                iconName: "share"
                iconColor: KitTheme.teal
                title: "Send to device"
                value: "Not available"
                enabled: false
            }
            ListRow {
                objectName: "shareMail"
                iconName: "mail"
                iconColor: KitTheme.indigo
                title: "Send by mail"
                value: "Not available"
                enabled: false
            }
        }
        KitText {
            x: KitTheme.margin + KitTheme.spacing.l
            width: parent.width - 2 * x
            text: "More ways to share appear here once this phone has a share service."
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }
}
