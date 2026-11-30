import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Lists"
    property Item gallery: null
    property int refreshes: 0
    property string swiped: ""

    InsetGroupedList {
        id: list
        objectName: "list"
        anchors.fill: parent

        ListSection {
            header: "Row variants"
            ListRow { objectName: "rowValue"; title: "Value and chevron"; value: "Home"; chevron: true }
            ListRow { objectName: "rowSwitch"; title: "Airplane mode"; showSwitch: true; checked: false }
            ListRow { objectName: "rowDetail"; title: "Storage"; subtitle: "12.4 GB of 64 GB used"; chevron: true }
            ListRow { title: "Wi-Fi"; iconName: "wifi"; iconColor: KitTheme.blue; value: "Home network"; chevron: true }
            ListRow { title: "Notifications"; iconName: "bell"; iconColor: KitTheme.red; chevron: true }
            ListRow { title: "Selected option"; checkmark: true }
            ListRow { title: "Delete account"; destructive: true }
        }
        ListSection {
            header: "Swipe actions"
            footer: "Swipe a row to the left. A long swipe runs the first action."
            SwipeActions {
                objectName: "swipeFirst"
                actions: [{ name: "delete", text: "Delete", color: KitTheme.red }, { name: "flag", text: "Flag", color: KitTheme.orange }]
                onTriggered: (name) => page.swiped = name
                ListRow { title: "Meeting notes"; subtitle: "Swipe left" }
            }
            SwipeActions {
                actions: [{ name: "archive", text: "Archive", color: KitTheme.teal }]
                onTriggered: (name) => page.swiped = name
                ListRow { title: "Shopping list" }
            }
        }
        ListSection {
            header: "State"
            ListRow { objectName: "refreshCount"; title: "Pull to refresh count"; value: String(page.refreshes) }
            ListRow { objectName: "swipedAction"; title: "Last swipe action"; value: page.swiped === "" ? "none" : page.swiped }
        }
    }

    PullToRefresh {
        id: ptr
        objectName: "pullToRefresh"
        flickable: list
        onRefresh: { refreshing = true; done.start() }
    }
    Timer {
        id: done
        interval: 900
        onTriggered: { ptr.refreshing = false; page.refreshes++ }
    }
}
