// DailyCard - the ten-day forecast: weekday, condition, low, range bar, high. Tap a row for the
// day's details.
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
    title: Math.min(10, fc && fc.daily ? fc.daily.length : 10) + "-day forecast"
    glyph: Glyphs.calendar
    bottomPadding: 4
    signal dayClicked(int day)

    readonly property var days: fc && fc.daily ? fc.daily.slice(0, 10) : []
    readonly property real lowest: days.length ? Math.min.apply(null, days.map(d => d.min)) : 0
    readonly property real highest: days.length ? Math.max.apply(null, days.map(d => d.max)) : 20
    readonly property real rowHeight: 54
    // Column layout (est. from the spec): day | glyph | low | bar | high
    readonly property real dayWidth: 82
    readonly property real glyphColumn: 40
    readonly property real tempWidth: 44
    readonly property real barGap: 12

    Column {
        width: parent.width
        Repeater {
            model: card.days
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                objectName: "dayRow" + index
                readonly property bool showPop: row.modelData.pop >= 20
                width: card.width
                height: card.rowHeight
                Accessible.role: Accessible.Button
                Accessible.name: (row.index === 0 ? "Today" : Fmt.dayLong(row.modelData.t)) + ", low "
                                 + Fmt.temp(row.modelData.min, card.imperial).replace("°", "") + ", high "
                                 + Fmt.temp(row.modelData.max, card.imperial).replace("°", "") + ", " + Fmt.kindWord(row.modelData.kind)
                Rectangle {
                    visible: row.index > 0
                    x: 16
                    width: parent.width - 32
                    height: KitTheme.hairline
                    color: Sky.hairline
                }
                Rectangle {
                    anchors.fill: parent
                    color: Sky.pressedFill
                    visible: rowArea.pressed
                }
                KitText {
                    x: 16
                    width: card.dayWidth
                    anchors.verticalCenter: parent.verticalCenter
                    text: Fmt.dayName(row.modelData.t, card.nowLocal)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                }
                WeatherIcon {
                    x: 16 + card.dayWidth + (card.glyphColumn - size) / 2
                    y: row.showPop ? 6 : (row.height - size) / 2
                    size: 26
                    kind: row.modelData.kind
                    isDay: true
                }
                KitText {
                    visible: row.showPop
                    x: 16 + card.dayWidth - 4
                    y: 33
                    width: card.glyphColumn + 8
                    horizontalAlignment: Text.AlignHCenter
                    text: Math.round(row.modelData.pop) + "%"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.caption1.pixelSize
                    font.weight: Font.DemiBold
                    color: Sky.precipInk
                }
                KitText {
                    objectName: "dayLow"
                    x: 16 + card.dayWidth + card.glyphColumn
                    width: card.tempWidth
                    horizontalAlignment: Text.AlignRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: Fmt.temp(row.modelData.min, card.imperial)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.inkSecondary
                }
                RangeBar {
                    x: 16 + card.dayWidth + card.glyphColumn + card.tempWidth + card.barGap
                    width: parent.width - x - card.barGap - card.tempWidth - 16
                    anchors.verticalCenter: parent.verticalCenter
                    lo: row.modelData.min
                    hi: row.modelData.max
                    from: card.lowest
                    to: card.highest
                    current: row.index === 0 && card.fc ? card.fc.current.temp : undefined
                }
                KitText {
                    objectName: "dayHigh"
                    x: parent.width - 16 - card.tempWidth
                    width: card.tempWidth
                    horizontalAlignment: Text.AlignRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: Fmt.temp(row.modelData.max, card.imperial)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                }
                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    onClicked: card.dayClicked(row.index)
                    onDoubleClicked: card.dayClicked(row.index)
                }
            }
        }
    }
}
