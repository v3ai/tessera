import QtQuick
import Tessera.Kit

// The whole gallery as an Item so tests can instantiate it without a Window.
// Overlays (sheet, action sheet, alert, context menu) are siblings of the content
// they cover; the context menu blurs `appContent`.
Item {
    id: root
    objectName: "gallery"

    property alias stack: nav
    property alias sheet: sheet
    property alias actionSheet: actionSheet
    property alias alert: alert
    property alias menu: menu
    property string lastAction: ""

    readonly property var routes: ({
        "navigation": "NavigationPage.qml",
        "lists": "ListsPage.qml",
        "controls": "ControlsPage.qml",
        "presentation": "PresentationPage.qml",
        "content": "ContentPage.qml",
        "tabs": "TabsPage.qml",
        "motion": "MotionPage.qml"
    })

    // Used by screenshot scripts and tests: go("controls")
    function go(name) {
        if (nav.depth > 1)
            nav.popToRoot()
        nav.push(Qt.resolvedUrl(routes[name]), { "gallery": root })
    }

    Item {
        id: appContent
        anchors.fill: parent

        NavigationStack {
            id: nav
            objectName: "nav"
            anchors.fill: parent
            initialItem: Component { HomePage { gallery: root } }
        }
    }

    Sheet {
        id: sheet
        objectName: "sheet"
        anchors.fill: parent
        title: "New reminder"
        InsetGroupedList {
            anchors.fill: parent
            ListSection {
                ListRow { title: "Title"; value: "Buy bread" }
                ListRow { title: "Notes"; value: "None" }
            }
            ListSection {
                header: "Repeat"
                ListRow { title: "Never"; checkmark: true }
                ListRow { title: "Daily" }
                ListRow { title: "Weekly" }
            }
        }
    }
    ActionSheet {
        id: actionSheet
        objectName: "actionSheet"
        anchors.fill: parent
        title: "Delete this item?"
        message: "This action cannot be undone."
        actions: [{ text: "Delete", destructive: true }, { text: "Move to archive" }]
        onTriggered: (index) => root.lastAction = "Action sheet: " + actions[index].text
        onCancelled: root.lastAction = "Action sheet: cancelled"
    }
    Alert {
        id: alert
        objectName: "alert"
        anchors.fill: parent
        title: "Empty trash?"
        message: "Items in the trash will be deleted permanently."
        actions: [{ text: "Cancel" }, { text: "Empty", destructive: true, bold: true }]
        onTriggered: (index) => root.lastAction = "Alert: " + actions[index].text
    }
    ContextMenu {
        id: menu
        objectName: "menu"
        anchors.fill: parent
        backdropSource: appContent
        items: [{ text: "Copy", icon: "copy" }, { text: "Share", icon: "share" }, { text: "Delete", icon: "trash", destructive: true }]
        onTriggered: (index) => root.lastAction = "Menu: " + items[index].text
    }
}
