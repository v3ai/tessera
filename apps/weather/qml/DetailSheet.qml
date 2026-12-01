// DetailSheet - one metric of one place in depth: a row of ten day buttons, a metric menu, a
// 24 hour chart of the selected day with a scrubber, and a short written summary.
//   detail.open(locId, "conditions", 0)
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt
import "Glyphs.js" as Glyphs

Sheet {
    id: sheet
    property var store
    property string locId: ""
    property string metric: "conditions"
    property int day: 0
    readonly property var fc: store && locId !== "" && store.forecasts[locId] !== undefined ? store.forecasts[locId] : null
    readonly property bool imperial: store ? store.imperial : false
    readonly property real nowLocal: fc && store ? Fmt.localNow(fc, store.nowMs()) : 0
    readonly property var hours: Fmt.dayHours(fc, day)
    readonly property var days: fc && fc.daily ? fc.daily.slice(0, 10) : []
    readonly property string placeName: {
        const i = store && locId !== "" ? store.indexOf(locId) : -1
        return i >= 0 ? store.locations[i].name : ""
    }
    readonly property var skyPal: fc ? Sky.colors(fc.current.kind, Fmt.daylight(fc, nowLocal), 0.7) : Sky.colors("cloudy", 1, 0.7)
    readonly property alias chart: chartItem
    readonly property alias metricMenu: menu

    function open(id, m, d) {
        locId = id
        metric = m || "conditions"
        day = Math.max(0, d || 0)
        present("large")
    }
    function selectDay(d) {
        if (d === day || d < 0 || d >= days.length)
            return
        KitHaptics.selection()
        day = d
    }

    detents: ["large"]
    backgroundColor: Qt.tint(Sky.sheetFill, Qt.rgba(Qt.color(skyPal.top).r, Qt.color(skyPal.top).g, Qt.color(skyPal.top).b, 0.45))
    trailing: NavButton { objectName: "detailDone"; text: "Done"; bold: true; onClicked: sheet.dismiss() }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height + KitTheme.safeBottom + 24
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        clip: true

        Column {
            id: col
            width: flick.width
            spacing: 16

            Column {
                x: 16
                width: parent.width - 32
                spacing: 2
                KitText {
                    objectName: "detailTitle"
                    text: Fmt.metricName(sheet.metric)
                    font.family: KitTheme.displayFontFamily
                    font.pixelSize: KitTheme.title1.pixelSize
                    font.weight: Font.Bold
                    color: Sky.ink
                }
                KitText {
                    text: sheet.placeName
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.subheadline.pixelSize
                    color: Sky.inkSecondary
                }
            }

            // ---------------------------------------------------- day buttons
            ListView {
                id: dayStrip
                objectName: "dayStrip"
                width: parent.width
                height: 60
                orientation: ListView.Horizontal
                leftMargin: 10
                rightMargin: 10
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: sheet.days
                delegate: Item {
                    id: dayButton
                    required property var modelData
                    required property int index
                    objectName: "dayButton" + index
                    readonly property bool selected: index === sheet.day
                    width: 44
                    height: 60
                    Accessible.role: Accessible.Button
                    Accessible.name: Fmt.dayLong(modelData.t) + " " + new Date(modelData.t).getUTCDate()
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Fmt.dayLong(dayButton.modelData.t).charAt(0)
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.caption1.pixelSize
                        font.weight: Font.Medium
                        color: Sky.inkSecondary
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 20
                        width: 36
                        height: 36
                        radius: 18
                        color: dayButton.selected ? Sky.ink : "transparent"
                        KitText {
                            anchors.centerIn: parent
                            text: String(new Date(dayButton.modelData.t).getUTCDate())
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.headline.pixelSize
                            font.weight: Font.DemiBold
                            color: dayButton.selected ? Sky.inkOnLight : Sky.ink
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: sheet.selectDay(dayButton.index)
                    }
                }
            }

            // ---------------------------------------------------- metric menu + headline
            Item {
                x: 16
                width: parent.width - 32
                height: 44
                KitText {
                    objectName: "detailValue"
                    anchors.verticalCenter: parent.verticalCenter
                    text: {
                        if (!sheet.fc)
                            return ""
                        if (sheet.metric === "conditions") {
                            const d = sheet.days[sheet.day]
                            return sheet.day === 0 ? Fmt.temp(sheet.fc.current.temp, sheet.imperial)
                                                   : (d ? Fmt.temp(d.max, sheet.imperial) + "  " + Fmt.temp(d.min, sheet.imperial) : "")
                        }
                        const vals = sheet.hours.map(h => Fmt.metricValue(h, sheet.metric, sheet.imperial)).filter(v => v !== null)
                        return vals.length ? Fmt.metricText(Math.max.apply(null, vals), sheet.metric, sheet.imperial) : "--"
                    }
                    font.family: KitTheme.displayFontFamily
                    font.pixelSize: KitTheme.title1.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                }
                Rectangle {
                    id: metricButton
                    objectName: "metricButton"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: metricRow.implicitWidth + 24
                    height: 36
                    radius: 18
                    color: metricArea.pressed ? Sky.hairline : Sky.pressedFill
                    Row {
                        id: metricRow
                        anchors.centerIn: parent
                        spacing: 6
                        KitIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            path: sheet.glyphFor(sheet.metric)
                            size: 16
                            strokeWidth: 2.2
                            color: Sky.ink
                        }
                        KitText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Fmt.metricName(sheet.metric)
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.subheadline.pixelSize
                            font.weight: Font.DemiBold
                            color: Sky.ink
                        }
                        KitIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            path: Glyphs.chevronDown
                            size: 14
                            strokeWidth: 2.6
                            color: Sky.inkSecondary
                        }
                    }
                    MouseArea {
                        id: metricArea
                        anchors.fill: parent
                        onClicked: menu.popupFrom(metricButton, metricButton.width / 2, metricButton.height,
                                                  Fmt.METRICS.map(m => m.id === sheet.metric ? { text: m.name, icon: "check" } : { text: m.name }))
                    }
                }
            }

            DetailChart {
                id: chartItem
                objectName: "detailChart"
                x: 16
                width: parent.width - 32
                height: 240
                hours: sheet.hours
                metric: sheet.metric
                imperial: sheet.imperial
                nowLocal: sheet.day === 0 ? sheet.nowLocal : -1
            }

            // ---------------------------------------------------- written summary
            Rectangle {
                objectName: "dailySummary"
                x: 16
                width: parent.width - 32
                height: sumCol.height + 28
                radius: Sky.cardRadius
                color: Sky.pressedFill
                Column {
                    id: sumCol
                    x: 16
                    y: 14
                    width: parent.width - 32
                    spacing: 6
                    KitText {
                        text: "DAILY SUMMARY"
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.footnote.pixelSize
                        font.weight: Font.DemiBold
                        color: Sky.inkSecondary
                    }
                    KitText {
                        objectName: "detailHeadline"
                        width: parent.width
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                        text: Fmt.dayHeadline(sheet.fc, sheet.day, sheet.imperial)
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.body.pixelSize
                        font.weight: Font.DemiBold
                        color: Sky.ink
                    }
                    KitText {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                        visible: sheet.day === 0
                        text: Fmt.summary(sheet.fc, sheet.nowLocal, sheet.imperial)
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.subheadline.pixelSize
                        color: Sky.ink
                    }
                }
            }
        }
    }

    ContextMenu {
        id: menu
        objectName: "metricMenu"
        anchors.fill: parent
        onTriggered: (i) => { KitHaptics.selection(); sheet.metric = Fmt.METRICS[i].id }
    }

    function glyphFor(m) {
        switch (m) {
        case "uv": return Glyphs.sunRays
        case "wind": return Glyphs.wind
        case "precipitation": return Glyphs.droplet
        case "feels": return Glyphs.thermometer
        case "humidity": return Glyphs.humidity
        case "visibility": return Glyphs.eye
        case "pressure": return Glyphs.gauge
        }
        return Glyphs.chart
    }
}
