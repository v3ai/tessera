import QtQuick
import Tessera.Kit
import TesseraApp.Messages
import "Glyphs.js" as Glyphs

// Conversation details (spec 5.5), pushed from the thread header: who it is, call / info tiles,
// Hide Alerts and Pin toggles, Delete Conversation.
Page {
    id: page
    objectName: "detailsPage"
    property MessagesService service: null
    property string key
    readonly property var contact: service ? (service.totalConversations, service.contactInfo(key)) : ({})
    title: qsTr("Details")
    largeTitle: false

    InsetGroupedList {
        id: list
        objectName: "detailsList"
        anchors.fill: parent

        Column {
            width: list.width
            spacing: KitTheme.spacing.s
            topPadding: KitTheme.spacing.l
            bottomPadding: KitTheme.spacing.l
            PersonAvatar {
                objectName: "detailsAvatar"
                anchors.horizontalCenter: parent.horizontalCenter
                size: MessagesTokens.pinnedAvatarLarge
                name: page.contact.name || ""
                known: page.contact.known === true
            }
            KitText {
                objectName: "detailsName"
                width: parent.width - 2 * KitTheme.margin
                anchors.horizontalCenter: parent.horizontalCenter
                horizontalAlignment: Text.AlignHCenter
                text: page.contact.name || ""
                font: KitTheme.title2
                wrapMode: Text.Wrap
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: KitTheme.spacing.s
                topPadding: KitTheme.spacing.s
                Tile {
                    objectName: "detailsCall"
                    text: qsTr("call")
                    glyph: Glyphs.phone
                    enabled: page.service !== null && page.service.canReply(page.key)
                    onClicked: page.service.openLink("tel:" + String(page.contact.number).replace(/[^0-9+]/g, "") + "?call=1")
                }
                Tile {
                    objectName: "detailsMessage"
                    text: qsTr("message")
                    glyph: Glyphs.bubble
                    enabled: false                  // this is the conversation already
                }
                Tile {
                    objectName: "detailsInfo"
                    text: qsTr("info")
                    glyph: Glyphs.info
                    onClicked: page.service.openLink(page.contact.known
                                                     ? "x-tessera-contact:" + page.contact.uid
                                                     : "x-tessera-contact:new?tel=" + encodeURIComponent(page.contact.number))
                }
            }
        }

        ListSection {
            ListRow {
                objectName: "hideAlertsRow"
                title: qsTr("Hide Alerts")
                showSwitch: true
                checked: page.service ? (page.service.totalConversations, page.service.isMuted(page.key)) : false
                onToggled: (on) => page.service.setMuted(page.key, on)
            }
        }
        ListSection {
            ListRow {
                objectName: "pinRow"
                title: qsTr("Pin")
                showSwitch: true
                checked: page.service ? (page.service.totalConversations, page.service.isPinned(page.key)) : false
                onToggled: (on) => page.service.setPinned(page.key, on)
            }
        }
        ListSection {
            ListRow {
                objectName: "deleteConversationRow"
                title: qsTr("Delete Conversation")
                destructive: true
                onClicked: confirm.present()
            }
        }
    }

    component Tile: Rectangle {
        id: tile
        property string text
        property string glyph
        property bool enabled: true
        signal clicked()
        width: 96
        height: 60
        radius: KitTheme.radius.medium
        color: tap.pressed && enabled ? KitTheme.pressedFill : KitTheme.groupedRowBackground
        Accessible.role: Accessible.Button
        Accessible.name: text
        Column {
            anchors.centerIn: parent
            spacing: KitTheme.spacing.xs + 2
            KitIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                path: tile.glyph
                size: 22
                color: tile.enabled ? KitTheme.accent : KitTheme.tertiaryLabel
            }
            KitText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: tile.text
                font: KitTheme.caption1
                color: tile.enabled ? KitTheme.accent : KitTheme.tertiaryLabel
            }
        }
        MouseArea {
            id: tap
            anchors.fill: parent
            enabled: tile.enabled
            onClicked: { KitHaptics.selection(); tile.clicked() }
        }
    }

    ActionSheet {
        id: confirm
        objectName: "deleteConversationSheet"
        anchors.fill: parent
        message: qsTr("This conversation will be deleted from this phone.")
        actions: [{ text: qsTr("Delete Conversation"), destructive: true }]
        onTriggered: (i) => {
            const k = page.key
            if (page.stack)
                page.stack.popToRoot()
            page.service.deleteConversation(k)
        }
    }
}
