// HourlyCard - one-line summary plus a strip of the next 24 hours, sunrise and sunset included.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

GlassCard {
    id: card
    property var fc
    property real nowLocal: 0
    property bool imperial: false
    title: "Hourly forecast"
    iconName: "clock"
    readonly property var items: Fmt.hourlyStrip(fc, nowLocal, 25)
    readonly property alias strip: strip

    KitText {
        id: summary
        objectName: "hourlySummary"
        x: 14
        width: parent.width - 28
        text: Fmt.summary(card.fc, card.nowLocal, card.imperial)
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        color: Sky.ink
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
    }
    Rectangle {
        x: 14
        y: summary.height + 8
        width: parent.width - 28
        height: KitTheme.hairline
        color: Sky.hairline
    }
    ListView {
        id: strip
        objectName: "hourlyStrip"
        y: summary.height + 10
        width: parent.width
        height: 102
        orientation: ListView.Horizontal
        clip: true
        leftMargin: 8
        rightMargin: 8
        boundsBehavior: Flickable.StopAtBounds
        // 24 light cells: no off-screen pre-creation. Cache-buffer delegates are incubated
        // asynchronously, and a location page removed mid-incubation logs
        // "destroyed during incubation" (seen when places are deleted or the app quits).
        cacheBuffer: 0
        model: card.items
        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property bool sun: modelData.type === "sun"
            width: 56
            height: strip.height
            KitText {
                width: parent.width
                y: 8
                horizontalAlignment: Text.AlignHCenter
                text: cell.modelData.label
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.subheadline.pixelSize
                font.weight: cell.index === 0 ? Font.DemiBold : Font.Medium
                color: Sky.ink
            }
            WeatherIcon {
                visible: !cell.sun
                x: (parent.width - size) / 2
                y: 34
                size: 28
                kind: cell.sun ? "clear" : cell.modelData.kind
                isDay: cell.sun ? true : cell.modelData.isDay
            }
            KitIcon {
                visible: cell.sun
                x: (parent.width - size) / 2
                y: 34
                size: 28
                path: cell.sun && cell.modelData.rising ? "M3 19h18M7 19a5 5 0 0 1 10 0M12 7V3M9.5 5.5L12 3l2.5 2.5M4.9 11.3l1.4 1.4M19.1 11.3l-1.4 1.4"
                                                         : "M3 19h18M7 19a5 5 0 0 1 10 0M12 3v4M9.5 5L12 7.5 14.5 5M4.9 11.3l1.4 1.4M19.1 11.3l-1.4 1.4"
                color: "#FFC93C"
                strokeWidth: 1.8
            }
            KitText {
                visible: !cell.sun && cell.modelData.pop >= 30
                width: parent.width
                y: 64
                horizontalAlignment: Text.AlignHCenter
                text: Math.round(cell.modelData.pop) + "%"
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.caption1.pixelSize
                font.weight: Font.DemiBold
                color: Sky.ink
            }
            KitText {
                width: parent.width
                y: 76
                horizontalAlignment: Text.AlignHCenter
                text: cell.sun ? (cell.modelData.rising ? "Sunrise" : "Sunset") : Fmt.temp(cell.modelData.temp, card.imperial)
                font.family: KitTheme.fontFamily
                font.pixelSize: cell.sun ? 13 : 18
                font.weight: Font.Medium
                color: Sky.ink
            }
        }
    }
    // The card's own height: the strip is a ListView, so give the body an explicit extent.
    Item {
        y: summary.height + 10
        width: 1
        height: strip.height
    }
}
