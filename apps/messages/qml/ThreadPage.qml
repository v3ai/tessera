import QtQuick
import Tessera.Kit
import TesseraApp.Messages
import "Glyphs.js" as Glyphs

// One conversation (spec 5.3): a tall header (avatar + name, back with the other-unread count,
// call button), bubbles with runs, tails and time headers, a horizontal drag that reveals the
// message times, a "new message" pill when scrolled up, the growing input bar and drafts.
Page {
    id: page
    objectName: "threadPage"
    property MessagesService service: null
    property string key
    property string initialText          // prefilled message (sms:?body=)
    property string focusId              // scroll to this message and flash it (search result)
    property bool focusInput: false
    readonly property alias messages: view
    readonly property alias input: inputBar
    readonly property alias thread: thread
    readonly property real reveal: revealSpring.value
    property string menuId: ""
    property string menuText: ""
    property bool newBelow: false        // a message arrived while scrolled up
    // Re-read when the store or the contacts change (totalConversations notifies on every change).
    readonly property var contact: service ? (service.totalConversations, service.contactInfo(key)) : ({})
    readonly property bool canReply: service ? service.canReply(key) : true
    readonly property string unavailable: service && !service.radioAvailable ? qsTr("Text messaging is unavailable on this phone right now.")
                                          : (service && service.historyProblem !== "" ? qsTr("Messages cannot be saved: %1").arg(service.historyProblem) : "")
    readonly property int otherUnread: service ? (service.unreadTotal, service.otherUnreadConversations(key)) : 0

    // The header shows avatar + name itself; the Page's inline title stays empty.
    readonly property string displayName: contact.name || key
    title: ""
    largeTitle: false
    showBackButton: false
    backgroundColor: KitTheme.background

    // sms: body / search target / focus for a thread that is already open.
    function apply(opts) {
        if (opts.body)
            inputBar.text = opts.body
        if (opts.body || opts.focusInput)
            Qt.callLater(inputBar.focusField)
        if (opts.focusId)
            showMessage(opts.focusId)
    }
    function showMessage(id) {
        const row = thread.rowOfId(id)
        if (row < 0)
            return
        view.stick = false
        view.positionViewAtIndex(row, ListView.Center)
        Qt.callLater(() => {
            const item = view.itemAtIndex(row)
            if (item)
                item.flash()
        })
    }
    function scrollToBottom() {
        page.newBelow = false
        view.stick = true
        const from = view.contentY
        view.positionViewAtEnd()
        const to = Math.max(view.contentY, view.endY)
        view.contentY = from
        scroller.snapTo(from)
        scroller.animateTo(to, 0)
    }

    Component.onCompleted: {
        if (service) {
            service.openConversation = key
            inputBar.text = initialText !== "" ? initialText : service.draft(key)
        }
        Qt.callLater(() => {
            view.toEnd()
            if (focusId !== "")
                showMessage(focusId)
            if (focusInput || initialText !== "")
                inputBar.focusField()
        })
    }
    Component.onDestruction: {
        if (!service)
            return
        service.setDraft(key, inputBar.text)
        if (service.openConversation === key)
            service.openConversation = ""
    }

    leading: NavButton {
        objectName: "threadBack"
        iconName: "chevron-left"
        text: page.otherUnread > 0 ? String(page.otherUnread) : ""
        Accessible.name: qsTr("Back")
        onClicked: if (page.stack) page.stack.pop()
    }
    trailing: Item {
        objectName: "threadCallButton"
        width: 44
        height: 44
        visible: page.canReply
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Call")
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.phone
            size: 22
            color: KitTheme.accent
            opacity: callArea.pressed ? 0.4 : 1
        }
        MouseArea {
            id: callArea
            anchors.fill: parent
            onClicked: page.service.openLink("tel:" + String(page.contact.number).replace(/[^0-9+]/g, "") + "?call=1")
        }
    }

    ThreadModel {
        id: thread
        service: page.service
        key: page.key
    }

    KitSpring {
        id: revealSpring
        preset: KitMotion.snappy
    }
    KitSpring {
        id: scroller
        preset: KitMotion.smooth
        onValueChanged: if (running) view.contentY = value
    }

    // Wrapped so the Page does not adopt the list (it would set a 44 pt top margin; the header
    // here is 88 pt).
    Item {
        id: listArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: banner.top

        ListView {
            id: view
            objectName: "messageList"
            anchors.fill: parent
            clip: true
            model: thread
            topMargin: MessagesTokens.threadHeaderHeight
            bottomMargin: KitTheme.spacing.s
            boundsBehavior: Flickable.DragAndOvershootBounds
            interactive: !revealDrag.active

            property bool stick: true
            property bool settled: false
            property bool _wasAtEnd: true
            readonly property bool scrolledUnder: contentY > originY - topMargin + 1
            // ListView.atYEnd and positionViewAtEnd() ignore bottomMargin; these include it.
            readonly property real endY: Math.max(originY - topMargin, originY + contentHeight + bottomMargin - height)
            readonly property bool atEnd: contentY >= endY - 2
            function toEnd() {
                positionViewAtEnd()
                if (contentY < endY)
                    contentY = endY
                settled = true
            }
            onMovementStarted: { scroller.stop(); Qt.inputMethod.hide() }
            onHeightChanged: { if (stick || _wasAtEnd) Qt.callLater(toEnd) }
            onCountChanged: {
                if (!settled)
                    return
                if (atEnd || stick)
                    Qt.callLater(toEnd)
                else
                    page.newBelow = true
            }
            onAtEndChanged: { _wasAtEnd = atEnd; if (atEnd) page.newBelow = false }
            onContentHeightChanged: { if (stick && settled) Qt.callLater(toEnd) }
            onDraggingChanged: if (dragging) stick = false
            onMovementEnded: stick = atEnd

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
                headerDay: model.headerDay
                headerClock: model.headerClock
                timeLabel: model.timeLabel
                startsRun: model.startsRun
                endsRun: model.endsRun
                statusLabel: model.statusLabel
                reveal: page.reveal
                animateIn: view.settled && (Date.now() - model.ts) < 4000 && index === view.count - 1
                onTapped: Qt.inputMethod.hide()
                onFailedTapped: {
                    page.menuId = model.msgId
                    failedSheet.present()
                }
                onLinkTapped: (url) => {
                    if (url.indexOf("tel:") === 0) {
                        page.menuText = url.substring(4)
                        numberSheet.present()
                    } else {
                        page.service.openLink(url)
                    }
                }
                onLongPressed: (x, y) => {
                    page.menuId = model.msgId
                    page.menuText = model.text
                    bubbleMenu.popupFrom(bubble.bubble, x, y)
                }
            }
        }

        // Horizontal drag anywhere: bubbles slide left 1:1 up to 64 pt (then rubber-band) and
        // the times fade in; on release everything springs back with the release velocity.
        DragHandler {
            id: revealDrag
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            dragThreshold: 10
            onTranslationChanged: {
                if (!active)
                    return
                const d = Math.max(0, -translation.x)
                const max = MessagesTokens.revealDistance
                revealSpring.snapTo(d <= max ? d : max + (d - max) * 0.55)
            }
            onActiveChanged: if (!active) revealSpring.animateTo(0, -centroid.velocity.x)
        }
    }

    // Header: avatar and name (tap -> details); the bar's back and call buttons sit on top of it.
    Rectangle {
        id: header
        objectName: "threadHeader"
        width: parent.width
        height: MessagesTokens.threadHeaderHeight
        color: KitTheme.chromeFill
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
            opacity: view.scrolledUnder ? 1 : 0
        }
        Column {
            id: who
            anchors.horizontalCenter: parent.horizontalCenter
            y: KitTheme.spacing.xs + 2
            spacing: KitTheme.spacing.xs
            PersonAvatar {
                objectName: "threadAvatar"
                anchors.horizontalCenter: parent.horizontalCenter
                size: MessagesTokens.threadAvatar
                name: page.contact.name || ""
                known: page.contact.known === true
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2
                KitText {
                    objectName: "threadName"
                    width: Math.min(implicitWidth, header.width - 2 * 100)
                    text: page.displayName
                    font: KitTheme.caption1
                    elide: Text.ElideRight
                }
                KitIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-right"
                    size: 11
                    strokeWidth: 2.6
                    color: KitTheme.tertiaryLabel
                }
            }
        }
        MouseArea {
            objectName: "threadHeaderTap"
            x: who.x - KitTheme.spacing.s
            width: who.width + 2 * KitTheme.spacing.s
            height: parent.height
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Details for %1").arg(page.displayName)
            onClicked: if (page.stack) page.stack.push(Qt.resolvedUrl("DetailsPage.qml"), { "service": page.service, "key": page.key })
        }
    }

    EmptyState {
        objectName: "emptyThread"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: inputBar.top
        visible: view.count === 0
        iconName: "mail"
        title: qsTr("No messages yet")
        message: qsTr("Say hello to %1.").arg(page.displayName)
    }

    // A message arrived while the list is scrolled up: a pill above the input bar.
    Rectangle {
        id: pill
        objectName: "newMessagePill"
        anchors.horizontalCenter: parent.horizontalCenter
        y: banner.y - height - KitTheme.spacing.s + (page.newBelow ? 0 : height)
        visible: opacity > 0.01
        opacity: page.newBelow ? 1 : 0
        height: MessagesTokens.pillHeight
        width: pillText.implicitWidth + 2 * KitTheme.spacing.l
        radius: height / 2
        color: KitTheme.accent
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
        Behavior on y { KitSpringBehavior { preset: KitMotion.snappy } }
        KitText {
            id: pillText
            anchors.centerIn: parent
            text: qsTr("New message ↓")
            font.family: KitTheme.footnote.family
            font.pixelSize: KitTheme.footnote.pixelSize
            font.weight: Font.DemiBold
            color: MessagesTokens.onAccent
        }
        MouseArea {
            anchors.fill: parent
            onClicked: page.scrollToBottom()
        }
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
        enabledSend: page.canReply && page.service !== null && page.service.radioAvailable
        note: page.canReply ? "" : qsTr("You can't reply to this sender.")
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        onSendRequested: (t) => {
            if (page.service.send(page.key, t)) {
                page.service.setDraft(page.key, "")
                view.stick = true
                Qt.callLater(view.toEnd)
            }
        }
    }

    ContextMenu {
        id: bubbleMenu
        objectName: "bubbleMenu"
        anchors.fill: parent
        items: [{ text: qsTr("Copy"), icon: "copy" }, { text: qsTr("Delete…"), icon: "trash", destructive: true }]
        onTriggered: (index) => {
            if (index === 0)
                page.service.copyText(page.menuText)
            else
                deleteMessageSheet.present()
        }
    }

    ActionSheet {
        id: deleteMessageSheet
        objectName: "deleteMessageSheet"
        anchors.fill: parent
        message: qsTr("This message will be deleted from this phone.")
        actions: [{ text: qsTr("Delete Message"), destructive: true }]
        onTriggered: (i) => page.service.deleteMessage(page.menuId)
    }

    // Tap on a failed message or its exclamation mark.
    ActionSheet {
        id: failedSheet
        objectName: "failedSheet"
        anchors.fill: parent
        title: qsTr("Your message was not delivered.")
        actions: [{ text: qsTr("Try Again") }, { text: qsTr("Delete Message"), destructive: true }]
        onTriggered: (i) => {
            if (i === 0) {
                KitHaptics.impact(KitHaptics.Light)
                page.service.retry(page.menuId)
            } else {
                page.service.deleteMessage(page.menuId)
            }
        }
    }

    // Tap on a phone number inside a message.
    ActionSheet {
        id: numberSheet
        objectName: "numberSheet"
        anchors.fill: parent
        title: page.menuText
        actions: [{ text: qsTr("Call") }, { text: qsTr("Send Message") }, { text: qsTr("Copy") }, { text: qsTr("Add to Contacts") }]
        onTriggered: (i) => {
            const n = page.menuText
            if (i === 0)
                page.service.openLink("tel:" + n + "?call=1")
            else if (i === 1 && page.service.keyFor(n) === page.key)
                inputBar.focusField()
            else if (i === 1 && page.stack)
                page.stack.push(Qt.resolvedUrl("ThreadPage.qml"), { "service": page.service, "key": page.service.keyFor(n), "focusInput": true })
            else if (i === 2)
                page.service.copyText(n)
            else
                page.service.openLink("x-tessera-contact:new?tel=" + encodeURIComponent(n))
        }
    }
}
