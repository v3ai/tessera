import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

Page {
    id: page
    objectName: "homePage"
    title: qsTr("Reminders")
    flickable: homeList
    readonly property var counts: Reminders.counts
    readonly property bool searching: search.active || search.text !== ""

    trailing: NavButton {
        objectName: "addListButton"
        text: qsTr("Add List")
        onClicked: _listEditor().open("")
    }

    function openSmart(filter, title, tint, empty) {
        stack.push(Qt.resolvedUrl("ListPage.qml"), { filter: filter, titleText: title, tintKey: tint, emptyMessage: empty })
    }
    function openList(id) {
        stack.push(Qt.resolvedUrl("ListPage.qml"), { filter: "list", listId: id })
    }

    InsetGroupedList {
        id: homeList
        objectName: "homeList"
        anchors.fill: parent
        bottomPadding: KitTheme.safeBottom + 76

        Item {
            width: parent.width
            height: 52
            SearchField {
                id: search
                objectName: "searchField"
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                y: 4
                placeholder: qsTr("Search")
                onActiveChanged: if (active) page.scrollToTop()
            }
        }
        Item {
            id: grid
            width: parent.width
            readonly property real gap: 12
            readonly property real tileW: (width - 2 * KitTheme.insetMargin - gap) / 2
            height: 3 * 84 + 2 * gap + KitTheme.spacing.xxl
            Repeater {
                model: [
                    { key: "today", title: qsTr("Today"), icon: "calendar", color: "blue",
                      empty: qsTr("Nothing due today.") },
                    { key: "scheduled", title: qsTr("Scheduled"), icon: "clock", color: "red",
                      empty: qsTr("Reminders with a date show up here.") },
                    { key: "flagged", title: qsTr("Flagged"), icon: "", color: "orange",
                      empty: qsTr("Flag a reminder to find it quickly.") },
                    { key: "all", title: qsTr("All"), icon: "tray", color: "gray",
                      empty: qsTr("You have no open reminders.") },
                    { key: "completed", title: qsTr("Completed"), icon: "check", color: "green",
                      empty: qsTr("Finished reminders end up here.") }
                ]
                delegate: SmartTile {
                    required property int index
                    required property var modelData
                    objectName: "tile_" + modelData.key
                    x: KitTheme.insetMargin + (index % 2) * (grid.tileW + grid.gap)
                    y: Math.floor(index / 2) * (84 + grid.gap)
                    width: grid.tileW
                    height: 84
                    title: modelData.title
                    iconName: modelData.icon
                    iconPath: modelData.key === "flagged" ? Dates.flagPath : ""
                    tint: KitTheme[modelData.color]
                    count: page.counts[modelData.key]
                    onClicked: page.openSmart(modelData.key, modelData.title, modelData.color, modelData.empty)
                }
            }
        }
        ListSection {
            header: qsTr("My Lists")
            Repeater {
                model: Reminders.lists
                delegate: ListRow {
                    required property var modelData
                    objectName: "listRow_" + modelData.id
                    iconName: modelData.icon
                    iconColor: KitTheme[modelData.color]
                    title: modelData.name
                    value: String(Reminders.openCounts[modelData.id])
                    chevron: true
                    onClicked: page.openList(modelData.id)
                    onLongPressed: (x, y) => {
                        listMenu.listId = modelData.id
                        listMenu.popupFrom(this, x, y)
                    }
                }
            }
        }
    }

    // Search results replace the lists while the field is in use.
    Rectangle {
        id: results
        objectName: "searchResults"
        visible: page.searching
        y: page.headerHeight + KitTheme.spacing.s + 44
        width: parent.width
        height: parent.height - y
        color: KitTheme.groupedBackground
        ReminderListView {
            objectName: "resultsList"
            anchors.fill: parent
            filter: "search"
            searchText: search.text
            showList: true
            allowAdd: false
            emptyIcon: "search"
            emptyTitle: search.text === "" ? qsTr("Search Reminders") : qsTr("No Results")
            emptyMessage: search.text === "" ? qsTr("Find titles, notes and subtasks.") : ""
            inlineEdit: false
            viewName: "searchView"
            onOpenDetails: (id) => _details().open(id)
        }
    }

    // Bottom bar.
    Rectangle {
        id: bottomBar
        objectName: "bottomBar"
        visible: !page.searching
        anchors.bottom: parent.bottom
        width: parent.width
        height: 50 + KitTheme.safeBottom
        color: KitTheme.chromeFill
        Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
        KitButton {
            objectName: "newReminderButton"
            x: KitTheme.margin
            y: 3
            style: "plain"
            iconName: "plus"
            text: qsTr("New Reminder")
            onClicked: _details().open("", { listId: Reminders.defaultListId() })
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
    function _listEditor() {
        listEditorLoader.active = true
        return listEditorLoader.item
    }
    Loader {
        id: listEditorLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: ListEditor {
            id: listEditor
            anchors.fill: parent
            onSaved: (id) => page.openList(id)
        }
    }
    ContextMenu {
        id: listMenu
        anchors.fill: parent
        property string listId
        items: [{ text: qsTr("List Info"), icon: "pencil" }, { text: qsTr("Delete List"), icon: "trash", destructive: true }]
        onTriggered: (i) => {
            if (i === 0)
                _listEditor().open(listId)
            else
                deleteList.present()
        }
    }
    Alert {
        id: deleteList
        anchors.fill: parent
        title: qsTr("Delete this list?")
        message: qsTr("All reminders in it are deleted too.")
        actions: [{ text: qsTr("Cancel") }, { text: qsTr("Delete"), destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) Reminders.removeList(listMenu.listId) }
    }
}
