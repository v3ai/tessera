// HourlyCard - one-line summary plus a strip of the next 24 hours, sunrise and sunset included.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt
import "Glyphs.js" as Glyphs

GlassCard {
    id: card
    property var fc
    property real nowLocal: 0
    property bool imperial: false
    title: "Hourly forecast"
    glyph: Glyphs.clock
    readonly property var items: Fmt.hourlyStrip(fc, nowLocal, 25)
    readonly property alias strip: strip

    KitText {
        id: summary
        objectName: "hourlySummary"
        x: 16
        width: parent.width - 32
        text: Fmt.summary(card.fc, card.nowLocal, card.imperial)
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.callout.pixelSize
        maximumLineCount: 2
        color: Sky.ink
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
    }
    Rectangle {
        x: 16
        y: summary.height + 8
        width: parent.width - 32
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
            width: 58
            height: strip.height
            Accessible.role: Accessible.StaticText
            Accessible.name: cell.sun ? cell.modelData.label + ", " + (cell.modelData.rising ? "sunrise" : "sunset")
                                      : (cell.index === 0 ? "Now" : Fmt.hhmm(cell.modelData.t)) + ", "
                                        + Fmt.temp(cell.modelData.temp, card.imperial).replace("°", " degrees") + ", "
                                        + Fmt.kindWord(cell.modelData.kind)
                                        + (cell.modelData.pop >= 20 ? ", " + Math.round(cell.modelData.pop) + " percent chance of rain" : "")
            KitText {
                width: parent.width
                y: 8
                horizontalAlignment: Text.AlignHCenter
                text: cell.modelData.label
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.subheadline.pixelSize
                font.weight: Font.DemiBold
                color: Sky.ink
            }
            WeatherIcon {
                visible: !cell.sun
                x: (parent.width - size) / 2
                y: 34
                size: 26
                kind: cell.sun ? "clear" : cell.modelData.kind
                isDay: cell.sun ? true : cell.modelData.isDay
            }
            Glyph {
                visible: cell.sun
                x: (parent.width - size) / 2
                y: 34
                size: 26
                path: cell.sun && cell.modelData.rising ? Glyphs.sunrise : Glyphs.sunset
                color: Sky.sunGlyph
                strokeWidth: 1.8
            }
            KitText {
                visible: !cell.sun && cell.modelData.pop >= 20
                width: parent.width
                y: 61
                horizontalAlignment: Text.AlignHCenter
                text: Math.round(cell.modelData.pop) + "%"
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.caption1.pixelSize
                font.weight: Font.DemiBold
                color: Sky.precipInk
            }
            KitText {
                width: parent.width
                y: 74
                horizontalAlignment: Text.AlignHCenter
                text: cell.sun ? (cell.modelData.rising ? "Sunrise" : "Sunset") : Fmt.temp(cell.modelData.temp, card.imperial)
                font.family: KitTheme.fontFamily
                font.pixelSize: cell.sun ? KitTheme.footnote.pixelSize : KitTheme.title3.pixelSize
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
