// Tab - one tab of a TabView. Its content is created on first selection and kept alive.
//   Tab { title: "Inbox"; icon: "mail"; badge: 3
//         NavigationStack { initialItem: inboxPage } }     // a stack (or any item)
//   Tab { title: "Settings"; icon: "settings"; page: settingsPage }   // TabView wraps it in a stack
// iconPath (24x24 SVG path data) wins over icon; tint colours the selected item (default accent).
import QtQuick

QtObject {
    property string title
    property string icon: "info"
    property string iconPath
    property int badge: 0                 // > 0 count, -1 dot
    property color tint: KitTheme.accent
    property Component page: null         // root page of a stack TabView creates for this tab
    default property Component content: null
}
