// DetailTiles - the square detail tiles under the forecast cards: UV, sunset/sunrise, wind (full
// width), precipitation, feels like, humidity, visibility, pressure. Tiles of one row stick under
// the pinned header together (they share `y`); tapping a tile asks for its detail sheet.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt
import "Glyphs.js" as Glyphs

Item {
    id: tiles
    property var fc
    property real nowLocal: 0
    property bool imperial: false
    property color fill: Sky.cardFill("cloudy", 1, false)
    property real stickY: -1e9                  // pinned header line in this item's coordinates
    readonly property real spacing: 12
    readonly property real tileSize: (width - spacing) / 2
    readonly property var cur: fc ? fc.current : ({})
    readonly property var today: fc && fc.daily.length > 0 ? fc.daily[0] : null
    readonly property var tomorrow: fc && fc.daily.length > 1 ? fc.daily[1] : null
    readonly property bool sunIsUp: today ? nowLocal >= today.sunrise && nowLocal < today.sunset : true
    signal tileClicked(string metric)
    height: flow.height

    component Tile: GlassCard {
        property string metric
        width: tiles.tileSize
        height: tiles.tileSize
        fill: tiles.fill
        stickY: tiles.stickY - y
        tappable: true
        fixedHeight: true
        onClicked: tiles.tileClicked(metric)
    }
    component Big: KitText {
        x: 16
        width: parent.width - 32
        font.family: KitTheme.displayFontFamily
        font.pixelSize: KitTheme.largeTitle.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
    }
    component Label: KitText {
        x: 16
        width: parent.width - 32
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.title3.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
    }
    // The sentence at the bottom of a tile.
    component Note: KitText {
        x: 16
        width: parent.width - 32
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.footnote.pixelSize
        color: Sky.ink
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        maximumLineCount: 3
    }

    Flow {
        id: flow
        width: parent.width
        spacing: tiles.spacing

        // ------------------------------------------------------------ UV
        Tile {
            objectName: "tileUv"
            metric: "uv"
            title: "UV index"
            glyph: Glyphs.sunRays
            Big { text: String(Math.round(tiles.cur.uv)) }
            Label { y: 40; text: Fmt.uvLabel(tiles.cur.uv) }
            Rectangle {
                x: 16
                y: 74
                width: parent.width - 32
                height: 4
                radius: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Sky.uvRamp[0] }
                    GradientStop { position: 0.3; color: Sky.uvRamp[1] }
                    GradientStop { position: 0.6; color: Sky.uvRamp[2] }
                    GradientStop { position: 0.8; color: Sky.uvRamp[3] }
                    GradientStop { position: 1.0; color: Sky.uvRamp[4] }
                }
                Rectangle {
                    objectName: "uvDot"
                    x: Math.max(0, Math.min(parent.width - width, tiles.cur.uv / 11 * parent.width - width / 2))
                    anchors.verticalCenter: parent.verticalCenter
                    width: 9
                    height: 9
                    radius: 4.5
                    color: Sky.ink
                    border.width: 2
                    border.color: Sky.ringColor
                }
            }
            Note {
                y: 88
                text: tiles.cur.uv >= 3 && tiles.today ? "Use sun protection until " + Fmt.hhmm(tiles.today.sunset - 3600000 * 2) + "."
                                                       : "Low for the rest of the day."
            }
        }

        // ------------------------------------------------------------ sunset / sunrise
        Tile {
            id: sunTile
            objectName: "tileSun"
            metric: "conditions"
            title: tiles.sunIsUp ? "Sunset" : "Sunrise"
            glyph: tiles.sunIsUp ? Glyphs.sunset : Glyphs.sunrise
            readonly property real progress: Fmt.sunProgress(tiles.today, tiles.nowLocal)
            readonly property real cx: width / 2
            readonly property real amp: 22
            readonly property real horizon: 82
            Big {
                text: tiles.today ? Fmt.hhmm(tiles.sunIsUp ? tiles.today.sunset : (tiles.nowLocal < tiles.today.sunrise ? tiles.today.sunrise : (tiles.tomorrow ? tiles.tomorrow.sunrise : tiles.today.sunrise))) : "--"
            }
            // Daylight curve: one period of a cosine across the tile; the hump above the horizon
            // is the day (it crosses the horizon at 21 % and 79 % of the width).
            readonly property real dayStart: tiles.today ? tiles.today.t : 0
            readonly property real f: {
                const d = tiles.today
                if (!d)
                    return 0.5
                const t = tiles.nowLocal
                if (t < d.sunrise)
                    return 0.21 * KitMotion.clamp((t - dayStart) / Math.max(1, d.sunrise - dayStart), 0, 1)
                if (t < d.sunset)
                    return 0.21 + 0.58 * (t - d.sunrise) / Math.max(1, d.sunset - d.sunrise)
                return 0.79 + 0.21 * KitMotion.clamp((t - d.sunset) / Math.max(1, dayStart + 86400000 - d.sunset), 0, 1)
            }
            function curveX(f) { return 16 + f * (width - 32) }
            function curveY(f) { return horizon + 0.6 * amp - 1.6 * amp * (0.5 + 0.5 * Math.cos(2 * Math.PI * (f - 0.5))) }
            Canvas {
                width: parent.width
                height: sunTile.horizon + sunTile.amp + 4
                readonly property var deps: [sunTile.width, sunTile.horizon]
                onDepsChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.lineWidth = 1.5
                    ctx.lineCap = "round"
                    ctx.strokeStyle = Sky.curveColor
                    ctx.beginPath()
                    for (let i = 0; i <= 48; ++i) {
                        const f = i / 48
                        if (i === 0)
                            ctx.moveTo(sunTile.curveX(f), sunTile.curveY(f))
                        else
                            ctx.lineTo(sunTile.curveX(f), sunTile.curveY(f))
                    }
                    ctx.stroke()
                    ctx.lineWidth = 1
                    ctx.strokeStyle = Sky.horizonColor
                    ctx.beginPath()
                    ctx.moveTo(16, sunTile.horizon)
                    ctx.lineTo(sunTile.width - 16, sunTile.horizon)
                    ctx.stroke()
                }
            }
            Rectangle {   // the sun on the curve
                objectName: "sunDot"
                x: sunTile.curveX(sunTile.f) - width / 2
                y: sunTile.curveY(sunTile.f) - height / 2
                width: 12
                height: 12
                radius: 6
                color: tiles.sunIsUp ? Sky.sunGlyph : Sky.inkTertiary
                border.width: 2
                border.color: Sky.ink
            }
            KitText {
                x: 16
                y: parent.height - height - 14
                width: parent.width - 32
                text: tiles.today ? (tiles.sunIsUp ? "Sunrise: " + Fmt.hhmm(tiles.today.sunrise)
                                                    : "Sunset: " + Fmt.hhmm(tiles.today.sunset)) : ""
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.subheadline.pixelSize
                color: Sky.ink
            }
        }

        // ------------------------------------------------------------ wind (full width)
        Tile {
            id: windTile
            objectName: "tileWind"
            metric: "wind"
            width: flow.width
            title: "Wind"
            glyph: Glyphs.wind
            readonly property real dial: 120
            Column {
                x: 16
                y: 4
                width: parent.width - windTile.dial - 48
                Repeater {
                    model: [
                        { label: "Wind", value: Fmt.speed(tiles.cur.windKmh, tiles.imperial) },
                        { label: "Gusts", value: Fmt.speed(tiles.cur.gustKmh, tiles.imperial) },
                        { label: "Direction", value: Math.round(tiles.cur.windDir || 0) + "° " + (tiles.cur.windCompass || "") }
                    ]
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: parent.width
                        height: 40
                        KitText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.subheadline.pixelSize
                            color: Sky.ink
                        }
                        KitText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            text: modelData.value
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.subheadline.pixelSize
                            font.weight: Font.Medium
                            color: Sky.inkSecondary
                        }
                        Rectangle {
                            visible: index < 2
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: KitTheme.hairline
                            color: Sky.hairline
                        }
                    }
                }
            }
            Item {
                id: dial
                x: parent.width - width - 16
                y: (windTile.bodyHeight - height) / 2 - 6
                width: windTile.dial
                height: width
                Repeater {
                    model: 72
                    delegate: Rectangle {
                        required property int index
                        x: dial.width / 2 - width / 2
                        y: 0
                        width: 1
                        height: index % 18 === 0 ? 0 : (index % 6 === 0 ? 7 : 4)
                        color: index % 6 === 0 ? Sky.inkSecondary : Sky.inkTertiary
                        transform: Rotation { origin.x: 0.5; origin.y: dial.width / 2; angle: index * 5 }
                    }
                }
                Repeater {
                    model: ["N", "E", "S", "W"]
                    delegate: KitText {
                        required property int index
                        required property string modelData
                        x: dial.width / 2 - width / 2 + [0, 1, 0, -1][index] * (dial.width / 2 - 6)
                        y: dial.height / 2 - height / 2 + [-1, 0, 1, 0][index] * (dial.width / 2 - 6)
                        text: modelData
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.caption2.pixelSize
                        font.weight: Font.DemiBold
                        color: Sky.ink
                    }
                }
                Item {   // the arrow points where the wind blows to; its tail sits where it comes from
                    objectName: "windNeedle"
                    anchors.fill: parent
                    rotation: (tiles.cur.windDir || 0) + 180
                    Rectangle {
                        x: parent.width / 2 - 1
                        y: 16
                        width: 2
                        height: parent.height - 32
                        radius: 1
                        color: Sky.ink
                    }
                    Rectangle {   // tail dot (wind comes from here)
                        x: parent.width / 2 - 3.5
                        y: 13
                        width: 7
                        height: 7
                        radius: 3.5
                        color: Sky.ink
                    }
                    Glyph {     // arrow head
                        x: parent.width / 2 - size / 2
                        y: parent.height - 16 - size * 0.62
                        size: 14
                        path: Glyphs.chevronDown
                        strokeWidth: 3
                        color: Sky.ink
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 52
                    height: width
                    radius: width / 2
                    color: tiles.fill
                    Column {
                        anchors.centerIn: parent
                        KitText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: String(Fmt.speedValue(tiles.cur.windKmh, tiles.imperial))
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.title3.pixelSize
                            font.weight: Font.DemiBold
                            color: Sky.ink
                        }
                        KitText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Fmt.speedUnit(tiles.imperial)
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.caption2.pixelSize
                            color: Sky.inkSecondary
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------ precipitation
        Tile {
            objectName: "tilePrecip"
            metric: "precipitation"
            title: "Precipitation"
            glyph: Glyphs.droplet
            Big { text: tiles.today ? Fmt.precip(tiles.today.precipSum, tiles.imperial) : "--" }
            Label { y: 40; text: "Today"; font.pixelSize: KitTheme.subheadline.pixelSize }
            Note {
                y: parent.height - height - 14
                text: tiles.tomorrow ? (tiles.tomorrow.precipSum > 0.05 ? Fmt.precip(tiles.tomorrow.precipSum, tiles.imperial) + " expected tomorrow."
                                                                       : "None expected tomorrow.") : ""
            }
        }

        // ------------------------------------------------------------ feels like
        Tile {
            objectName: "tileFeels"
            metric: "feels"
            title: "Feels like"
            glyph: Glyphs.thermometer
            Big { text: Fmt.temp(tiles.cur.feels, tiles.imperial) }
            Note { y: parent.height - height - 14; text: Fmt.feelsText(tiles.cur) }
        }

        // ------------------------------------------------------------ humidity
        Tile {
            objectName: "tileHumidity"
            metric: "humidity"
            title: "Humidity"
            glyph: Glyphs.humidity
            Big { text: Math.round(tiles.cur.humidity) + "%" }
            Note {
                y: parent.height - height - 14
                text: "The dew point is " + Fmt.temp(Fmt.dewPoint(tiles.cur.temp, tiles.cur.humidity), tiles.imperial) + " right now."
            }
        }

        // ------------------------------------------------------------ visibility
        Tile {
            objectName: "tileVisibility"
            metric: "visibility"
            title: "Visibility"
            glyph: Glyphs.eye
            Big { text: Fmt.distance(tiles.cur.visibilityKm, tiles.imperial) }
            Note { y: parent.height - height - 14; text: Fmt.visibilityLabel(tiles.cur.visibilityKm) + "." }
        }

        // ------------------------------------------------------------ pressure
        Tile {
            id: pressureTile
            objectName: "tilePressure"
            metric: "pressure"
            title: "Pressure"
            glyph: Glyphs.gauge
            // Gauge: 240 degrees from 960 to 1050 hPa.
            readonly property real lo: 960
            readonly property real hi: 1050
            readonly property real sweep: 240
            readonly property real frac: KitMotion.clamp(((tiles.cur.pressure || 1013) - lo) / (hi - lo), 0, 1)
            Item {
                id: gauge
                x: (parent.width - width) / 2
                y: 0
                width: 120
                height: width
                Repeater {
                    model: 41
                    delegate: Rectangle {
                        required property int index
                        readonly property bool hit: Math.abs(index / 40 - pressureTile.frac) < 0.013
                        x: gauge.width / 2 - width / 2
                        y: 0
                        width: hit ? 3 : 1.5
                        height: hit ? 14 : 9
                        radius: width / 2
                        color: hit ? Sky.ink : Sky.inkTertiary
                        transform: Rotation {
                            origin.x: width / 2
                            origin.y: gauge.width / 2
                            angle: -pressureTile.sweep / 2 + index / 40 * pressureTile.sweep
                        }
                    }
                }
                Column {
                    anchors.centerIn: parent
                    KitText {
                        objectName: "pressureValue"
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Fmt.pressureValue(tiles.cur.pressure, tiles.imperial)
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.title3.pixelSize
                        font.weight: Font.DemiBold
                        color: Sky.ink
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Fmt.pressureUnit(tiles.imperial)
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.caption1.pixelSize
                        color: Sky.inkSecondary
                    }
                }
                KitText {
                    x: 14
                    y: gauge.height - height - 6
                    text: "Low"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.caption2.pixelSize
                    color: Sky.inkSecondary
                }
                KitText {
                    x: gauge.width - width - 14
                    y: gauge.height - height - 6
                    text: "High"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.caption2.pixelSize
                    color: Sky.inkSecondary
                }
            }
            KitText {
                x: 16
                y: parent.height - height - 10
                width: parent.width - 32
                horizontalAlignment: Text.AlignHCenter
                text: Fmt.pressureLabel(tiles.cur.pressure)
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.footnote.pixelSize
                color: Sky.inkSecondary
            }
        }
    }
}
