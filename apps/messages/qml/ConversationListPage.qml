import QtQuick
import Tessera.Kit
import TesseraApp.Messages

// Conversation list: large title, search, pinned section, swipe actions, context menu, compose.
Page {
    id: page
    objectName: "listPage"
    title: qsTr("Messages")
    property MessagesService service: null
    readonly property alias list: list
    property string menuKey: ""
    property bool menuUnread: false

    function openThread(key) {
        if (stack)
            stack.push(Qt.resolvedUrl("ThreadPage.qml"), { "service": page.service, "key": key })
    }

    trailing: NavButton {
        objectName: "composeButton"
        iconName: "pencil"
        onClicked: compose.present("large")
    }

    GroupedListView {
        id: list
        objectName: "conversationList"
        anchors.fill: parent
        inset: false
        bottomPadding: KitTheme.safeBottom
        model: page.service ? page.service.conversations : null
        sectionProperty: "group"
        currentIndex: -1             // no current item: a current delegate would steal the search field focus
        onCurrentIndexChanged: if (currentIndex !== -1) currentIndex = -1

        header: Item {
            width: list.width
            height: search.implicitHeight + KitTheme.spacing.s * 2
            SearchField {
                id: search
                objectName: "search"
                x: KitTheme.margin
                y: KitTheme.spacing.s
                width: parent.width - 2 * KitTheme.margin
                placeholder: qsTr("Search messages")
                onTextEdited: (t) => page.service.filter = t
                onCancelled: page.service.filter = ""
            }
        }

        rowDelegate: Component {
            SwipeActions {
                id: swipe
                required property var model
                required property int index
                background: KitTheme.groupedRowBackground
                // Kit workaround: tearing down the action buttons together with the row logs
                // "Cannot read property 'height' of null"; empty the list while the parent lives.
                Component.onDestruction: actions = []
                actions: [
                    { name: "delete", text: qsTr("Delete"), color: KitTheme.red },
                    { name: "read", text: model.unread > 0 ? qsTr("Read") : qsTr("Unread"), color: KitTheme.blue }
                ]
                onTriggered: (name) => {
                    if (name === "delete") {
                        KitHaptics.notification(KitHaptics.Warning)
                        page.service.deleteConversation(model.key)
                    } else if (model.unread > 0) {
                        page.service.markRead(model.key)
                    } else {
                        page.service.markUnread(model.key)
                    }
                    close()
                }
                ConversationRow {
                    objectName: "conversationRow"
                    name: swipe.model.name
                    snippet: swipe.model.snippet
                    timeLabel: swipe.model.timeLabel
                    unread: swipe.model.unread
                    known: swipe.model.known
                    lastOutgoing: swipe.model.lastOutgoing
                    lastStatus: swipe.model.lastStatus
                    onClicked: page.openThread(swipe.model.key)
                    onLongPressed: (x, y) => {
                        page.menuKey = swipe.model.key
                        const pinned = swipe.model.pinned
                        const unread = swipe.model.unread > 0
                        page.menuUnread = unread
                        menu.popupFrom(this, x, y, [
                            { text: pinned ? qsTr("Unpin") : qsTr("Pin"), icon: "star" },
                            { text: unread ? qsTr("Mark as Read") : qsTr("Mark as Unread"), icon: "check" },
                            { text: qsTr("Delete"), icon: "trash", destructive: true }
                        ])
                    }
                }
            }
        }
    }

    EmptyState {
        objectName: "emptyState"
        anchors.fill: parent
        anchors.topMargin: page.headerHeight + 60
        visible: list.count === 0
        iconName: "mail"
        title: page.service && page.service.filter !== "" ? qsTr("No results") : qsTr("No messages")
        message: page.service && page.service.filter !== "" ? qsTr("Nothing matches your search.") : qsTr("Start a conversation with the compose button.")
        actionText: page.service && page.service.filter !== "" ? "" : qsTr("New message")
        onAction: compose.present("large")
    }

    ContextMenu {
        id: menu
        objectName: "contextMenu"
        anchors.fill: parent
        onTriggered: (index) => {
            if (index === 0) {
                page.service.setPinned(page.menuKey, !page.service.isPinned(page.menuKey))
            } else if (index === 1) {
                if (page.menuUnread)
                    page.service.markRead(page.menuKey)
                else
                    page.service.markUnread(page.menuKey)
            } else {
                page.service.deleteConversation(page.menuKey)
            }
        }
    }

    ComposeSheet {
        id: compose
        objectName: "composeSheet"
        anchors.fill: parent
        service: page.service
        onRecipientChosen: (number) => {
            compose.dismiss()
            page.openThread(page.service.keyFor(number))
        }
    }
}
