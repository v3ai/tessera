// TabOverview - grid of the open tabs of one group (normal or private). Tap a card to open it,
// swipe it sideways (or tap its x) to close it, "+" opens a new tab in the group, the segmented
// control switches between normal and private tabs.
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Item {
    id: ov

    property var tabsModel: null              // ListModel {tabId, privateTab}
    property var tabItems: []                 // BrowserTab per model row
    property int currentIndex: 0
    property bool privateGroup: false
    property real progress: 0                 // 0 hidden .. 1 shown (spring owned by the root)
    readonly property int groupCount: _count(privateGroup)
    readonly property int otherCount: _count(!privateGroup)

    signal selected(int index)
    signal closeTab(int index)
    signal newTab(bool isPrivate)
    signal groupSelected(bool isPrivate)
    signal done()

    visible: progress > 0.005
    opacity: KitMotion.clamp(progress * 1.4, 0, 1)
    scale: 1.06 - 0.06 * KitMotion.clamp(progress, 0, 1)

    function _count(priv) {
        let n = 0
        if (!tabsModel)
            return 0
        for (let i = 0; i < tabsModel.count; ++i)
            if (tabsModel.get(i).privateTab === priv)
                ++n
        return n
    }
    function refreshThumbnails() {
        for (let i = 0; i < repeater.count; ++i) {
            const c = repeater.itemAt(i)
            if (c)
                c.refresh()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: ov.privateGroup ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.groupedBackground
        Behavior on color { ColorAnimation { duration: KitMotion.normal } }
    }

    // ---------------------------------------------------------------- grid
    Flickable {
        id: flick
        objectName: "tabGrid"
        anchors.fill: parent
        contentWidth: width
        contentHeight: grid.height + 16 + toolbar.height + 16
        topMargin: 16
        boundsBehavior: Flickable.DragAndOvershootBounds
        clip: true

        Flow {
            id: grid
            x: 16
            width: flick.width - 32
            spacing: 16
            readonly property real cardW: (width - spacing) / 2
            Repeater {
                id: repeater
                model: ov.tabsModel
                delegate: TabCard {
                    id: cardItem
                    required property int index
                    required property bool privateTab
                    objectName: "tabCard" + index
                    isPrivate: privateTab
                    visible: privateTab === ov.privateGroup
                    width: visible ? grid.cardW : 0
                    height: visible ? 34 + thumbHeight + 6 : 0
                    thumbHeight: Math.round(grid.cardW * 1.2)
                    tabItem: ov.tabItems[index] || null
                    current: index === ov.currentIndex
                    onSelected: ov.selected(index)
                    onCloseRequested: ov.closeTab(index)
                }
            }
        }
    }

    EmptyState {
        objectName: "overviewEmpty"
        anchors.fill: parent
        anchors.bottomMargin: toolbar.height
        visible: ov.groupCount === 0
        iconName: ov.privateGroup ? "moon" : "globe"
        title: ov.privateGroup ? "No private tabs" : "No tabs"
        message: ov.privateGroup ? "Tap + to browse without saving history." : "Tap + to open a tab."
    }

    // ---------------------------------------------------------------- toolbar
    Item {
        id: toolbar
        objectName: "overviewToolbar"
        anchors.bottom: parent.bottom
        width: parent.width
        height: 52 + KitTheme.safeBottom

        Rectangle {
            anchors.fill: parent
            color: KitTheme.chromeFill
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
        }
        Item {
            id: plus
            objectName: "overviewNew"
            x: 4
            y: 4
            width: 52
            height: 44
            opacity: plusArea.pressed ? 0.5 : 1
            KitIcon { anchors.centerIn: parent; name: "plus"; size: 26; color: KitTheme.accent }
            MouseArea { id: plusArea; anchors.fill: parent; onClicked: { KitHaptics.selection(); ov.newTab(ov.privateGroup) } }
        }
        SegmentedControl {
            id: seg
            objectName: "overviewGroups"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 10
            width: 168
            model: ["Tabs", "Private"]
            currentIndex: ov.privateGroup ? 1 : 0
            onActivated: (i) => ov.groupSelected(i === 1)
        }
        Item {
            objectName: "overviewDone"
            x: parent.width - width - 4
            y: 4
            width: 64
            height: 44
            opacity: doneArea.pressed ? 0.5 : 1
            KitText {
                anchors.centerIn: parent
                text: "Done"
                font.family: KitTheme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: KitTheme.accent
                elide: Text.ElideNone
            }
            MouseArea { id: doneArea; anchors.fill: parent; onClicked: ov.done() }
        }
    }

    // Swallow touches so nothing leaks to the page underneath.
    MouseArea { anchors.fill: parent; z: -1 }
}
