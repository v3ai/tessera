// TabOverview - grid of the open tabs of one group (normal or private), spec 5.5. Tap a card to
// open it, swipe it sideways (or tap its x) to close it, long press it for its menu. The bottom bar
// has "+" (new tab in the group), the "N Tabs" group button (menu: Tabs / Private) and Done.
//
// The background is drawn by the root under the tab layer (`backgroundColor`), so the current page
// can zoom into its card's frame between the background and the cards (`cardRect`).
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
    property int zoomIndex: currentIndex      // the card the page zooms into / out of
    property bool zoom: true                  // false: cards simply fade in (reduced motion)
    readonly property int groupCount: _count(privateGroup)
    readonly property int otherCount: _count(!privateGroup)
    readonly property int normalCount: _count(false)
    readonly property int privateCount: _count(true)
    readonly property color backgroundColor: privateGroup ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.groupedBackground
    readonly property real thumbHeight: Math.round(grid.cardW * (height > 0 && width > 0 ? height / width : 2))

    signal selected(int index)
    signal closeTab(int index)
    signal newTab(bool isPrivate)
    signal groupSelected(bool isPrivate)
    signal done()
    signal cardLongPressed(int index, Item card, real x, real y)
    signal doneLongPressed(Item item)

    // Local tokens (spec 5.5, est.).
    readonly property real margin: 16
    readonly property real columnGap: 16
    readonly property real rowGap: 20
    readonly property real barHeight: 52

    // Kept visible (opacity 0) while closed so the grid stays laid out for the zoom's target frame.
    opacity: progress > 0.005 ? 1 : 0
    enabled: progress > 0.005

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
    function card(i) { return repeater.itemAt(i) }
    // Scrolls the grid so card i is fully visible above the bottom bar.
    function revealCard(i) {
        grid.forceLayout()
        const c = repeater.itemAt(i)
        if (!c || !c.visible)
            return
        const top = c.y - ov.margin
        const bottom = c.y + c.height + ov.margin - (flick.height - bar.height)
        let y = flick.contentY
        if (y > top) y = top
        if (y < bottom) y = bottom
        flick.contentY = Math.max(-flick.topMargin, Math.min(y, Math.max(-flick.topMargin, flick.contentHeight - flick.height)))
    }
    // Card i's thumbnail in ov's coordinates (null if it is not shown).
    function cardRect(i) {
        grid.forceLayout()
        const c = repeater.itemAt(i)
        if (!c || !c.visible)
            return null
        // From the grid slot, not the card: cards are still scaled down while the overview opens.
        const p = grid.mapToItem(ov, c.x, c.y)
        return Qt.rect(p.x, p.y, c.width, c.thumbHeight)
    }

    // ---------------------------------------------------------------- grid
    Flickable {
        id: flick
        objectName: "tabGrid"
        anchors.fill: parent
        contentWidth: width
        contentHeight: grid.height + ov.margin + bar.height + ov.margin
        topMargin: KitTheme.safeTop + ov.margin
        boundsBehavior: Flickable.DragAndOvershootBounds
        clip: true

        Grid {
            id: grid
            x: ov.margin
            width: flick.width - 2 * ov.margin
            columns: 2
            columnSpacing: ov.columnGap
            rowSpacing: ov.rowGap
            readonly property real cardW: (width - columnSpacing) / 2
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
                    width: grid.cardW
                    thumbHeight: ov.thumbHeight
                    tabItem: ov.tabItems[index] || null
                    current: index === ov.currentIndex
                    // Opening: the zooming page lands on this card, the others grow in from 0.92.
                    readonly property bool zoomTarget: index === ov.zoomIndex && ov.zoom
                    opacity: zoomTarget ? KitMotion.clamp((ov.progress - 0.85) / 0.15, 0, 1)
                                        : KitMotion.clamp(ov.progress * 1.4, 0, 1)
                    scale: zoomTarget ? 1 : 0.92 + 0.08 * KitMotion.clamp(ov.progress, 0, 1)
                    onSelected: ov.selected(index)
                    onCloseRequested: ov.closeTab(index)
                    onLongPressed: (x, y) => ov.cardLongPressed(index, cardItem, x, y)
                }
            }
        }
    }

    EmptyState {
        objectName: "overviewEmpty"
        anchors.fill: parent
        anchors.bottomMargin: bar.height
        visible: ov.groupCount === 0
        opacity: KitMotion.clamp(ov.progress * 1.4, 0, 1)
        iconName: ov.privateGroup ? "lock" : "globe"
        title: ov.privateGroup ? "Private Browsing" : "No tabs"
        message: ov.privateGroup ? "Pages you visit in private tabs are not added to History, and their cookies are deleted when you close them."
                                 : "Tap + to open a tab."
    }

    // ---------------------------------------------------------------- bottom bar
    Item {
        id: bar
        objectName: "overviewToolbar"
        anchors.bottom: parent.bottom
        width: parent.width
        height: ov.barHeight + KitTheme.safeBottom
        opacity: KitMotion.clamp(ov.progress * 1.4, 0, 1)

        Rectangle {
            anchors.fill: parent
            color: ov.privateGroup ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 4 : 2.6) : KitTheme.chromeFill
            Behavior on color { ColorAnimation { duration: KitMotion.normal } }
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
            Accessible.role: Accessible.Button
            Accessible.name: ov.privateGroup ? "New Private Tab" : "New Tab"
            KitIcon { anchors.centerIn: parent; name: "plus"; size: 26; color: ov.privateGroup ? "white" : KitTheme.accent }
            MouseArea { id: plusArea; anchors.fill: parent; onClicked: { KitHaptics.selection(); ov.newTab(ov.privateGroup) } }
        }
        // "N Tabs" / "Private" with a small chevron: picks the group.
        Item {
            id: groupButton
            objectName: "overviewGroups"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4
            width: groupRow.width + 24
            height: 44
            opacity: groupArea.pressed ? 0.5 : 1
            Accessible.role: Accessible.Button
            Accessible.name: groupLabel.text
            Row {
                id: groupRow
                anchors.centerIn: parent
                spacing: 4
                KitText {
                    id: groupLabel
                    objectName: "overviewGroupLabel"
                    anchors.verticalCenter: parent.verticalCenter
                    text: ov.privateGroup ? (ov.groupCount === 1 ? "1 Private Tab" : ov.groupCount + " Private Tabs")
                                          : (ov.groupCount === 1 ? "1 Tab" : ov.groupCount + " Tabs")
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: ov.privateGroup ? "white" : KitTheme.label
                    elide: Text.ElideNone
                }
                KitIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-down"
                    size: 12
                    strokeWidth: 2.6
                    color: ov.privateGroup ? Qt.rgba(1, 1, 1, 0.7) : KitTheme.secondaryLabel
                }
            }
            MouseArea {
                id: groupArea
                anchors.fill: parent
                onClicked: groupMenu.popupFrom(groupButton, groupButton.width / 2, 0, [
                    { text: ov.normalCount === 1 ? "1 Tab" : ov.normalCount + " Tabs", icon: ov.privateGroup ? "globe" : "check" },
                    { text: "Private (" + ov.privateCount + ")", icon: ov.privateGroup ? "check" : "lock" }
                ])
            }
        }
        Item {
            id: doneButton
            objectName: "overviewDone"
            x: parent.width - width - 4
            y: 4
            width: 64
            height: 44
            opacity: doneArea.pressed ? 0.5 : 1
            Accessible.role: Accessible.Button
            Accessible.name: "Done"
            KitText {
                anchors.centerIn: parent
                text: "Done"
                font.family: KitTheme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: ov.privateGroup ? "white" : KitTheme.accent
                elide: Text.ElideNone
            }
            MouseArea {
                id: doneArea
                anchors.fill: parent
                onClicked: ov.done()
                onPressAndHold: ov.doneLongPressed(doneButton)
            }
        }
    }

    ContextMenu {
        id: groupMenu
        objectName: "groupMenu"
        anchors.fill: parent
        onTriggered: (i) => ov.groupSelected(i === 1)
    }

    // Swallow touches so nothing leaks to the page underneath.
    MouseArea { anchors.fill: parent; z: -1 }
}
