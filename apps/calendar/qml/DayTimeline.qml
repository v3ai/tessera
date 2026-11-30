// DayTimeline - one day: all-day strip, 24 hour grid, event blocks, "now" line.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Flickable {
    id: root
    property var day: new Date()
    property real hourHeight: 56
    property real scrollShare: 0                // shared scroll position between days (set by DayView)
    signal eventClicked(var occ, var day)
    signal eventLongPressed(var occ, var day, Item source, real x, real y)
    signal userScrolled(real y)

    readonly property var occs: { CalendarStore.revision; return CalendarStore.occurrencesFor(H.startOfDay(day), 1)[0] || [] }
    readonly property var allDayOccs: occs.filter(function (o) { return o.allDay })
    readonly property var blocks: H.layoutDay(occs.filter(function (o) { return !o.allDay }), day)
    readonly property real labelW: 52
    readonly property real allDayH: allDayOccs.length > 0 ? 8 + allDayOccs.length * 30 : 0
    readonly property bool isToday: H.sameDay(day, CalendarStore.now)

    contentWidth: width
    contentHeight: allDayH + 24 * hourHeight + KitTheme.safeBottom + 16
    clip: true
    boundsBehavior: Flickable.DragAndOvershootBounds
    flickableDirection: Flickable.VerticalFlick
    Component.onCompleted: contentY = scrollShare
    onContentYChanged: if (dragging || flicking) userScrolled(contentY)
    onScrollShareChanged: if (!dragging && !flicking) contentY = scrollShare

    // all-day chips
    Column {
        id: allDayCol
        x: root.labelW
        y: 4
        width: root.width - root.labelW - KitTheme.margin
        spacing: 4
        Repeater {
            model: root.allDayOccs
            delegate: Rectangle {
                id: chip
                required property var modelData
                objectName: "allDayChip"
                width: parent.width
                height: 26
                radius: 7
                color: Qt.tint(KitTheme.background, Qt.alpha(modelData.color, KitTheme.dark ? 0.35 : 0.22))
                Rectangle {
                    width: 4
                    height: parent.height - 8
                    x: 4
                    anchors.verticalCenter: parent.verticalCenter
                    radius: 2
                    color: chip.modelData.color
                }
                KitText {
                    x: 14
                    width: parent.width - 20
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: chip.modelData.title
                    font: KitTheme.subheadline
                    color: KitTheme.label
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.eventClicked(chip.modelData, H.startOfDay(root.day))
                    onPressAndHold: (m) => root.eventLongPressed(chip.modelData, H.startOfDay(root.day), chip, m.x, m.y)
                }
            }
        }
    }
    KitText {
        x: 4
        y: 4
        visible: root.allDayOccs.length > 0
        width: root.labelW - 8
        height: 26
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignRight
        text: "all-day"
        font: KitTheme.caption2
        color: KitTheme.secondaryLabel
    }

    Item {
        id: grid
        y: root.allDayH
        width: root.width
        height: 24 * root.hourHeight
        Repeater {
            model: 24
            delegate: Item {
                required property int index
                y: index * root.hourHeight
                width: grid.width
                height: root.hourHeight
                KitText {
                    visible: index > 0
                    x: 0
                    y: -9
                    width: root.labelW - 8
                    horizontalAlignment: Text.AlignRight
                    text: H.hourText(index)
                    font: KitTheme.caption2
                    color: KitTheme.secondaryLabel
                }
                Rectangle {
                    x: root.labelW
                    width: parent.width - root.labelW
                    height: KitTheme.hairline
                    color: KitTheme.separator
                    opacity: 0.8
                }
            }
        }
        // empty-slot tap catcher for nothing (reserved)
        Repeater {
            model: root.blocks
            delegate: Rectangle {
                id: block
                required property var modelData
                objectName: "eventBlock"
                readonly property real areaX: root.labelW + 2
                readonly property real areaW: grid.width - areaX - KitTheme.spacing.s
                readonly property real colW: areaW / modelData.cols
                x: areaX + modelData.col * colW
                y: modelData.top / 60 * root.hourHeight + 1
                width: colW - 2
                height: Math.max(20, (modelData.bottom - modelData.top) / 60 * root.hourHeight - 2)
                radius: 7
                color: Qt.tint(KitTheme.background, Qt.alpha(modelData.occ.color, KitTheme.dark ? 0.38 : 0.20))
                opacity: area.pressed ? 0.6 : 1
                Rectangle {
                    x: 0
                    width: 4
                    height: parent.height
                    topLeftRadius: 7
                    bottomLeftRadius: 7
                    color: block.modelData.occ.color
                }
                Column {
                    x: 10
                    y: 3
                    width: parent.width - 14
                    clip: true
                    height: parent.height - 6
                    KitText {
                        width: parent.width
                        text: block.modelData.occ.title !== "" ? block.modelData.occ.title : "New Event"
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.footnote.pixelSize
                        font.weight: Font.DemiBold
                    }
                    KitText {
                        width: parent.width
                        visible: block.height > 38
                        text: block.modelData.occ.location !== "" ? block.modelData.occ.location : H.timeText(block.modelData.occ.start)
                        font: KitTheme.caption1
                        color: KitTheme.secondaryLabel
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    onClicked: root.eventClicked(block.modelData.occ, H.startOfDay(root.day))
                    onDoubleClicked: root.eventClicked(block.modelData.occ, H.startOfDay(root.day))
                    onPressAndHold: (m) => root.eventLongPressed(block.modelData.occ, H.startOfDay(root.day), block, m.x, m.y)
                }
            }
        }
        // now line
        Item {
            objectName: "nowLine"
            visible: root.isToday
            y: (CalendarStore.now.getHours() * 60 + CalendarStore.now.getMinutes()) / 60 * root.hourHeight
            width: grid.width
            Rectangle {
                x: root.labelW - 5
                y: -4
                width: 9
                height: 9
                radius: 4.5
                color: KitTheme.red
            }
            Rectangle {
                x: root.labelW
                y: -1
                width: parent.width - root.labelW
                height: 2
                color: KitTheme.red
            }
        }
    }
}
