// ClockTabBar - the Kit TabBar with a selection tint (Clock is orange). Local copy until the
// Kit bar reads a per-app tint (docs/core-requests/kit-clock.md). Same API and object names
// as TabBar: model [{ title, icon, badge? }], currentIndex, selected(i), items "tab<i>".
import QtQuick
import Tessera.Kit

Item {
    id: root
    property var model: []
    property int currentIndex: 0
    property color tint: KitTheme.orange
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
                readonly property color color: current ? root.tint : KitTheme.gray
                width: root.width / Math.max(1, root.model.length)
                height: KitTheme.tabBarHeight
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.title
                Accessible.selected: current
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    KitIcon {
                        objectName: "tabIcon"
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: tab.modelData.icon
                        size: 24
                        color: tab.color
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
                        objectName: "tabTitle"
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tab.modelData.title
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.caption2.pixelSize - 1
                        font.weight: Font.Medium
                        color: tab.color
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
