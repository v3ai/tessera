import QtQuick
import Tessera.Kit
import TesseraApp.Messages
import "Glyphs.js" as Glyphs

// Conversation list (spec 5.2): large title, search, pinned avatar grid, plain rows with leading
// (Read / Unread) and trailing (Delete, Alerts) swipe actions, context menu with a thread preview,
// search results split into conversations and messages, _compose().
Page {
    id: page
    objectName: "listPage"
    title: qsTr("Messages")
    backgroundColor: KitTheme.background
    property MessagesService service: null
    readonly property alias list: list
    readonly property bool searching: service !== null && service.filter.trim() !== ""
    property var messageHits: []
    property string menuKey: ""
    property string menuName: ""
    property var menuPreview: []

    // Deleting a conversation also removes its copies from the modem: always ask first.
    function askDelete(key, name) {
        page.menuKey = key
        page.menuName = name
        deleteSheet.present()
    }

    // Push a thread. `options`: { body: prefill, focusId: message to scroll to and flash,
    // focusInput: focus the field }. Reuses the open thread when it is the same conversation.
    function openThread(key, options) {
        if (!stack || key === "")
            return null
        const opts = options || {}
        let top = stack.currentPage
        if (top && top.objectName === "threadPage" && top.key === key) {
            top.apply(opts)
            return top
        }
        if (stack.depth > 1)
            stack.popToRoot()
        return stack.push(Qt.resolvedUrl("ThreadPage.qml"), {
            "service": page.service, "key": key,
            "initialText": opts.body || "", "focusId": opts.focusId || "", "focusInput": opts.focusInput === true
        })
    }

    // Launch / activation requests: "sms:<n>[,<n>][?body=]" (spec 2.6) and "--conversation=<key>"
    // (notification activation). Returns the thread page, or null.
    function openUri(uri) {
        if (!service || !uri)
            return null
        if (uri.indexOf("--conversation=") === 0)
            return openThread(uri.substring(15), {})
        const r = service.parseSmsUri(uri)
        if (r.numbers.length === 0)
            return null
        if (r.numbers.length > 1) {
            // Group messages are not supported yet: open compose with the recipients as tokens.
            _compose().presentWith(r.numbers, r.body)
            return null
        }
        return openThread(service.keyFor(r.numbers[0]), { body: r.body, focusInput: true })
    }

    function refreshHits() { messageHits = searching ? service.searchMessages(service.filter) : [] }
    Connections {
        target: page.service
        function onChanged() { if (page.searching) page.refreshHits() }
        function onFilterChanged() { page.refreshHits() }
    }

    function showMenu(key, item, x, y) {
        page.menuKey = key
        page.menuName = page.service.displayName(key)
        page.menuPreview = page.service.preview(key, 4)
        const pinned = page.service.isPinned(key)
        const muted = page.service.isMuted(key)
        const rows = [
            { text: pinned ? qsTr("Unpin") : qsTr("Pin"), icon: "star" },
            { text: muted ? qsTr("Show Alerts") : qsTr("Hide Alerts"), icon: "bell" },
            { text: page.service.isUnread(key) ? qsTr("Mark as Read") : qsTr("Mark as Unread"), icon: "check" },
            { text: qsTr("Delete"), icon: "trash", destructive: true }
        ]
        menu.popupFrom(item, x, y, rows)
    }

    trailing: NavButton {
        objectName: "composeButton"
        iconName: "pencil"
        onClicked: _compose().present("large")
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
        onMovementStarted: Qt.inputMethod.hide()
        // Plain list (5.2): white behind everything, also in the overscroll areas. The Kit view
        // only paints the grouped gray there (core request kit-messages.md).
        Rectangle {
            parent: list
            z: -0.5
            anchors.fill: parent
            color: KitTheme.background
        }

        header: Item {
            width: list.width
            height: col.height
            Column {
                id: col
                width: parent.width
                StatusBanner {
                    id: banner
                    objectName: "statusBanner"
                    width: parent.width
                    warning: true
                    text: page.service && !page.service.radioAvailable ? qsTr("Text messaging is unavailable on this phone right now.")
                          : (page.service && page.service.historyProblem !== "" ? qsTr("Messages cannot be saved: %1").arg(page.service.historyProblem) : "")
                }
                Item {
                    width: parent.width
                    height: search.implicitHeight + KitTheme.spacing.s * 2
                    SearchField {
                        id: search
                        objectName: "search"
                        x: KitTheme.margin
                        y: KitTheme.spacing.s
                        width: parent.width - 2 * KitTheme.margin
                        placeholder: qsTr("Search")
                        onTextEdited: (t) => { page.service.filter = t; page.refreshHits() }
                        onCancelled: { page.service.filter = ""; page.refreshHits() }
                    }
                }
                PinnedGrid {
                    objectName: "pinnedGrid"
                    width: parent.width
                    visible: !page.searching && count > 0
                    height: visible ? implicitHeight : 0
                    model: page.service ? page.service.pinnedConversations : []
                    onOpened: (key) => page.openThread(key, {})
                    onLongPressed: (key, cell, x, y) => page.showMenu(key, cell, x, y)
                }
            }
        }

        // While searching: matching messages below the matching conversations (spec 5.2).
        footer: Column {
            width: list.width
            visible: page.searching && page.messageHits.length > 0
            height: visible ? implicitHeight : 0
            Item {
                width: parent.width
                height: 36
                KitText {
                    objectName: "messagesSectionHeader"
                    x: KitTheme.margin
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: KitTheme.spacing.xs + 2
                    text: qsTr("Messages")
                    font.family: KitTheme.subheadline.family
                    font.pixelSize: KitTheme.subheadline.pixelSize
                    font.weight: Font.DemiBold
                    color: KitTheme.secondaryLabel
                }
            }
            Repeater {
                model: page.messageHits
                delegate: Item {
                    id: hit
                    required property var modelData
                    required property int index
                    objectName: "messageResult" + index
                    width: list.width
                    height: MessagesTokens.rowHeight
                    Rectangle {
                        anchors.fill: parent
                        color: KitTheme.pressedFill
                        opacity: hitArea.pressed ? 1 : 0
                    }
                    PersonAvatar {
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        size: MessagesTokens.rowAvatar
                        name: hit.modelData.name
                        known: hit.modelData.known
                    }
                    KitText {
                        id: hitName
                        x: MessagesTokens.rowTextX
                        y: 10
                        width: parent.width - x - hitDate.width - KitTheme.margin - KitTheme.spacing.s
                        text: hit.modelData.name
                        font: KitTheme.headline
                        elide: Text.ElideRight
                    }
                    KitText {
                        id: hitDate
                        anchors.right: parent.right
                        anchors.rightMargin: KitTheme.margin
                        anchors.baseline: hitName.baseline
                        text: hit.modelData.dateLabel
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                    }
                    KitText {
                        objectName: "messageResultSnippet"
                        x: MessagesTokens.rowTextX
                        anchors.top: hitName.bottom
                        anchors.topMargin: 1
                        width: parent.width - x - KitTheme.margin
                        textFormat: Text.StyledText
                        text: hit.modelData.snippet
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        x: MessagesTokens.rowTextX
                        width: parent.width - x
                        height: KitTheme.hairline
                        color: KitTheme.separator
                        visible: hit.index < page.messageHits.length - 1
                    }
                    MouseArea {
                        id: hitArea
                        anchors.fill: parent
                        onClicked: page.openThread(hit.modelData.key, { focusId: hit.modelData.id })
                    }
                }
            }
        }

        rowDelegate: Component {
            SwipeRow {
                id: swipe
                required property var model
                required property int index
                background: KitTheme.background
                leadingActions: [
                    { name: "read", text: model.unread > 0 ? qsTr("Read") : qsTr("Unread"), color: KitTheme.blue, icon: Glyphs.bubble }
                ]
                actions: [
                    { name: "delete", text: qsTr("Delete"), color: KitTheme.red, icon: Glyphs.trash },
                    { name: "alerts", text: model.muted ? qsTr("Show Alerts") : qsTr("Alerts"), color: KitTheme.indigo, icon: Glyphs.bellSlash, textWidth: model.muted ? 104 : 0 }
                ]
                onTriggered: (name) => {
                    if (name === "delete") {
                        page.askDelete(model.key, model.name)
                    } else if (name === "alerts") {
                        page.service.setMuted(model.key, !model.muted)
                    } else if (model.unread > 0) {
                        page.service.markRead(model.key)
                    } else {
                        page.service.markUnread(model.key)
                    }
                }
                ConversationRow {
                    objectName: "conversationRow"
                    property string key: swipe.model.key
                    name: swipe.model.name
                    snippet: swipe.model.snippet
                    draft: swipe.model.draft
                    timeLabel: swipe.model.timeLabel
                    unread: swipe.model.unread
                    known: swipe.model.known
                    muted: swipe.model.muted
                    lastOutgoing: swipe.model.lastOutgoing
                    lastStatus: swipe.model.lastStatus
                    onClicked: {
                        if (swipe.opened) {
                            swipe.close()
                            return
                        }
                        page.openThread(swipe.model.key, {})
                    }
                    onLongPressed: (x, y) => page.showMenu(swipe.model.key, this, x, y)
                }
            }
        }
    }

    EmptyState {
        objectName: "emptyState"
        anchors.fill: parent
        anchors.topMargin: page.headerHeight + 60
        visible: list.count === 0 && (page.searching ? page.messageHits.length === 0 : (!page.service || page.service.pinnedConversations.length === 0))
        iconName: page.searching ? "search" : "mail"
        title: page.searching ? qsTr("No Results for “%1”").arg(page.service.filter.trim()) : qsTr("No Messages")
        message: page.searching ? qsTr("Check the spelling or try a new search.") : qsTr("Start a conversation with the compose button.")
        actionText: page.searching ? "" : qsTr("New Message")
        onAction: _compose().present("large")
    }

    ContextMenu {
        id: menu
        objectName: "contextMenu"
        anchors.fill: parent
        onTriggered: (index) => {
            const key = page.menuKey
            if (index === 0)
                page.service.setPinned(key, !page.service.isPinned(key))
            else if (index === 1)
                page.service.setMuted(key, !page.service.isMuted(key))
            else if (index === 2)
                page.service.isUnread(key) ? page.service.markRead(key) : page.service.markUnread(key)
            else
                page.askDelete(key, page.service.displayName(key))
        }

        // The last bubbles of the thread above the menu (spec 5.2), lifted over the blurred list.
        Rectangle {
            id: previewCard
            objectName: "menuPreview"
            readonly property real menuHeight: 46 * menu._active.length
            readonly property bool menuBelow: menu._py + menuHeight + 16 < menu.height - KitTheme.safeBottom
            visible: menu.presented && page.menuPreview.length > 0
            x: KitTheme.margin
            width: menu.width - 2 * KitTheme.margin
            height: previewCol.height + 2 * KitTheme.spacing.m
            y: Math.max(KitTheme.spacing.xxxl + KitTheme.spacing.l,
                        (menuBelow ? menu._py - 12 : menu._py - menuHeight - 24) - height)
            radius: KitTheme.radius.medium + 2
            color: KitTheme.background
            opacity: menu.presented ? 1 : 0
            scale: menu.presented ? 1 : 0.96
            Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
            Column {
                id: previewCol
                x: KitTheme.spacing.m
                y: KitTheme.spacing.m
                width: parent.width - 2 * KitTheme.spacing.m
                spacing: MessagesTokens.runGap + 2
                KitText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: page.menuName
                    font: KitTheme.caption1
                    color: KitTheme.secondaryLabel
                    bottomPadding: KitTheme.spacing.xs
                }
                Repeater {
                    model: page.menuPreview
                    delegate: Item {
                        required property var modelData
                        width: previewCol.width
                        height: pb.height
                        Rectangle {
                            id: pb
                            x: parent.modelData.outgoing ? parent.width - width : 0
                            width: Math.min(pt.implicitWidth + 2 * MessagesTokens.bubblePadH, parent.width * 0.8)
                            height: pt.implicitHeight + 2 * MessagesTokens.bubblePadV
                            radius: Math.min(MessagesTokens.bubbleRadius, height / 2)
                            color: parent.modelData.outgoing ? MessagesTokens.outgoingBubble : MessagesTokens.incomingBubble
                            Text {
                                id: pt
                                x: MessagesTokens.bubblePadH
                                y: MessagesTokens.bubblePadV
                                width: Math.min(implicitWidth, previewCol.width * 0.8 - 2 * MessagesTokens.bubblePadH)
                                text: parent.parent.modelData.text
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                font: KitTheme.subheadline
                                color: parent.parent.modelData.outgoing ? MessagesTokens.onAccent : KitTheme.label
                            }
                        }
                    }
                }
            }
        }
    }

    ActionSheet {
        id: deleteSheet
        objectName: "deleteSheet"
        anchors.fill: parent
        message: qsTr("This conversation will be deleted from this phone.")
        actions: [{ text: qsTr("Delete"), destructive: true }]
        onTriggered: (i) => {
            KitHaptics.notification(KitHaptics.Warning)
            page.service.deleteConversation(page.menuKey)
        }
    }

    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _compose() {
        composeLoader.active = true
        return composeLoader.item
    }
    Loader {
        id: composeLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: ComposeSheet {
            id: compose
            objectName: "composeSheet"
            anchors.fill: parent
            service: page.service
            onSendRequested: (number, text) => {
                const key = page.service.keyFor(number)
                if (text !== "" && !page.service.send(number, text))
                    return
                compose.dismiss()
                page.openThread(key, { focusInput: text === "" })
            }
        }
    }
}
