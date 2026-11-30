import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs

// Tab bar like the Kit's, but its tabs may use app-local glyphs (model entries take `icon` (a
// Kit icon name) or `glyph` (a name from PhoneGlyphs.js)). Tabs are "tab<i>".
Item {
    id: root
    property var model: []
    property int currentIndex: 0
    signal selected(int index)
    signal reselected(int index)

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
                        name: tab.modelData.icon !== undefined ? tab.modelData.icon : "info"
                        path: tab.modelData.glyph !== undefined ? Glyphs[tab.modelData.glyph] || "" : ""
                        size: 24
                        strokeWidth: tab.modelData.glyph === "keypad" ? 3.2 : 2
                        color: tab.current ? KitTheme.accent : KitTheme.gray
                        scale: tab.current ? 1.0 : 0.94
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                        Badge {
                            objectName: "tabBadge" + tab.index
                            x: parent.width - 6
                            y: -6
                            count: tab.modelData.badge !== undefined ? tab.modelData.badge : 0
                        }
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tab.modelData.title
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        color: tab.current ? KitTheme.accent : KitTheme.gray
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.currentIndex !== tab.index) {
                            root.currentIndex = tab.index
                            KitHaptics.selection()
                            root.selected(tab.index)
                        } else {
                            root.reselected(tab.index)
                        }
                    }
                    onDoubleClicked: clicked(null)
                }
            }
        }
    }
}
