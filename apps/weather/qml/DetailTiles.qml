// DetailTiles - the grid of square detail tiles: UV, sun, wind, precipitation, feels like,
// humidity, visibility, pressure.
import QtQuick
import QtQuick.Shapes
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

Item {
    id: tiles
    property var fc
    property real nowLocal: 0
    property bool imperial: false
    readonly property real tileSize: (width - spacing) / 2
    readonly property real spacing: 12
    readonly property var cur: fc ? fc.current : ({})
    readonly property var today: fc && fc.daily.length > 0 ? fc.daily[0] : null
    readonly property var tomorrow: fc && fc.daily.length > 1 ? fc.daily[1] : null
    readonly property bool sunIsUp: today ? nowLocal >= today.sunrise && nowLocal < today.sunset : true
    height: grid.height

    component Big: KitText {
        width: parent.width - 28
        font.family: KitTheme.displayFontFamily
        font.pixelSize: KitTheme.largeTitle.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
    }
    component Label: KitText {
        width: parent.width - 28
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.title3.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
    }
    component Note: KitText {
        width: parent.width - 28
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.footnote.pixelSize
        color: Sky.ink
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        maximumLineCount: 3
    }

    Grid {
        id: grid
        columns: 2
        spacing: tiles.spacing

        // ------------------------------------------------------------ UV
        GlassCard {
            id: uvTile
            objectName: "tileUv"
            width: tiles.tileSize
            height: width
            title: "UV index"
            iconName: "sun"
            Big { x: 14; text: String(Math.round(tiles.cur.uv)) }
            Label { x: 14; y: 40; text: Fmt.uvLabel(tiles.cur.uv) }
            Rectangle {
                x: 14
                y: 82
                width: parent.width - 28
                height: 5
                radius: 2.5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#4CD964" }
                    GradientStop { position: 0.3; color: "#FFD23F" }
                    GradientStop { position: 0.6; color: "#FF9F3A" }
                    GradientStop { position: 0.8; color: "#FF5A4D" }
                    GradientStop { position: 1.0; color: "#B05CF2" }
                }
                Rectangle {
                    x: Math.max(0, Math.min(parent.width - width, tiles.cur.uv / 12 * parent.width - width / 2))
                    anchors.verticalCenter: parent.verticalCenter
                    width: 9
                    height: 9
                    radius: 4.5
                    color: "white"
                    border.width: 1.5
                    border.color: Qt.rgba(0, 0, 0, 0.25)
                }
            }
            Note {
                x: 14
                y: 96
                text: tiles.cur.uv >= 3 && tiles.today ? "Use sun protection until " + Fmt.hhmm(tiles.today.sunset - 3600000 * 2) + "."
                                                       : "Low for the rest of the day."
            }
        }

        // ------------------------------------------------------------ sun
        GlassCard {
            id: sunTile
            objectName: "tileSun"
            width: tiles.tileSize
            height: width
            title: tiles.sunIsUp ? "Sunset" : "Sunrise"
            iconName: tiles.sunIsUp ? "moon" : "sun"
            readonly property real progress: Fmt.sunProgress(tiles.today, tiles.nowLocal)
            readonly property real cx: width / 2
            readonly property real r: width / 2 - 24
            readonly property real cy: 92
            Big {
                x: 14
                text: tiles.today ? Fmt.hhmm(tiles.sunIsUp ? tiles.today.sunset : (tiles.nowLocal < tiles.today.sunrise ? tiles.today.sunrise : (tiles.tomorrow ? tiles.tomorrow.sunrise : tiles.today.sunrise))) : "--"
            }
            Shape {
                x: 0
                y: 0
                width: parent.width
                height: sunTile.cy + 4
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Qt.rgba(1, 1, 1, 0.45)
                    strokeWidth: 1.5
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: sunTile.cx
                        centerY: sunTile.cy
                        radiusX: sunTile.r
                        radiusY: sunTile.r * 0.62
                        startAngle: 180
                        sweepAngle: 180
                    }
                }
                ShapePath {
                    strokeColor: Qt.rgba(1, 1, 1, 0.6)
                    strokeWidth: 1.5
                    fillColor: "transparent"
                    startX: 12
                    startY: sunTile.cy
                    PathLine { x: sunTile.width - 12; y: sunTile.cy }
                }
            }
            Rectangle {   // the sun on its arc
                readonly property real a: Math.PI * (1 + sunTile.progress)
                x: sunTile.cx + sunTile.r * Math.cos(a) - width / 2
                y: sunTile.cy + sunTile.r * 0.62 * Math.sin(a) - height / 2
                width: 12
                height: 12
                radius: 6
                color: tiles.sunIsUp ? "#FFD23F" : Qt.rgba(1, 1, 1, 0.5)
                border.width: 2
                border.color: Qt.rgba(1, 1, 1, 0.9)
            }
            Note {
                x: 14
                y: sunTile.cy + 8
                text: tiles.today ? (tiles.sunIsUp ? "Sunrise: " + Fmt.hhmm(tiles.today.sunrise)
                                                    : "Sunset: " + Fmt.hhmm(tiles.today.sunset)) : ""
            }
        }

        // ------------------------------------------------------------ wind
        GlassCard {
            id: windTile
            objectName: "tileWind"
            width: tiles.tileSize
            height: width
            title: "Wind"
            iconName: "wifi"
            readonly property real dial: 104
            Item {
                id: dial
                x: (parent.width - dial.width) / 2
                y: 2
                width: windTile.dial
                height: width
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: 1.5
                    border.color: Qt.rgba(1, 1, 1, 0.35)
                }
                Repeater {
                    model: 36
                    delegate: Rectangle {
                        required property int index
                        x: dial.width / 2 - width / 2
                        y: 3
                        width: 1
                        height: index % 9 === 0 ? 0 : (index % 3 === 0 ? 5 : 3)
                        color: Qt.rgba(1, 1, 1, 0.45)
                        transformOrigin: Item.Top
                        transform: Rotation { origin.x: 0.5; origin.y: dial.width / 2 - 3; angle: index * 10 }
                    }
                }
                Repeater {
                    model: ["N", "E", "S", "W"]
                    delegate: KitText {
                        required property int index
                        required property string modelData
                        x: dial.width / 2 - width / 2 + [0, 1, 0, -1][index] * (dial.width / 2 - 11)
                        y: dial.height / 2 - height / 2 + [-1, 0, 1, 0][index] * (dial.width / 2 - 11)
                        text: modelData
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.caption2.pixelSize
                        font.weight: Font.DemiBold
                        color: index === 0 ? "#FF7A6B" : Sky.inkSecondary
                    }
                }
                Item {   // needle: points to where the wind blows to
                    objectName: "windNeedle"
                    anchors.fill: parent
                    rotation: (tiles.cur.windDir || 0) + 180
                    Rectangle {
                        x: parent.width / 2 - 1
                        y: parent.height / 2
                        width: 2
                        height: parent.height / 2 - 20
                        radius: 1
                        color: Sky.ink
                    }
                    Rectangle {   // arrow head
                        x: parent.width / 2 - 4
                        y: parent.height - 20 - 4
                        width: 8
                        height: 8
                        rotation: 45
                        color: Sky.ink
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 50
                    height: width
                    radius: width / 2
                    color: Qt.rgba(0, 0, 0, 0.28)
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
            Note {
                x: 14
                y: dial.y + dial.height + 4
                horizontalAlignment: Text.AlignHCenter
                width: parent.width - 28
                text: "Gusts " + Fmt.speed(tiles.cur.gustKmh, tiles.imperial) + " from " + tiles.cur.windCompass
            }
        }

        // ------------------------------------------------------------ precipitation
        GlassCard {
            objectName: "tilePrecip"
            width: tiles.tileSize
            height: width
            title: "Precipitation"
            iconName: "tray"
            Big { x: 14; text: tiles.today ? Fmt.precip(tiles.today.precipSum, tiles.imperial) : "--" }
            Label { x: 14; y: 40; text: "Today"; font.pixelSize: KitTheme.body.pixelSize }
            Note {
                x: 14
                y: 82
                text: tiles.tomorrow ? (tiles.tomorrow.precipSum > 0.05 ? Fmt.precip(tiles.tomorrow.precipSum, tiles.imperial) + " expected tomorrow."
                                                                       : "None expected tomorrow.") : ""
            }
        }

        // ------------------------------------------------------------ feels like
        GlassCard {
            objectName: "tileFeels"
            width: tiles.tileSize
            height: width
            title: "Feels like"
            iconName: "settings"
            Big { x: 14; text: Fmt.temp(tiles.cur.feels, tiles.imperial) }
            Note { x: 14; y: 82; text: Fmt.feelsText(tiles.cur) }
        }

        // ------------------------------------------------------------ humidity
        GlassCard {
            objectName: "tileHumidity"
            width: tiles.tileSize
            height: width
            title: "Humidity"
            iconName: "info"
            Big { x: 14; text: Math.round(tiles.cur.humidity) + "%" }
            Note {
                x: 14
                y: 82
                text: "The dew point is " + Fmt.temp(Fmt.dewPoint(tiles.cur.temp, tiles.cur.humidity), tiles.imperial) + " right now."
            }
        }

        // ------------------------------------------------------------ visibility
        GlassCard {
            objectName: "tileVisibility"
            width: tiles.tileSize
            height: width
            title: "Visibility"
            iconName: "search"
            Big { x: 14; text: Fmt.distance(tiles.cur.visibilityKm, tiles.imperial) }
            Note { x: 14; y: 82; text: Fmt.visibilityLabel(tiles.cur.visibilityKm) + "." }
        }

        // ------------------------------------------------------------ pressure
        GlassCard {
            objectName: "tilePressure"
            width: tiles.tileSize
            height: width
            title: "Pressure"
            iconName: "arrow-down"
            Big { x: 14; text: Fmt.pressure(tiles.cur.pressure, tiles.imperial); font.pixelSize: tiles.imperial ? 26 : 30 }
            Label { x: 14; y: 40; text: Fmt.pressureLabel(tiles.cur.pressure); font.pixelSize: KitTheme.body.pixelSize }
            Rectangle {
                x: 14
                y: 82
                width: parent.width - 28
                height: 5
                radius: 2.5
                color: Qt.rgba(1, 1, 1, 0.25)
                Rectangle {
                    x: Math.max(0, Math.min(parent.width - width, (tiles.cur.pressure - 970) / 70 * parent.width - width / 2))
                    anchors.verticalCenter: parent.verticalCenter
                    width: 9
                    height: 9
                    radius: 4.5
                    color: "white"
                }
            }
            Note { x: 14; y: 96; text: "Sea level"; color: Sky.inkSecondary }
        }
    }
}
