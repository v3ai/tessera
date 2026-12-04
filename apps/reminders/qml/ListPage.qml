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

    // Large title in the list colour. Kit's Page has no title colour yet
    // (docs/core-requests/kit-reminders.md #6): tint its title text from here.
    property Item _largeTitleText: null
    function _find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = _find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    Component.onCompleted: {
        const box = _find(page, "largeTitle")
        _largeTitleText = box && box.children.length > 0 ? box.children[0] : null
    }
    Binding {
        when: page._largeTitleText !== null
        target: page._largeTitleText
        property: "color"
        value: page.tint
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
        onOpenDetails: (id) => _details().open(id)
        onAddRequested: (t) => {
            const extra = {}
            if (page.filter === "today")
                extra.due = Dates.toIso(Dates.startOfDay(Reminders.now()))
            if (page.filter === "flagged")
                extra.flagged = true
            Reminders.add(page.custom ? page.listId : Reminders.defaultListId(), t, extra)
        }
    }

    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _details() {
        detailsLoader.active = true
        return detailsLoader.item
    }
    Loader {
        id: detailsLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: DetailsSheet {
            id: details
            anchors.fill: parent
        }
    }
    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _editor() {
        editorLoader.active = true
        return editorLoader.item
    }
    Loader {
        id: editorLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: ListEditor {
            id: editor
            anchors.fill: parent
        }
    }
    ActionSheet {
        id: more
        objectName: "moreSheet"
        anchors.fill: parent
        actions: page.custom
                 ? [{ text: rlv.showCompleted ? qsTr("Hide Completed") : qsTr("Show Completed") },
                    { text: qsTr("List Info") }, { text: qsTr("Delete Completed") }, { text: qsTr("Delete List"), destructive: true }]
                 : [{ text: qsTr("Delete Completed") }]
        onTriggered: (i) => {
            const act = page.custom ? ["toggle", "info", "clear", "delete"][i] : "clear"
            if (act === "toggle")
                rlv.showCompleted = !rlv.showCompleted
            else if (act === "info")
                _editor().open(page.listId)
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
