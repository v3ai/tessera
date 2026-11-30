import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Tab bar"
    largeTitle: false
    property Item gallery: null

    EmptyState {
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight - tabs.height
        iconName: tabs.currentIndex === 0 ? "home" : tabs.currentIndex === 1 ? "mail" : "settings"
        title: ["Home", "Inbox", "Settings"][tabs.currentIndex]
        message: "Selected tab " + (tabs.currentIndex + 1)
    }
    TabBar {
        id: tabs
        objectName: "tabs"
        anchors.bottom: parent.bottom
        width: parent.width
        model: [{ title: "Home", icon: "home" }, { title: "Inbox", icon: "mail", badge: 3 }, { title: "Settings", icon: "settings" }]
    }
}
