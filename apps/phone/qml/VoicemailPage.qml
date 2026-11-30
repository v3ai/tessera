import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs

// Placeholder: voicemail needs carrier support (visual voicemail) that does not exist yet.
Page {
    id: page
    objectName: "voicemailPage"
    property var app: null
    title: "Voicemail"
    largeTitle: true

    Item {
        anchors.fill: parent
        EmptyState {
            objectName: "voicemailEmpty"
            x: 0
            y: page.headerHeight
            width: parent.width
            height: parent.height - page.headerHeight
            iconName: "mail"
            title: "No Voicemail"
            message: "Messages left by callers will be listed here once your carrier supports it."
        }
    }
}
