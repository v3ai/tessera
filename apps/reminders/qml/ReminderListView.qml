import QtQuick
import Tessera.Kit

// A live, grouped list of reminders for one filter (see ReminderStore.query), with swipe
// actions, a context menu and an inline "New Reminder" row at the end.
//
// Quick add: tapping the empty area below the rows (or the "New Reminder" row) starts a new
// row with the keyboard up; Return adds it and starts the next one, Return on an empty row,
// tapping elsewhere or scrolling ends adding (an empty row is dropped). Tapping a row edits its
// title in place; the "i" button of the edited row opens Details.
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
    property bool inlineEdit: true         // tap a row = edit its title in place (else open Details)
    property string viewName: "reminderView"   // objectName of the inner ListView (tests, scripts)
    property string editingId: ""          // the row whose title is being edited
    property bool adding: false            // the "New Reminder" row is being typed into
    // Custom lists hide completed reminders unless shown; a summary line above the rows
    // ("3 Completed  ·  Clear", Show / Hide) appears while any exist.
    property bool showCompleted: false
    readonly property bool customList: filter === "list"
    property int completedCount: 0
    // Rows that leave the list once completed stay for 1.5 s first (a second tap takes it back).
    readonly property bool completedLeave: (customList && !showCompleted)
                                           || ["today", "scheduled", "flagged", "all", "search"].indexOf(filter) >= 0
    readonly property int completeDelay: 1500
    readonly property alias view: view
    readonly property alias model: lm
    readonly property int count: lm.count
    signal openDetails(string id)
    signal addRequested(string title)

    // Rows follow the store: re-queried whenever its revision changes.
    function refresh() {
        let rows = Reminders.query(root.filter, root.listId, root.searchText)
        if (customList) {
            completedCount = rows.filter(r => r.completed).length
            if (!showCompleted)
                rows = rows.filter(r => !r.completed)
        } else {
            completedCount = 0
        }
        syncModel(rows)
    }
    onShowCompletedChanged: refresh()
    function clearCompleted() {
        if (Reminders.clearCompleted(root.listId) > 0)
            KitHaptics.notification(KitHaptics.Success)
    }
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

    // Section header colour: Overdue in red; in All (and search) the list's own colour.
    function sectionColor(section) {
        if (section === qsTr("Overdue"))
            return KitTheme.red
        if (filter === "all" || filter === "search") {
            const l = Reminders.lists.find(x => x.name === section)
            if (l && KitTheme[l.color] !== undefined)
                return KitTheme[l.color]
        }
        return KitTheme.secondaryLabel
    }

    // ---- quick add / inline edit
    function startAdding() {
        if (!allowAdd || !view.footerItem)
            return
        view.footerItem.field.forceActive()
    }
    function endEditing() {                // ends adding or inline editing (commits, drops empties)
        if (adding || editingId !== "")
            focusSink.forceActiveFocus()
    }
    // An emptied title keeps the old one. `keepsFocus`: the field still has the focus (Return),
    // so the keyboard goes down; on blur the focus already went somewhere else.
    function commitTitle(id, text, keepsFocus) {
        const t = text.trim()
        const r = Reminders.get(id)
        if (t !== "" && r.id !== undefined && t !== r.title)
            Reminders.update(id, { title: t })
        if (editingId === id) {
            editingId = ""
            if (keepsFocus)
                focusSink.forceActiveFocus()
        }
    }
    function _commitDraft(field) {
        const t = field.text.trim()
        if (t === "")
            return false
        root.addRequested(t)
        field.text = ""
        KitHaptics.notification(KitHaptics.Success)
        Qt.callLater(() => view.positionViewAtEnd())
        return true
    }

    // Takes the focus when editing ends, so the keyboard goes down.
    Item {
        id: focusSink
        objectName: "focusSink"
    }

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
        objectName: root.viewName
        anchors.fill: parent
        model: lm
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        bottomMargin: KitTheme.safeBottom + KitTheme.spacing.l
        cacheBuffer: 400
        onMovementStarted: root.endEditing()
        section.property: "group"
        section.criteria: ViewSection.FullString

        Rectangle {
            parent: view
            z: -1
            anchors.fill: parent
            color: KitTheme.groupedBackground
        }
        // The empty area below the last row: a tap starts a new reminder (or ends editing).
        MouseArea {
            objectName: "emptyArea"
            parent: view
            readonly property real areaTop: view.footerItem ? view.footerItem.y + view.footerItem.height + view.contentItem.y : 0
            y: Math.max(0, areaTop)
            width: view.width
            height: Math.max(0, view.height - y)
            enabled: root.allowAdd || root.editingId !== ""
            onClicked: {
                if (root.adding || root.editingId !== "")
                    root.endEditing()
                else
                    root.startAdding()
            }
        }

        section.delegate: Item {
            id: head
            required property string section
            objectName: "sectionHeader"
            readonly property alias label: headText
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
                color: root.sectionColor(head.section)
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
                    commitDelay: root.completedLeave ? root.completeDelay : KitMotion.slow + KitMotion.fast
                    editing: root.editingId !== "" && root.editingId === cell.model.id
                    onClicked: (x, y) => {
                        if (!root.inlineEdit) {
                            root.openDetails(cell.model.id)
                            return
                        }
                        root.editingId = cell.model.id
                        focusTitle(x, y)
                    }
                    onTitleCommitted: (t, keep) => root.commitTitle(cell.model.id, t, keep)
                    onInfoClicked: root.openDetails(cell.model.id)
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
        header: Component {
            Item {
                id: summary
                objectName: "completedSummary"
                width: view.width
                readonly property bool shown: root.customList && root.completedCount > 0
                visible: shown
                height: shown ? 36 : 0
                Row {
                    x: KitTheme.margin + KitTheme.spacing.l
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: KitTheme.spacing.s
                    KitText {
                        objectName: "completedCount"
                        text: qsTr("%1 Completed").arg(root.completedCount)
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                    }
                    KitText {
                        text: "\u00B7"
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                    }
                    KitText {
                        objectName: "clearCompleted"
                        text: qsTr("Clear")
                        font: KitTheme.subheadline
                        color: root.tint
                        Accessible.role: Accessible.Button
                        Accessible.name: text
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -10
                            onClicked: root.clearCompleted()
                        }
                    }
                }
                KitText {
                    objectName: "showCompleted"
                    anchors.right: parent.right
                    anchors.rightMargin: KitTheme.margin + KitTheme.spacing.l
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.showCompleted ? qsTr("Hide") : qsTr("Show")
                    font: KitTheme.subheadline
                    color: root.tint
                    Accessible.role: Accessible.Button
                    Accessible.name: root.showCompleted ? qsTr("Hide Completed") : qsTr("Show Completed")
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -10
                        onClicked: {
                            KitHaptics.selection()
                            root.showCompleted = !root.showCompleted
                        }
                    }
                }
            }
        }
        footer: Component {
            Item {
                id: foot
                objectName: "addFooter"
                width: view.width
                visible: root.allowAdd
                height: root.allowAdd ? 44 + KitTheme.spacing.l + KitTheme.spacing.s : 0
                property alias field: addField
                Rectangle {
                    x: KitTheme.insetMargin
                    y: KitTheme.spacing.l
                    width: parent.width - 2 * KitTheme.insetMargin
                    height: 44
                    radius: KitTheme.radius.medium + 2
                    color: KitTheme.groupedRowBackground
                    // "+" while idle; the empty completion ring of a new row while typing
                    KitIcon {
                        x: KitTheme.margin
                        anchors.verticalCenter: parent.verticalCenter
                        name: "plus"
                        size: 22
                        strokeWidth: 2.4
                        color: root.tint
                        opacity: root.adding ? 0 : 1
                        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy } }
                    }
                    Rectangle {
                        objectName: "draftCircle"
                        x: 6 + 22 - width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        radius: 12
                        color: "transparent"
                        border.width: 1.6
                        border.color: Qt.alpha(KitTheme.secondaryLabel, 0.75)
                        opacity: root.adding ? 1 : 0
                        scale: root.adding ? 1 : 0.6
                        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy } }
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                    }
                    LineInput {
                        id: addField
                        objectName: "addField"
                        x: 52
                        width: parent.width - x - KitTheme.margin
                        height: parent.height
                        placeholder: root.adding ? "" : qsTr("New Reminder")
                        enterKey: Qt.EnterKeyNext
                        onAccepted: {
                            // Return adds the row and keeps the keyboard up for the next one;
                            // Return on an empty row ends adding.
                            if (!root._commitDraft(addField))
                                root.endEditing()
                        }
                        input.onActiveFocusChanged: {
                            if (input.activeFocus) {
                                root.adding = true
                                Qt.callLater(() => view.positionViewAtEnd())
                            } else {
                                root._commitDraft(addField)     // tapping elsewhere keeps typed text
                                root.adding = false
                            }
                        }
                    }
                }
            }
        }
    }

    EmptyState {
        objectName: "emptyState"
        visible: root.count === 0 && !root.adding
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
