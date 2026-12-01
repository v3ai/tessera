// Screenshot scene: TabView with the floating tab bar.
// Loaded by make-screens.sh through TESSERA_APP_SHOT_QML (not part of the Kit module).
import QtQuick
import Tessera.Kit

AppWindow {
    id: win
    title: "Kit tabs"

    Component {
        id: listPage
        Page {
            objectName: "tabsPage"
            title: "Library"
            trailing: NavButton { iconName: "plus"; accessibleName: "Add" }
            InsetGroupedList {
                objectName: "list"
                anchors.fill: parent
                ListSection {
                    header: "Recent"
                    Repeater {
                        model: 14
                        delegate: ListRow {
                            required property int index
                            title: ["Morning walk", "Groceries", "Trip plan", "Book club", "Recipes", "Garden"][index % 6]
                            subtitle: "Edited " + (index + 1) + " days ago"
                            iconName: ["star", "list", "globe", "calendar", "heart", "folder"][index % 6]
                            iconColor: [KitTheme.orange, KitTheme.blue, KitTheme.green, KitTheme.purple, KitTheme.red, KitTheme.teal][index % 6]
                            chevron: true
                        }
                    }
                }
            }
        }
    }
    Component {
        id: plainPage
        Page { title: "Search" }
    }

    TabView {
        objectName: "tabView"
        anchors.fill: parent
        Tab { title: "Library"; icon: "list"; page: listPage }
        Tab { title: "Shared"; icon: "person"; badge: 2; page: plainPage }
        Tab { title: "Favorites"; icon: "star"; page: plainPage }
        Tab { title: "Search"; icon: "search"; page: plainPage }
    }
}
