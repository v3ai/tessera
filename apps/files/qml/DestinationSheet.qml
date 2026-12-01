import QtQuick
import Tessera.Kit

// Pick a folder to move or copy items into (a tap-through replacement for dragging).
// cwd == "" shows the locations (phone and removable media); otherwise the subfolders of cwd.
Sheet {
    id: sheet
    objectName: "destinationSheet"
    detents: ["large"]
    property var sources: []
    property string mode: "move"            // "move" | "copy"
    property string cwd: ""
    readonly property bool canChoose: cwd !== "" && !_isSourceDir(cwd)
    readonly property string verb: mode === "copy" ? "Copy" : "Move"
    signal chosen(string destination, string mode)
    signal newFolderRequested(string parentDir)

    function choose(modeName, paths, startAt) {
        mode = modeName
        sources = paths
        cwd = startAt && FilesBackend.exists(startAt) ? startAt : FilesBackend.home
        present("large")
    }
    function _isSourceDir(p) {
        for (let i = 0; i < sources.length; ++i)
            if (p === sources[i] || p.startsWith(sources[i] + "/"))
                return true
        return false
    }
    function up() {
        if (cwd === "")
            return
        const external = FilesBackend.externalLocations().map(e => e.path)
        if (cwd === FilesBackend.home || external.indexOf(cwd) >= 0)
            cwd = ""
        else
            cwd = FilesBackend.parentOf(cwd)
    }

    title: cwd === "" ? "Locations" : FilesBackend.baseName(cwd)
    leading: NavButton { objectName: "destCancel"; text: "Cancel"; onClicked: sheet.dismiss() }
    trailing: NavButton {
        objectName: "destConfirm"
        text: sheet.verb + " Here"
        bold: true
        enabled: sheet.canChoose
        onClicked: {
            const d = sheet.cwd
            sheet.dismiss()
            sheet.chosen(d, sheet.mode)
        }
    }

    FolderModel {
        id: subfolders
        path: sheet.cwd
        foldersOnly: true
        showHidden: false
    }

    // Locations root
    InsetGroupedList {
        objectName: "destLocations"
        anchors.fill: parent
        visible: sheet.cwd === ""
        topPadding: KitTheme.spacing.m
        ListSection {
            ListRow {
                objectName: "destPhone"
                title: "On This Phone"
                iconName: "home"
                iconColor: KitTheme.blue
                chevron: true
                onClicked: sheet.cwd = FilesBackend.home
            }
            Repeater {
                model: FilesBackend.externalLocations()
                delegate: ListRow {
                    required property var modelData
                    title: modelData.name
                    iconName: "tray"
                    iconColor: KitTheme.gray
                    chevron: true
                    onClicked: sheet.cwd = modelData.path
                }
            }
        }
    }

    GroupedListView {
        id: list
        objectName: "destList"
        anchors.fill: parent
        visible: sheet.cwd !== ""
        model: subfolders
        topMargin: KitTheme.spacing.s
        header: Item {
            width: list.width
            height: 2 * KitTheme.rowHeight + KitTheme.spacing.l
            Rectangle {
                x: KitTheme.insetMargin
                y: KitTheme.spacing.s
                width: parent.width - 2 * KitTheme.insetMargin
                height: 2 * upRow.height
                radius: KitTheme.radius.medium + 2
                color: KitTheme.groupedRowBackground
            }
            ListRow {
                objectName: "destNewFolder"
                x: KitTheme.insetMargin
                y: KitTheme.spacing.s + upRow.height
                width: parent.width - 2 * KitTheme.insetMargin
                title: "New Folder"
                iconName: "plus"
                iconColor: KitTheme.green
                isFirst: false
                isLast: true
                cornerRadius: KitTheme.radius.medium + 2
                onClicked: sheet.newFolderRequested(sheet.cwd)
            }
            ListRow {
                id: upRow
                objectName: "destUp"
                x: KitTheme.insetMargin
                y: KitTheme.spacing.s
                width: parent.width - 2 * KitTheme.insetMargin
                title: "Up"
                iconName: "chevron-left"
                iconColor: KitTheme.gray
                isFirst: true
                isLast: false
                cornerRadius: KitTheme.radius.medium + 2
                onClicked: sheet.up()
            }
        }
        rowDelegate: Component {
            ListRow {
                required property var model
                required property int index
                objectName: "destRow"
                title: model.name
                subtitle: model.detail
                iconName: "folder"
                iconColor: KitTheme.blue
                chevron: true
                enabled: !sheet._isSourceDir(model.path)
                onClicked: sheet.cwd = model.path
            }
        }
    }

    EmptyState {
        anchors.centerIn: parent
        visible: subfolders.count === 0
        iconName: "folder"
        title: "No folders here"
        message: sheet.canChoose ? sheet.verb + " Here puts the items in this folder." : ""
    }
}
