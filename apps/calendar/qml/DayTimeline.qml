// DayTimeline - one day: a pinned all-day area, then the scrolling 24 hour grid with event
// blocks and the "now" line.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    property var day: new Date()
    property real hourHeight: 56
    property real scrollShare: 0                // shared scroll position between days (set by DayView)
    signal eventClicked(var occ, var day)
    signal eventLongPressed(var occ, var day, Item source, real x, real y)
    signal userScrolled(real y)

    readonly property alias timeline: flick
    readonly property var occs: { CalendarStore.revision; return CalendarStore.occurrencesFor(H.startOfDay(day), 1)[0] || [] }
    readonly property var allDayOccs: occs.filter(function (o) { return o.allDay })
    readonly property var blocks: H.layoutDay(occs.filter(function (o) { return !o.allDay }), day)
    readonly property real labelW: 56                     // hour gutter
    readonly property real gridTop: 10                    // room for the first label
    readonly property bool isToday: H.sameDay(day, CalendarStore.now)
    readonly property real nowMinutes: CalendarStore.now.getHours() * 60 + CalendarStore.now.getMinutes()
    readonly property real nowY: nowMinutes / 60 * hourHeight

    // ------------------------------------------------------------ pinned all-day area
    // Up to two chips; with more, a "+N more" toggle expands the area on the smooth spring.
    readonly property real chipH: 24
    readonly property real chipGap: 4
    readonly property real moreH: 22
    property bool allDayExpanded: false
    readonly property bool allDayOverflow: allDayOccs.length > 2
    readonly property int allDayRows: allDayExpanded ? allDayOccs.length : Math.min(2, allDayOccs.length)
    readonly property real allDayTarget: allDayOccs.length === 0 ? 0
        : chipGap + allDayRows * (chipH + chipGap) + (allDayOverflow ? moreH : 0) + chipGap
    property real allDayH: allDayTarget
    Behavior on allDayH { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.05 } }

    Item {
        id: allDayArea
        objectName: "allDayArea"
        width: root.width
        height: root.allDayH
        clip: true
        z: 2
        Rectangle {
            anchors.fill: parent
            color: KitTheme.background
        }
        KitText {
            x: 4
            y: root.chipGap
            width: root.labelW - 12
            height: root.chipH
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignRight
            text: "all-day"
            font: KitTheme.caption1
            color: KitTheme.secondaryLabel
        }
        Column {
            id: allDayCol
            x: root.labelW
            y: root.chipGap
            width: root.width - root.labelW - KitTheme.spacing.xs
            spacing: root.chipGap
            Repeater {
                model: root.allDayOccs
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    required property int index
                    objectName: "allDayChip"
                    visible: index < root.allDayRows
                    width: allDayCol.width
                    height: root.chipH
                    radius: 4
                    color: Qt.tint(KitTheme.background, Qt.alpha(modelData.color, KitTheme.dark ? 0.32 : 0.20))
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.title + ", all-day"
                    Rectangle {
                        width: 3
                        height: parent.height
                        topLeftRadius: 4
                        bottomLeftRadius: 4
                        color: chip.modelData.color
                    }
                    KitText {
                        x: 9
                        width: parent.width - 13
                        height: parent.height
                        verticalAlignment: Text.AlignVCenter
                        text: chip.modelData.title
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.footnote.pixelSize
                        font.weight: Font.DemiBold
                        color: KitTheme.label
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.eventClicked(chip.modelData, H.startOfDay(root.day))
                        onPressAndHold: (m) => root.eventLongPressed(chip.modelData, H.startOfDay(root.day), chip, m.x, m.y)
                    }
                }
            }
            Item {
                objectName: "allDayMore"
                visible: root.allDayOverflow
                width: allDayCol.width
                height: root.moreH
                KitText {
                    x: 9
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: root.allDayExpanded ? "Show less" : "+" + (root.allDayOccs.length - 2) + " more"
                    font: KitTheme.footnote
                    color: KitTheme.red
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        KitHaptics.selection()
                        root.allDayExpanded = !root.allDayExpanded
                    }
                }
            }
        }
        Rectangle {
            visible: root.allDayOccs.length > 0
            anchors.bottom: parent.bottom
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
    }

    // ------------------------------------------------------------ hours
    Flickable {
        id: flick
        objectName: "dayTimeline"
        y: root.allDayH
        width: root.width
        height: root.height - y
        contentWidth: width
        contentHeight: root.gridTop + 24 * root.hourHeight + KitTheme.safeBottom + 16
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        Component.onCompleted: contentY = Math.max(0, Math.min(root.scrollShare, contentHeight - height))
        onContentYChanged: if (dragging || flicking) root.userScrolled(contentY)
        Connections {
            target: root
            function onScrollShareChanged() {
                if (!flick.dragging && !flick.flicking)
                    flick.contentY = Math.max(0, Math.min(root.scrollShare, flick.contentHeight - flick.height))
            }
        }

        Item {
            id: grid
            y: root.gridTop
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
                        objectName: "hourLabel"
                        readonly property int hour: index
                        // the current time replaces nearby hour labels on today's page
                        visible: index > 0 && !(root.isToday && Math.abs(index * root.hourHeight - root.nowY) < 12)
                        x: 0
                        y: -height / 2
                        width: root.labelW - 8
                        horizontalAlignment: Text.AlignRight
                        text: H.hourText(index)
                        font: KitTheme.caption1
                        color: KitTheme.secondaryLabel
                    }
                    Rectangle {
                        x: root.labelW
                        width: parent.width - root.labelW
                        height: KitTheme.hairline
                        color: KitTheme.separator
                    }
                }
            }
            Repeater {
                model: root.blocks
                delegate: Rectangle {
                    id: block
                    required property var modelData
                    objectName: "eventBlock"
                    readonly property real areaX: root.labelW + 2
                    readonly property real areaW: grid.width - areaX - KitTheme.spacing.xs
                    readonly property real colW: areaW / modelData.cols
                    readonly property var occ: modelData.occ
                    x: areaX + modelData.col * colW
                    y: modelData.top / 60 * root.hourHeight + 1
                    width: colW - 2
                    height: Math.max(22, (modelData.bottom - modelData.top) / 60 * root.hourHeight - 2)
                    radius: 4
                    color: Qt.tint(KitTheme.background, Qt.alpha(occ.color, KitTheme.dark ? 0.32 : 0.18))
                    opacity: area.pressed ? 0.6 : 1
                    Accessible.role: Accessible.Button
                    Accessible.name: (occ.title !== "" ? occ.title : "New Event") + ", " + H.timeText(occ.start)
                                     + " to " + H.timeText(occ.end) + (occ.location !== "" ? ", " + occ.location : "")
                    Rectangle {
                        width: 3
                        height: parent.height
                        topLeftRadius: 4
                        bottomLeftRadius: 4
                        color: block.occ.color
                    }
                    // The text lives on a layer above the now line: the line runs behind the
                    // glyphs, so titles stay legible.
                    Column {
                        parent: textLayer
                        x: block.x + 8
                        y: block.y + 3
                        width: block.width - 12
                        clip: true
                        height: block.height - 4
                        opacity: block.opacity
                        KitText {
                            objectName: "eventBlockTitle"
                            width: parent.width
                            text: block.occ.title !== "" ? block.occ.title : "New Event"
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.footnote.pixelSize
                            font.weight: Font.DemiBold
                            // a halo in the block colour keeps the glyphs clear of the now line
                            style: Text.Outline
                            styleColor: block.color
                        }
                        KitText {
                            width: parent.width
                            visible: block.height >= 40
                            text: H.timeText(block.occ.start) + (block.occ.location !== "" ? "  " + block.occ.location : "")
                            font: KitTheme.caption1
                            color: KitTheme.secondaryLabel
                            style: Text.Outline
                            styleColor: block.color
                        }
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        onClicked: root.eventClicked(block.occ, H.startOfDay(root.day))
                        onDoubleClicked: root.eventClicked(block.occ, H.startOfDay(root.day))
                        onPressAndHold: (m) => root.eventLongPressed(block.occ, H.startOfDay(root.day), block, m.x, m.y)
                    }
                }
            }
            Item {
                id: textLayer
                anchors.fill: parent
                z: 4
            }
            // now indicator: 1 pt red line from the gutter edge, 7 pt dot at its left end and the
            // current time in the gutter (only on today's page)
            Item {
                objectName: "nowLine"
                visible: root.isToday
                y: root.nowY
                width: grid.width
                z: 3
                KitText {
                    objectName: "nowLabel"
                    x: 0
                    y: -height / 2
                    width: root.labelW - 8
                    horizontalAlignment: Text.AlignRight
                    text: H.timeText(CalendarStore.now)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.caption1.pixelSize
                    font.weight: Font.DemiBold
                    color: KitTheme.red
                }
                Rectangle {
                    x: root.labelW
                    y: -0.5
                    width: parent.width - root.labelW
                    height: 1
                    color: KitTheme.red
                }
                Rectangle {
                    x: root.labelW - 3.5
                    y: -3.5
                    width: 7
                    height: 7
                    radius: 3.5
                    color: KitTheme.red
                }
            }
        }
    }
}
