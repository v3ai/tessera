import QtQuick
import Tessera.Kit

// A live, grouped list of reminders for one filter (see ReminderStore.query), with swipe
// actions, a context menu and an inline "New Reminder" row at the end.
Item {
    id: root
    property string filter: "list"
    property string listId: ""
    property string searchText: ""
    property bool showList: false          // name the list under each title (smart lists)
    property bool allowAdd: true
    property color tint: KitTheme.accent
    property string emptyTitle: qsTr("No Reminders")
    property string emptyMessage: ""
    property string emptyIcon: "check"
    readonly property alias view: view
    readonly property alias model: lm
    readonly property int count: lm.count
    signal openDetails(string id)
    signal addRequested(string title)

    // Rows follow the store: re-queried whenever its revision changes.
    function refresh() { syncModel(Reminders.query(root.filter, root.listId, root.searchText)) }
    onFilterChanged: refresh()
    onListIdChanged: refresh()
    onSearchTextChanged: refresh()
    Component.onCompleted: refresh()
    Connections {
        target: Reminders
        function onChanged() { root.refresh() }
    }

    ListModel { id: lm }

    // Minimal diff so rows that stay keep their delegate (swipe state, scroll position).
    function syncModel(target) {
        for (let i = 0; i < target.length; ++i) {
            const t = target[i]
            if (i < lm.count && lm.get(i).id === t.id) {
                lm.set(i, t)
                continue
            }
            let found = -1
            for (let j = i + 1; j < lm.count; ++j) {
                if (lm.get(j).id === t.id) { found = j; break }
            }
            if (found >= 0) {
                lm.move(found, i, 1)
                lm.set(i, t)
            } else {
                lm.insert(i, t)
            }
        }
        if (lm.count > target.length)
            lm.remove(target.length, lm.count - target.length)
    }

    // Constant on purpose: changing `actions` would rebuild the buttons under a swiped row.
    readonly property var swipeActions: [
        { name: "delete", text: qsTr("Delete"), color: KitTheme.red },
        { name: "flag", text: qsTr("Flag"), color: KitTheme.orange },
        { name: "details", text: qsTr("Details"), color: KitTheme.gray }
    ]

    function perform(action, id) {
        if (action === "delete") {
            KitHaptics.notification(KitHaptics.Warning)
            Reminders.remove(id)
        } else if (action === "flag") {
            const r = Reminders.get(id)
            Reminders.update(id, { flagged: !r.flagged })
        } else if (action === "details") {
            openDetails(id)
        }
    }

    // A ListView of its own (not GroupedListView): rows are plain delegates, so removing a row
    // tears it down in order and the swipe buttons never see a half-destroyed model.
    ListView {
        id: view
        objectName: "reminderView"
        anchors.fill: parent
        model: lm
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        bottomMargin: KitTheme.safeBottom + KitTheme.spacing.l
        cacheBuffer: 400
        section.property: "group"
        section.criteria: ViewSection.FullString

        Rectangle {
            parent: view
            z: -1
            anchors.fill: parent
            color: KitTheme.groupedBackground
        }

        section.delegate: Item {
            id: head
            required property string section
            objectName: "sectionHeader"
            width: view.width
            height: section !== "" ? headText.implicitHeight + KitTheme.spacing.xl + KitTheme.spacing.s : KitTheme.spacing.s
            KitText {
                id: headText
                visible: head.section !== ""
                x: KitTheme.margin + KitTheme.spacing.l
                width: head.width - x - KitTheme.margin
                anchors.bottom: parent.bottom
                anchors.bottomMargin: KitTheme.spacing.s - 2
                text: head.section.toUpperCase()
                font: KitTheme.footnote
                color: head.section === qsTr("Overdue") ? KitTheme.red : KitTheme.secondaryLabel
                elide: Text.ElideRight
            }
        }

        delegate: Item {
            id: cell
            required property int index
            required property var model
            objectName: "reminderRow_" + model.id
            readonly property bool isFirst: index === 0 || ListView.previousSection !== ListView.section
            readonly property bool isLast: index === view.count - 1 || ListView.nextSection !== ListView.section
            readonly property real radius: KitTheme.radius.medium + 2
            readonly property alias swipe: sa
            function trigger(name) { sa.trigger(name) }
            readonly property bool opened: sa.opened
            width: view.width
            height: sa.height
            SwipeActions {
                id: sa
                x: KitTheme.insetMargin
                width: parent.width - 2 * KitTheme.insetMargin
                isFirst: cell.isFirst
                isLast: cell.isLast
                cornerRadius: cell.radius
                actions: root.swipeActions
                onTriggered: (name) => root.perform(name, cell.model.id)
                ReminderRow {
                    model: cell.model
                    showList: root.showList
                    onClicked: root.openDetails(cell.model.id)
                    onLongPressed: (x, y) => {
                        menu.rowId = cell.model.id
                        menu.rowFlagged = cell.model.flagged
                        menu.popupFrom(this, x, y)
                    }
                }
            }
        }
        add: Transition {
            ParallelAnimation {
                SpringAnimation { property: "opacity"; from: 0; to: 1; spring: 4; damping: 0.5; epsilon: 0.005 }
            }
        }
        displaced: Transition {
            SpringAnimation { property: "y"; spring: 3.2; damping: 0.32; epsilon: 0.25 }
        }
        remove: Transition {
            SpringAnimation { property: "opacity"; to: 0; spring: 4; damping: 0.5; epsilon: 0.005 }
        }
        footer: Component {
            Item {
                id: foot
                objectName: "addFooter"
                width: view.width
                visible: root.allowAdd
                height: root.allowAdd ? 44 + KitTheme.spacing.l + KitTheme.spacing.s : 0
                Rectangle {
                    x: KitTheme.insetMargin
                    y: KitTheme.spacing.l
                    width: parent.width - 2 * KitTheme.insetMargin
                    height: 44
                    radius: KitTheme.radius.medium + 2
                    color: KitTheme.groupedRowBackground
                    KitIcon {
                        x: KitTheme.margin
                        anchors.verticalCenter: parent.verticalCenter
                        name: "plus"
                        size: 22
                        strokeWidth: 2.4
                        color: root.tint
                    }
                    LineInput {
                        id: addField
                        objectName: "addField"
                        x: 52
                        width: parent.width - x - KitTheme.margin
                        height: parent.height
                        placeholder: qsTr("New Reminder")
                        enterKey: Qt.EnterKeyNext
                        onAccepted: {
                            const t = text.trim()
                            if (t === "")
                                return
                            root.addRequested(t)
                            text = ""
                            KitHaptics.notification(KitHaptics.Success)
                            Qt.callLater(() => view.positionViewAtEnd())
                        }
                        input.onActiveFocusChanged: if (input.activeFocus) Qt.callLater(() => view.positionViewAtEnd())
                    }
                }
            }
        }
    }

    EmptyState {
        objectName: "emptyState"
        visible: root.count === 0
        x: 0
        y: view.topMargin + 70
        width: parent.width
        height: 240
        iconName: root.emptyIcon
        title: root.emptyTitle
        message: root.emptyMessage
    }

    ContextMenu {
        id: menu
        anchors.fill: parent
        property string rowId
        property bool rowFlagged
        items: [
            { text: qsTr("Details"), icon: "info" },
            { text: rowFlagged ? qsTr("Remove Flag") : qsTr("Flag"), icon: "star" },
            { text: qsTr("Delete"), icon: "trash", destructive: true }
        ]
        onTriggered: (i) => root.perform(["details", "flag", "delete"][i], rowId)
    }
}
