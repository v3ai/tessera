import QtQuick
import Tessera.Kit

// View mode, sort order and hidden files. Writes straight to the backend (remembered per app).
Sheet {
    id: sheet
    objectName: "viewSheet"
    title: "View Options"
    detents: ["medium", "large"]
    mediumFraction: 0.62

    trailing: NavButton { text: "Done"; bold: true; objectName: "viewDone"; onClicked: sheet.dismiss() }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.m
        ListSection {
            header: "Show as"
            Item {
                width: parent.width
                height: 52
                property bool isLast: false
                property bool isFirst: false
                property real cornerRadius: 0
                SegmentedControl {
                    objectName: "viewModeControl"
                    anchors.centerIn: parent
                    width: parent.width - 2 * KitTheme.margin
                    model: ["List", "Icons"]
                    currentIndex: FilesBackend.viewMode === "icons" ? 1 : 0
                    onActivated: (i) => FilesBackend.viewMode = i === 1 ? "icons" : "list"
                }
            }
        }
        ListSection {
            header: "Sort by"
            Repeater {
                model: [{ key: "name", text: "Name" }, { key: "date", text: "Date modified" },
                        { key: "size", text: "Size" }, { key: "kind", text: "Kind" }]
                delegate: ListRow {
                    required property var modelData
                    objectName: "sort_" + modelData.key
                    title: modelData.text
                    checkmark: FilesBackend.sortKey === modelData.key
                    onClicked: { FilesBackend.sortKey = modelData.key; KitHaptics.selection() }
                }
            }
        }
        ListSection {
            ListRow {
                objectName: "sortOrder"
                title: "Order"
                value: FilesBackend.ascending ? "Ascending" : "Descending"
                iconName: FilesBackend.ascending ? "arrow-up" : "arrow-down"
                iconColor: KitTheme.indigo
                onClicked: { FilesBackend.ascending = !FilesBackend.ascending; KitHaptics.selection() }
            }
            ListRow {
                objectName: "showHidden"
                title: "Show hidden files"
                showSwitch: true
                checked: FilesBackend.showHidden
                onToggled: (on) => FilesBackend.showHidden = on
            }
        }
    }
}
