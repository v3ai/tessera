// DailyCard - the ten-day forecast: weekday, condition, low, range bar, high.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

GlassCard {
    id: card
    property var fc
    property real nowLocal: 0
    property bool imperial: false
    title: Math.min(10, fc && fc.daily ? fc.daily.length : 10) + "-day forecast"
    iconName: "calendar"
    bottomPadding: 4

    readonly property var days: fc && fc.daily ? fc.daily.slice(0, 10) : []
    readonly property real lowest: days.length ? Math.min.apply(null, days.map(d => d.min)) : 0
    readonly property real highest: days.length ? Math.max.apply(null, days.map(d => d.max)) : 20
    readonly property var wet: ({ drizzle: 1, rain: 1, heavyrain: 1, sleet: 1, snow: 1, thunder: 1 })

    Column {
        width: parent.width
        Repeater {
            model: card.days
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                objectName: "dayRow" + index
                width: card.width
                height: 50
                Rectangle {
                    visible: row.index > 0
                    x: 14
                    width: parent.width - 28
                    height: KitTheme.hairline
                    color: Sky.hairline
                }
                KitText {
                    x: 14
                    width: 66
                    anchors.verticalCenter: parent.verticalCenter
                    text: Fmt.dayName(row.modelData.t, card.nowLocal)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                }
                WeatherIcon {
                    x: 84
                    y: row.modelData.pop >= 30 && card.wet[row.modelData.kind] ? 4 : 11
                    size: 28
                    kind: row.modelData.kind
                    isDay: true
                }
                KitText {
                    visible: row.modelData.pop >= 30 && card.wet[row.modelData.kind] === 1
                    x: 76
                    y: 32
                    width: 44
                    horizontalAlignment: Text.AlignHCenter
                    text: Math.round(row.modelData.pop) + "%"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.caption1.pixelSize
                    font.weight: Font.DemiBold
                    color: Sky.ink
                }
                KitText {
                    x: 124
                    width: 38
                    horizontalAlignment: Text.AlignRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: Fmt.temp(row.modelData.min, card.imperial)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.inkSecondary
                }
                RangeBar {
                    x: 172
                    width: parent.width - 172 - 14 - 44
                    anchors.verticalCenter: parent.verticalCenter
                    lo: row.modelData.min
                    hi: row.modelData.max
                    from: card.lowest
                    to: card.highest
                    current: row.index === 0 && card.fc ? card.fc.current.temp : undefined
                }
                KitText {
                    x: parent.width - 14 - 38
                    width: 38
                    horizontalAlignment: Text.AlignRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: Fmt.temp(row.modelData.max, card.imperial)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                }
            }
        }
    }
}
