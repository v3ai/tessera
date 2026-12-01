// TabBar - bottom tab bar (icon + label, optional badge). It extends under the home
// indicator: place it at the bottom edge of the window, its height includes the safe area.
//   TabBar { anchors.bottom: parent.bottom; width: parent.width
//            model: [{ title: "Home", icon: "home" }, { title: "Inbox", icon: "mail", badge: 3 }]
//            onSelected: (i) => stack.currentIndex = i }
// Tab items are named "tab<i>".
import QtQuick

Item {
    id: root
    property var model: []
    property int currentIndex: 0
    signal selected(int index)

    implicitWidth: 393
    implicitHeight: KitTheme.tabBarHeight + KitTheme.safeBottom
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        color: KitTheme.chromeFill
    }
    Rectangle {
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    Row {
        width: parent.width
        height: KitTheme.tabBarHeight
        Repeater {
            model: root.model
            delegate: Item {
                id: tab
                required property int index
                required property var modelData
                objectName: "tab" + index
                readonly property bool current: root.currentIndex === index
                width: root.width / Math.max(1, root.model.length)
                height: KitTheme.tabBarHeight
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    KitIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: tab.modelData.icon
                        size: 24
                        color: tab.current ? KitTheme.accent : KitTheme.gray
                        filled: false
                        scale: tab.current ? 1.0 : 0.94
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                        Badge {
                            x: parent.width - 6
                            y: -6
                            count: tab.modelData.badge !== undefined ? tab.modelData.badge : 0
                        }
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tab.modelData.title
                        // Fixed size (an enlarged-item viewer serves large text); follows Bold Text.
                        font: KitTheme.fixed.tabBarLabel
                        color: tab.current ? KitTheme.accent : KitTheme.gray
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.currentIndex !== tab.index) {
                            root.currentIndex = tab.index
                            KitHaptics.selection()
                        }
                        root.selected(tab.index)
                    }
                }
            }
        }
    }
}
