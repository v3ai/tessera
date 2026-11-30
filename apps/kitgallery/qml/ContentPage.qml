import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Content"
    property Item gallery: null
    readonly property var iconNames: ["home", "search", "plus", "check", "xmark", "star", "heart", "bell", "folder", "person",
        "trash", "share", "clock", "mail", "wifi", "calendar", "camera", "lock", "globe", "moon", "sun", "pencil", "copy", "settings"]

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Avatar"
            Item {
                width: parent.width
                height: 76
                Row {
                    anchors.centerIn: parent
                    spacing: 12
                    Avatar { name: "Ada Lovelace"; size: 48 }
                    Avatar { name: "Grace Hopper"; size: 48 }
                    Avatar { name: "Linus"; size: 48 }
                    Avatar { name: "Katherine Johnson"; size: 48 }
                    Avatar { name: "Alan Turing"; size: 48 }
                }
            }
        }
        ListSection {
            header: "Badge"
            Item {
                width: parent.width
                height: 56
                Row {
                    anchors.centerIn: parent
                    spacing: 24
                    Badge { count: 3 }
                    Badge { count: 42 }
                    Badge { count: 120 }
                    Badge { dot: true }
                    Badge { count: 7; tint: KitTheme.blue }
                }
            }
        }
        ListSection {
            header: "Empty state"
            Item {
                width: parent.width
                height: 300
                EmptyState {
                    anchors.fill: parent
                    iconName: "tray"
                    title: "No messages"
                    message: "Messages you receive will show up here."
                    actionText: "Compose"
                }
            }
        }
        ListSection {
            header: "Icons"
            footer: "Original line icons, recolourable. Add new ones in apps/kit/qml/KitIcons.js."
            Item {
                width: parent.width
                height: grid.height + 24
                Grid {
                    id: grid
                    anchors.centerIn: parent
                    columns: 6
                    spacing: 18
                    Repeater {
                        model: page.iconNames
                        delegate: KitIcon { required property string modelData; name: modelData; size: 28; color: KitTheme.accent }
                    }
                }
            }
        }
    }
}
