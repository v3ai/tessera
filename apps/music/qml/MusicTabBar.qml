import QtQuick
import Tessera.Kit

// Local twin of Kit's TabBar that can draw the app glyphs and uses the app tint (Kit's TabBar
// takes icon names only; see docs/core-requests/kit-music.md). Tabs are "tab<i>".
Item {
    id: root
    property var model: []
    property int currentIndex: 0
    property color tint: KitTheme.pink
    signal selected(int index)

    implicitWidth: 393
    implicitHeight: KitTheme.tabBarHeight + KitTheme.safeBottom
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        color: KitTheme.dark ? "#1C1C1E" : "#F9F9FB"  // opaque: content must not show through the labels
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
                    Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        glyph: tab.modelData.icon
                        size: 24
                        color: tab.current ? root.tint : KitTheme.gray
                        scale: tab.current ? 1.0 : 0.94
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tab.modelData.title
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        color: tab.current ? root.tint : KitTheme.gray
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
