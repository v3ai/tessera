import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// One list: a smart list (filter today / scheduled / all / flagged / completed) or a custom
// list (filter "list" + listId).
Page {
    id: page
    objectName: "listPage"
    property string filter: "list"
    property string listId: ""
    property string titleText: ""
    property string tintKey: ""
    property string emptyMessage: qsTr("Tap New Reminder to add one.")
    readonly property bool custom: filter === "list"
    readonly property var listInfo: Reminders.lists.find(l => l.id === listId) || ({})
    readonly property color tint: custom ? (KitTheme[listInfo.color] !== undefined ? KitTheme[listInfo.color] : KitTheme.accent)
                                         : KitTheme[tintKey]
    title: custom ? (listInfo.name || "") : titleText
    flickable: rlv.view
    backTitle: qsTr("Lists")

    trailing: NavButton {
        objectName: "moreButton"
        iconName: "ellipsis"
        onClicked: more.present()
    }

    // The list vanished (deleted from a sheet or elsewhere): leave.
    onListInfoChanged: if (custom && listId !== "" && !listInfo.id && stack) Qt.callLater(() => stack.pop())

    ReminderListView {
        id: rlv
        objectName: "reminderList"
        anchors.fill: parent
        filter: page.filter
        listId: page.listId
        tint: page.tint
        showList: !page.custom
        allowAdd: page.filter !== "completed"
        emptyMessage: page.emptyMessage
        onOpenDetails: (id) => details.open(id)
        onAddRequested: (t) => {
            const extra = {}
            if (page.filter === "today")
                extra.due = Dates.toIso(Dates.startOfDay(Reminders.now()))
            if (page.filter === "flagged")
                extra.flagged = true
            Reminders.add(page.custom ? page.listId : Reminders.defaultListId(), t, extra)
        }
    }

    DetailsSheet {
        id: details
        anchors.fill: parent
    }
    ListEditor {
        id: editor
        anchors.fill: parent
    }
    ActionSheet {
        id: more
        objectName: "moreSheet"
        anchors.fill: parent
        actions: page.custom
                 ? [{ text: qsTr("List Info") }, { text: qsTr("Delete Completed") }, { text: qsTr("Delete List"), destructive: true }]
                 : [{ text: qsTr("Delete Completed") }]
        onTriggered: (i) => {
            const act = page.custom ? ["info", "clear", "delete"][i] : "clear"
            if (act === "info")
                editor.open(page.listId)
            else if (act === "clear")
                Reminders.clearCompleted(page.custom ? page.listId : "")
            else
                confirm.present()
        }
    }
    Alert {
        id: confirm
        anchors.fill: parent
        title: qsTr("Delete this list?")
        message: qsTr("All reminders in it are deleted too.")
        actions: [{ text: qsTr("Cancel") }, { text: qsTr("Delete"), destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) Reminders.removeList(page.listId) }
    }
}
