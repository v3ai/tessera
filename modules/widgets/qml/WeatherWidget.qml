// WeatherWidget — current conditions, hourly and daily forecast.
// Data: WeatherData (mock sample in TESSERA_MOCK; optional Open-Meteo provider,
// off by default, with a local cache).
import QtQuick
import Tessera.Core

WidgetFrame {
    id: root
    size: "small"

    function conditionText(c: var): var {
        switch (c) {
        case "clear": return WeatherData.isDay ? qsTr("Sunny") : qsTr("Clear")
        case "partlyCloudy": return qsTr("Partly Cloudy")
        case "cloudy": return qsTr("Cloudy")
        case "fog": return qsTr("Foggy")
        case "drizzle": return qsTr("Drizzle")
        case "rain": return qsTr("Rain")
        case "snow": return qsTr("Snow")
        case "thunder": return qsTr("Thunderstorms")
        default: return ""
        }
    }
    function deg(c: var): var { return WeatherData.display(c) + "°" }
    function hourLabel(t: var, i: var): var {
        return i === 0 ? qsTr("Now") : Qt.formatTime(t, Clock.use24h ? "HH" : "ha").toLowerCase()
    }
    function dayLabel(d: var, i: var): var { return i === 0 ? qsTr("Today") : Qt.formatDate(d, "ddd") }

    readonly property bool hasData: WeatherData.available

    // ---------------- current-conditions block (small, medium left, large header) ---------
    Item {
        id: current
        objectName: "weatherCurrent"
        visible: root.hasData
        width: root.isMedium ? root.innerWidth * 0.42 : root.innerWidth
        height: root.isLarge ? 96 : root.innerHeight

        ShellText {
            id: loc
            width: parent.width - (root.isLarge ? 80 : 0)
            text: WeatherData.locationName
            font: WidgetStyle.font(15, Font.DemiBold, 0)
            color: Theme.label
        }
        ShellText {
            objectName: "weatherTemp"
            anchors.top: loc.bottom
            anchors.topMargin: -2
            text: root.deg(WeatherData.temperature)
            font: WidgetStyle.font(root.isLarge ? 46 : 44, Font.Light, -1)
            color: Theme.label
        }
        WeatherGlyph {
            visible: root.isLarge
            anchors.right: parent.right
            anchors.top: parent.top
            size: 64
            condition: WeatherData.condition
            isDay: WeatherData.isDay
        }
        Column {
            visible: !root.isLarge
            anchors.bottom: parent.bottom
            width: parent.width
            WeatherGlyph {
                size: 24
                condition: WeatherData.condition
                isDay: WeatherData.isDay
            }
            ShellText {
                objectName: "weatherCondition"
                width: parent.width
                text: root.conditionText(WeatherData.condition)
                font: WidgetStyle.font(13, Font.DemiBold, 0)
                color: Theme.label
            }
            ShellText {
                width: parent.width
                text: qsTr("H:%1  L:%2").arg(root.deg(WeatherData.high)).arg(root.deg(WeatherData.low))
                font: Theme.footnote
                color: Theme.secondaryLabel
            }
        }
        ShellText {
            visible: root.isLarge
            anchors.bottom: parent.bottom
            width: parent.width
            text: root.conditionText(WeatherData.condition) + "   "
                  + qsTr("H:%1  L:%2").arg(root.deg(WeatherData.high)).arg(root.deg(WeatherData.low))
            font: Theme.subheadline
            color: Theme.secondaryLabel
        }
    }

    // ---------------- hourly forecast (medium right, large middle) -------------------------
    Row {
        id: hourlyRow
        objectName: "weatherHourly"
        visible: root.hasData && !root.isSmall
        readonly property int count: root.isLarge ? 6 : 4
        readonly property real colWidth: (root.isLarge ? root.innerWidth : root.innerWidth * 0.58) / count
        x: root.isLarge ? 0 : root.innerWidth - width
        y: root.isLarge ? 104 : 0
        height: root.isLarge ? 72 : root.innerHeight
        Repeater {
            model: hourlyRow.visible ? WeatherData.hourly.slice(0, hourlyRow.count) : []
            Column {
                required property var modelData
                required property int index
                width: hourlyRow.colWidth
                height: hourlyRow.height
                spacing: 0
                // medium: spread vertically; large: compact
                topPadding: root.isLarge ? 0 : (hourlyRow.height - 90) / 2
                ShellText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.hourLabel(modelData.time, index)
                    font: WidgetStyle.font(12, Font.Medium, 0)
                    color: Theme.secondaryLabel
                }
                Item {
                    width: parent.width; height: root.isLarge ? 30 : 38
                    WeatherGlyph {
                        anchors.centerIn: parent
                        size: 24
                        condition: modelData.condition
                        isDay: modelData.isDay
                    }
                }
                ShellText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.deg(modelData.temp)
                    font: WidgetStyle.font(15, Font.DemiBold, 0)
                    color: Theme.label
                }
            }
        }
    }

    // ---------------- daily forecast (large) -------------------------------------------------
    Column {
        objectName: "weatherDaily"
        visible: root.hasData && root.isLarge
        y: 184
        width: root.innerWidth
        Repeater {
            model: root.isLarge ? WeatherData.daily.slice(0, 4) : []
            Item {
                required property var modelData
                required property int index
                width: root.innerWidth
                height: (root.innerHeight - 184) / 4
                Rectangle { width: parent.width; height: 0.5; color: Theme.separator }
                ShellText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 64
                    text: root.dayLabel(modelData.date, index)
                    font: WidgetStyle.font(15, Font.DemiBold, 0)
                    color: Theme.label
                }
                WeatherGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 96
                    size: 24
                    condition: modelData.condition
                }
                ShellText {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: lowBar.left
                    anchors.rightMargin: Theme.spacing.s
                    text: root.deg(modelData.low)
                    font: WidgetStyle.font(15, Font.Medium, 0)
                    color: Theme.secondaryLabel
                }
                Rectangle {
                    id: lowBar
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: highText.left
                    anchors.rightMargin: Theme.spacing.s
                    width: 70; height: 5; radius: 2.5
                    color: Theme.tertiaryFill
                    Rectangle {
                        readonly property real lo: WeatherData.daily.reduce((a, d) => Math.min(a, d.low), 100)
                        readonly property real hi: WeatherData.daily.reduce((a, d) => Math.max(a, d.high), -100)
                        x: parent.width * (modelData.low - lo) / Math.max(1, hi - lo)
                        width: Math.max(8, parent.width * (modelData.high - modelData.low) / Math.max(1, hi - lo))
                        height: parent.height; radius: height / 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.teal }
                            GradientStop { position: 1; color: Theme.orange }
                        }
                    }
                }
                ShellText {
                    id: highText
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    width: 34
                    horizontalAlignment: Text.AlignRight
                    text: root.deg(modelData.high)
                    font: WidgetStyle.font(15, Font.DemiBold, 0)
                    color: Theme.label
                }
            }
        }
    }

    // ---------------- no data ----------------------------------------------------------------------
    Column {
        objectName: "weatherEmpty"
        visible: !root.hasData
        anchors.centerIn: parent
        spacing: Theme.spacing.xs
        width: parent.width
        WeatherGlyph { anchors.horizontalCenter: parent.horizontalCenter; size: 32; condition: "cloudy" }
        ShellText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Weather unavailable")
            font: Theme.headline
        }
        ShellText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: !root.isSmall
            text: WeatherData.online ? qsTr("Waiting for a forecast") : qsTr("Turn on online weather in Settings")
            font: Theme.footnote
            color: Theme.secondaryLabel
        }
    }
}
