// Screenshot scene: navigation stack, bars, large title, swipe rows, pull to refresh.
// Loaded by make-screens.sh through TESSERA_APP_SHOT_QML (not part of the Kit module).
import QtQuick
import Tessera.Kit

AppWindow {
    id: win
    title: "Kit navigation"

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: rootPage
        function pushDetail() { push(detailPage, {}) }
    }

    Component {
        id: rootPage
        Page {
            id: page
            objectName: "navigationPage"
            title: "Mailboxes"
            leading: NavButton { text: "Edit" }
            trailing: [
                NavButton { objectName: "shareButton"; iconName: "share"; accessibleName: "Share" },
                NavButton { objectName: "addButton"; iconName: "plus"; accessibleName: "New"; onClicked: nav.pushDetail() }
            ]
            InsetGroupedList {
                id: list
                objectName: "list"
                anchors.fill: parent
                ListSection {
                    header: "Inboxes"
                    ListRow { objectName: "pushRow"; title: "All Inboxes"; iconName: "tray"; iconColor: KitTheme.blue; value: "12"; chevron: true; onClicked: nav.pushDetail() }
                    ListRow { title: "Personal"; iconName: "person"; iconColor: KitTheme.green; value: "3"; chevron: true }
                    ListRow { title: "Work"; iconName: "folder"; iconColor: KitTheme.orange; chevron: true }
                }
                ListSection {
                    header: "Swipe rows"
                    footer: "Swipe left for actions, right to pin. A long swipe runs the edge action."
                    SwipeActions {
                        objectName: "swipeFirst"
                        actions: [{ name: "delete", text: "Delete", style: "destructive" }, { name: "flag", text: "Flag", color: KitTheme.orange }]
                        leadingActions: [{ name: "pin", text: "Pin", icon: "star", color: KitTheme.orange }]
                        ListRow { title: "Meeting notes"; subtitle: "Swipe left or right" }
                    }
                    SwipeActions {
                        objectName: "swipeSecond"
                        actions: [{ name: "archive", text: "Archive", color: KitTheme.teal }]
                        ListRow { title: "Shopping list" }
                    }
                }
                ListSection {
                    header: "More"
                    Repeater {
                        model: 16
                        delegate: ListRow {
                            required property int index
                            title: "Folder " + (index + 1)
                            value: index % 3 === 0 ? "4" : ""
                            chevron: true
                        }
                    }
                }
            }
            PullToRefresh {
                id: ptr
                objectName: "pullToRefresh"
                flickable: list
                onRefresh: refreshing = true
            }
        }
    }

    Component {
        id: detailPage
        Page {
            objectName: "detailPage"
            title: "All Inboxes"
            subtitle: "Updated just now"
            largeTitle: false
            trailing: [
                NavButton { iconName: "search"; accessibleName: "Search" },
                NavButton { iconName: "ellipsis"; accessibleName: "More" },
                NavButton { text: "Done"; prominent: true; onClicked: nav.pop() }
            ]
            InsetGroupedList {
                anchors.fill: parent
                ListSection {
                    Repeater {
                        model: 20
                        delegate: ListRow {
                            required property int index
                            title: ["Ana Ruiz", "Ben Okafor", "Chen Wei", "Dara Lind"][index % 4]
                            subtitle: ["Lunch on Friday?", "Draft attached", "Re: plans", "Photos from the trip"][index % 4]
                            value: (9 + index % 3) + ":4" + index % 10
                        }
                    }
                }
            }
        }
    }
}
