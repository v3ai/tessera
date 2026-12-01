import QtQuick
import Tessera.Kit

// Recents tab (4.5): files opened through the app and files changed lately in the standard
// folders, newest first, grouped by day ("Today", "Yesterday", "Previous 7 Days", ...). Icons by
// default; the more menu switches to a list and clears the recents.
Page {
    id: page
    objectName: "recentsPage"
    title: "Recents"
    property real bottomInset: 0
    property bool listView: false

    readonly property var items: FilesBackend.revision >= 0 ? FilesBackend.recents() : []
    // [{title, items: [...]}] in order of appearance.
    readonly property var groups: {
        const out = []
        for (const it of items) {
            if (out.length === 0 || out[out.length - 1].title !== it.group)
                out.push({ title: it.group, items: [] })
            out[out.length - 1].items.push(it)
        }
        return out
    }
    readonly property var groupTitles: groups.map(g => g.title)

    function tint(name) { return KitTheme[name] !== undefined ? KitTheme[name] : KitTheme.gray }
    function nameOf(it) { return FilesBackend.showExtensions ? it.name : FilesBackend.displayName(it.name, false, it.kind) }
    function showMenu(item, x, y, path) {
        menu.target = path
        KitHaptics.impact(KitHaptics.Medium)
        menu.popupFrom(item, x, y)
    }

    FileOpener {
        id: opener
        stack: page.stack
        bottomInset: page.bottomInset
        onExternalOpened: toast.show("Opening in another app")
    }

    trailing: NavButton {
        objectName: "recentsMore"
        iconName: "ellipsis"
        onClicked: moreMenu.popupAt(page.width - 24, KitTheme.navBarHeight + 8, [
            page.listView ? { text: "Icons" } : { text: "Icons", icon: "check" },
            page.listView ? { text: "List", icon: "check" } : { text: "List" },
            { text: "Clear Recents", icon: "trash", destructive: true }])
    }

    Flickable {
        id: flick
        objectName: "recentsList"
        anchors.fill: parent
        visible: page.items.length > 0
        contentWidth: width
        contentHeight: column.height + page.bottomInset + KitTheme.spacing.xl
        boundsBehavior: Flickable.DragAndOvershootBounds
        Column {
            id: column
            width: flick.width
            Repeater {
                model: page.groups
                delegate: Column {
                    id: group
                    required property var modelData
                    width: column.width
                    KitText {
                        objectName: "recentGroup"
                        x: KitTheme.margin
                        height: implicitHeight + KitTheme.spacing.l
                        verticalAlignment: Text.AlignBottom
                        text: group.modelData.title
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.title3.pixelSize
                        font.weight: Font.DemiBold
                        bottomPadding: KitTheme.spacing.s
                    }
                    // Icons
                    Grid {
                        visible: !page.listView
                        x: KitTheme.margin
                        columns: 3
                        Repeater {
                            model: page.listView ? [] : group.modelData.items
                            delegate: Item {
                                id: cell
                                required property var modelData
                                objectName: "recentRow"
                                width: Math.floor((column.width - 2 * KitTheme.margin) / 3)
                                height: 150
                                Accessible.role: Accessible.Button
                                Accessible.name: modelData.name + ", " + modelData.modifiedText
                                FileGlyph {
                                    id: thumb
                                    x: (parent.width - width) / 2
                                    y: 6
                                    width: 96
                                    height: 76
                                    path: cell.modelData.path
                                    kind: cell.modelData.kind
                                    iconName: cell.modelData.icon
                                    colorName: cell.modelData.color
                                    scale: tap.pressed ? 0.95 : 1
                                    Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
                                }
                                KitText {
                                    id: nameLabel
                                    x: 4
                                    y: thumb.y + thumb.height + 6
                                    width: parent.width - 8
                                    text: page.nameOf(cell.modelData)
                                    font: KitTheme.caption1
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideMiddle
                                }
                                KitText {
                                    x: 4
                                    y: nameLabel.y + nameLabel.height + 1
                                    width: parent.width - 8
                                    text: cell.modelData.modifiedText
                                    font.family: KitTheme.fontFamily
                                    font.pixelSize: KitTheme.caption1.pixelSize - 1
                                    color: KitTheme.secondaryLabel
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                MouseArea {
                                    id: tap
                                    anchors.fill: parent
                                    onClicked: opener.open(cell.modelData.path, thumb)
                                    onPressAndHold: (m) => page.showMenu(thumb, m.x - thumb.x, m.y - thumb.y, cell.modelData.path)
                                }
                            }
                        }
                    }
                    // List
                    Item {
                        visible: page.listView
                        width: column.width
                        height: visible ? section.height : 0
                        ListSection {
                            id: section
                            x: KitTheme.margin
                            width: parent.width - 2 * KitTheme.margin
                            Repeater {
                                model: page.listView ? group.modelData.items : []
                                delegate: ListRow {
                                    id: row
                                    required property var modelData
                                    objectName: "recentRow"
                                    title: page.nameOf(modelData)
                                    subtitle: modelData.detail
                                    value: modelData.modifiedText
                                    iconName: modelData.icon
                                    iconColor: page.tint(modelData.color)
                                    onClicked: opener.open(modelData.path)
                                    onLongPressed: (x, y) => page.showMenu(row, x, y, modelData.path)
                                    FileTile { row: row; kind: modelData.kind; path: modelData.path; tint: row.iconColor }
                                }
                            }
                        }
                    }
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
        title: "No Recent Files"
        message: "Files you open or create recently will appear here."
    }

    Toast { id: toast; bottomOffset: page.bottomInset + 16 }

    ContextMenu {
        id: moreMenu
        objectName: "recentsMoreMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            if (i === 0) page.listView = false
            else if (i === 1) page.listView = true
            else clearSheet.present()
        }
    }
    ContextMenu {
        id: menu
        objectName: "recentMenu"
        anchors.fill: parent
        property string target
        items: [{ text: "Open", icon: "search" }, { text: "Show in Enclosing Folder", icon: "folder" },
                { text: "Remove from Recents", icon: "xmark", destructive: true }]
        onTriggered: (i) => {
            if (i === 0) opener.open(target)
            else if (i === 1) opener.showInFolder(target)
            else FilesBackend.removeRecent(target)
        }
    }
    ActionSheet {
        id: clearSheet
        objectName: "clearRecentsSheet"
        anchors.fill: parent
        title: "Clear Recents?"
        message: "Your files are not touched."
        actions: [{ text: "Clear Recents", destructive: true }]
        onTriggered: FilesBackend.clearRecents()
    }
}
