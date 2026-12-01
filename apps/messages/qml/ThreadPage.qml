import QtQuick
import Tessera.Kit
import TesseraApp.Messages

// One conversation: bubbles, grouped time headers, delivery status, growing input bar.
Page {
    id: page
    objectName: "threadPage"
    property MessagesService service: null
    property string key
    readonly property alias messages: view
    readonly property alias input: inputBar
    property string menuId: ""
    property string menuText: ""
    property bool pinned: false
    readonly property bool canReply: service ? service.canReply(key) : true
    readonly property string unavailable: service && !service.radioAvailable ? qsTr("Text messaging is unavailable on this phone right now.")
                                          : (service && service.historyProblem !== "" ? qsTr("Messages cannot be saved: %1").arg(service.historyProblem) : "")

    title: service ? service.displayName(key) : key
    largeTitle: false
    backgroundColor: KitTheme.background

    Component.onCompleted: {
        if (service)
            service.openConversation = key
        Qt.callLater(view.toEnd)
    }
    Component.onDestruction: {
        if (service && service.openConversation === key)
            service.openConversation = ""
    }

    trailing: NavButton {
        objectName: "threadMenuButton"
        iconName: "ellipsis"
        onClicked: {
            page.pinned = page.service.isPinned(page.key)
            actions.present()
        }
    }

    ThreadModel {
        id: thread
        service: page.service
        key: page.key
    }

    ListView {
        id: view
        objectName: "messageList"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: banner.top
        clip: true
        model: thread
        bottomMargin: KitTheme.spacing.s
        boundsBehavior: Flickable.DragAndOvershootBounds

        property bool stick: true
        property bool settled: false
        property bool _wasAtEnd: true
        function toEnd() { positionViewAtEnd(); settled = true }
        onMovementStarted: Qt.inputMethod.hide()
        onHeightChanged: { if (stick || _wasAtEnd) Qt.callLater(toEnd) }
        onCountChanged: { if (settled && (atYEnd || stick)) Qt.callLater(toEnd) }
        onAtYEndChanged: _wasAtEnd = atYEnd
        onContentHeightChanged: { if (stick && settled) Qt.callLater(toEnd) }
        onDraggingChanged: if (dragging) stick = false
        onMovementEnded: stick = atYEnd

        delegate: MessageBubble {
            id: bubble
            required property var model
            required property int index
            width: view.width
            msgId: model.msgId
            text: model.text
            outgoing: model.outgoing
            status: model.status
            header: model.header
            startsRun: model.startsRun
            endsRun: model.endsRun
            statusLabel: model.statusLabel
            animateIn: view.settled && (Date.now() - model.ts) < 4000 && index === view.count - 1
            onTapped: {
                Qt.inputMethod.hide()
                if (model.outgoing && model.status === 3) {
                    KitHaptics.impact(KitHaptics.Light)
                    page.service.retry(model.msgId)
                }
            }
            onLinkTapped: (url) => page.service.openLink(url)
            onLongPressed: (x, y) => {
                page.menuId = model.msgId
                page.menuText = model.text
                bubbleMenu.popupFrom(bubble.bubble, x, y)
            }
        }
    }

    EmptyState {
        objectName: "emptyThread"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: inputBar.top
        visible: view.count === 0
        iconName: "mail"
        title: qsTr("No messages yet")
        message: qsTr("Say hello to %1.").arg(page.title)
    }

    StatusBanner {
        id: banner
        objectName: "statusBanner"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: inputBar.top
        text: page.unavailable
        warning: true
    }

    InputBar {
        id: inputBar
        objectName: "inputBar"
        service: page.service
        enabledSend: page.canReply && page.service && page.service.radioAvailable
        note: page.canReply ? "" : qsTr("You can't reply to this sender")
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        onSendRequested: (t) => {
            if (page.service.send(page.key, t)) {
                KitHaptics.impact(KitHaptics.Light)
                view.stick = true
                Qt.callLater(view.toEnd)
            }
        }
    }

    ContextMenu {
        id: bubbleMenu
        objectName: "bubbleMenu"
        anchors.fill: parent
        items: [{ text: qsTr("Copy"), icon: "copy" }, { text: qsTr("Delete"), icon: "trash", destructive: true }]
        onTriggered: (index) => {
            if (index === 0)
                page.service.copyText(page.menuText)
            else
                page.service.deleteMessage(page.menuId)
        }
    }

    ActionSheet {
        id: actions
        objectName: "threadActions"
        anchors.fill: parent
        title: page.title
        actions: [
            { text: page.pinned ? qsTr("Unpin Conversation") : qsTr("Pin Conversation") },
            { text: qsTr("Mark as Unread") },
            { text: qsTr("Delete Conversation"), destructive: true }
        ]
        onTriggered: (i) => {
            if (i === 0) {
                page.service.setPinned(page.key, !page.pinned)
            } else if (i === 1) {
                page.service.markUnread(page.key)
                if (page.stack)
                    page.stack.pop()
            } else {
                deleteAlert.present()
            }
        }
    }

    Alert {
        id: deleteAlert
        objectName: "deleteAlert"
        anchors.fill: parent
        title: qsTr("Delete this conversation?")
        message: qsTr("All messages with %1 will be removed from this phone.").arg(page.title)
        actions: [{ text: qsTr("Cancel") }, { text: qsTr("Delete"), destructive: true, bold: true }]
        onTriggered: (i) => {
            if (i === 1) {
                const k = page.key
                if (page.stack)
                    page.stack.pop()
                page.service.deleteConversation(k)
            }
        }
    }
}
