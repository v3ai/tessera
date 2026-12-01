// Screenshot scene: a page with a bottom toolbar.
// Loaded by make-screens.sh through TESSERA_APP_SHOT_QML (not part of the Kit module).
import QtQuick
import Tessera.Kit

AppWindow {
    id: win
    title: "Kit toolbar"

    NavigationStack {
        anchors.fill: parent
        initialItem: Component {
            Page {
                objectName: "toolbarPage"
                title: "Folders"
                trailing: NavButton { text: "Edit" }
                toolbar: [
                    NavButton { iconName: "folder"; accessibleName: "New folder" },
                    BarSpacer { flexible: true },
                    NavButton { iconName: "share"; accessibleName: "Share" },
                    NavButton { iconName: "pencil"; accessibleName: "Compose" }
                ]
                InsetGroupedList {
                    objectName: "list"
                    anchors.fill: parent
                    ListSection {
                        header: "On this phone"
                        Repeater {
                            model: 18
                            delegate: ListRow {
                                required property int index
                                title: ["Notes", "Recipes", "Work", "Travel", "Ideas", "Shared"][index % 6] + (index >= 6 ? " " + (Math.floor(index / 6) + 1) : "")
                                iconName: "folder"
                                iconColor: KitTheme.orange
                                value: String((index * 7) % 23 + 1)
                                chevron: true
                            }
                        }
                    }
                }
            }
        }
    }
}
