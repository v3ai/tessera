import QtQuick
import Tessera.Kit

// Recents tab: files opened lately, newest first.
Page {
    id: page
    objectName: "recentsPage"
    title: "Recents"
    property real bottomInset: 0

    readonly property var items: FilesBackend.revision >= 0 ? FilesBackend.recents() : []

    function tint(name) { return KitTheme[name] !== undefined ? KitTheme[name] : KitTheme.gray }

    FileOpener {
        id: opener
        stack: page.stack
        bottomInset: page.bottomInset
        onExternalOpened: toast.show("Opening in another app")
    }

    trailing: NavButton {
        objectName: "clearRecents"
        text: "Clear"
        visible: page.items.length > 0
        onClicked: clearSheet.present()
    }

    InsetGroupedList {
        id: list
        objectName: "recentsList"
        anchors.fill: parent
        visible: page.items.length > 0
        bottomPadding: page.bottomInset + KitTheme.spacing.l
        ListSection {
            header: "Recently opened"
            Repeater {
                model: page.items
                delegate: ListRow {
                    id: row
                    required property var modelData
                    objectName: "recentRow"
                    title: modelData.name
                    subtitle: modelData.detail
                    value: modelData.modifiedText
                    iconName: modelData.icon
                    iconColor: page.tint(modelData.color)
                    onClicked: opener.open(modelData.path)
                    onLongPressed: (x, y) => { menu.target = modelData.path; menu.popupFrom(row, x, y) }
                    FileTile { row: row; kind: modelData.kind; path: modelData.path; tint: row.iconColor }
                }
            }
        }
    }

    EmptyState {
        objectName: "recentsEmpty"
        visible: page.items.length === 0
        anchors.centerIn: parent
        width: parent.width
        height: 220
        iconName: "clock"
        title: "No recent files"
        message: "Files you open show up here."
    }

    Toast { id: toast; bottomOffset: page.bottomInset + 16 }

    ContextMenu {
        id: menu
        objectName: "recentMenu"
        anchors.fill: parent
        property string target
        items: [{ text: "Open", icon: "search" }, { text: "Show in Folder", icon: "folder" },
                { text: "Remove from Recents", icon: "xmark", destructive: true }]
        onTriggered: (i) => {
            if (i === 0) opener.open(target)
            else if (i === 1) opener.showInFolder(target)
            else FilesBackend.removeRecent(target)
        }
    }
    ActionSheet {
        id: clearSheet
        anchors.fill: parent
        title: "Clear recents?"
        message: "Your files are not touched."
        actions: [{ text: "Clear Recents", destructive: true }]
        onTriggered: FilesBackend.clearRecents()
    }
}
