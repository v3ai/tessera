// DetailChart - 24 hours of one metric for one day: a line (temperature-like metrics, coloured by
// the temperature ramp, with a soft area under it) or bars (precipitation probability), round
// gridlines labelled on the right, hour labels every 6 h, condition glyphs every 2 h above the
// plot, the current time as a dashed line with a dot, and a scrubber while a finger drags across.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

Item {
    id: chart
    property var hours: []                    // hourly entries of the day (Fmt.dayHours)
    property string metric: "conditions"
    property bool imperial: false
    property real nowLocal: -1                // marks "now" when it falls inside the day
    readonly property int scrubHour: _scrub    // -1 when not scrubbing
    readonly property var values: hours.map(h => Fmt.metricValue(h, metric, imperial))
    readonly property bool bars: Fmt.metricIsBars(metric)
    readonly property var range: {
        const v = values.filter(x => x !== null)
        if (v.length === 0)
            return { lo: 0, hi: 1, step: 1 }
        const lo = Math.min.apply(null, v), hi = Math.max.apply(null, v)
        if (bars || metric === "humidity")
            return { lo: 0, hi: 100, step: 25 }
        if (metric === "uv")
            return Fmt.niceRange(0, hi, 0, 8)
        return Fmt.niceRange(lo, hi)
    }
    readonly property real glyphBand: 34
    readonly property real axisWidth: 44
    readonly property real labelBand: 22
    readonly property real plotX: 0
    readonly property real plotY: glyphBand
    readonly property real plotW: width - axisWidth
    readonly property real plotH: height - glyphBand - labelBand
    readonly property real nowFrac: hours.length > 0 && nowLocal >= hours[0].t && nowLocal < hours[0].t + 86400000
                                    ? (nowLocal - hours[0].t) / 86400000 : -1

    property int _scrub: -1

    function xOf(i) { return plotX + (hours.length > 1 ? i / (hours.length - 1) : 0.5) * plotW }
    function yOf(v) { return plotY + (1 - (v - range.lo) / Math.max(1e-6, range.hi - range.lo)) * plotH }
    function colorOf(v) {
        if (metric === "conditions" || metric === "feels")
            return Sky.tempColor(imperial ? (v - 32) * 5 / 9 : v)
        if (metric === "uv")
            return Sky.uvRamp[Math.max(0, Math.min(4, Math.floor(v / 2.4)))]
        return Sky.ink
    }

    implicitHeight: 240
    onValuesChanged: canvas.requestPaint()
    onRangeChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    // gridlines + labels on the right
    Repeater {
        model: Math.round((chart.range.hi - chart.range.lo) / chart.range.step) + 1
        delegate: Item {
            required property int index
            readonly property real v: chart.range.lo + index * chart.range.step
            y: chart.yOf(v)
            width: chart.width
            Rectangle { width: chart.plotW; height: KitTheme.hairline; color: Sky.hairline }
            KitText {
                x: chart.plotW + 8
                y: -height / 2
                text: chart.metric === "conditions" || chart.metric === "feels" ? Math.round(parent.v) + "°"
                      : (chart.metric === "pressure" && chart.imperial ? parent.v.toFixed(1) : String(Math.round(parent.v)))
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.caption1.pixelSize
                color: Sky.inkSecondary
            }
        }
    }
    // hour labels every 6 h
    Repeater {
        model: chart.hours.length > 0 ? [0, 6, 12, 18] : []
        delegate: KitText {
            required property int modelData
            x: chart.xOf(modelData) - (modelData === 0 ? 0 : width / 2)
            y: chart.height - height
            text: modelData < chart.hours.length ? Fmt.hhmm(chart.hours[modelData].t) : ""
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.caption1.pixelSize
            color: Sky.inkSecondary
        }
    }
    // condition glyphs every 2 h
    Repeater {
        model: chart.metric === "conditions" ? chart.hours.filter((h, i) => i % 2 === 0) : []
        delegate: WeatherIcon {
            required property var modelData
            required property int index
            x: chart.xOf(index * 2) - size / 2
            y: 4
            size: 20
            kind: modelData.kind
            isDay: modelData.isDay
        }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const vals = chart.values
            const n = vals.length
            if (n === 0)
                return
            if (chart.bars) {
                const bw = Math.max(3, chart.plotW / n * 0.6)
                ctx.fillStyle = Sky.precipInk
                for (let i = 0; i < n; ++i) {
                    if (vals[i] === null || vals[i] <= 0)
                        continue
                    const x = chart.xOf(i) - bw / 2
                    const y = chart.yOf(vals[i])
                    ctx.globalAlpha = i === chart._scrub ? 1 : 0.8
                    ctx.fillRect(x, y, bw, chart.plotY + chart.plotH - y)
                }
                ctx.globalAlpha = 1
            } else {
                // area
                const grad = ctx.createLinearGradient(0, chart.plotY, 0, chart.plotY + chart.plotH)
                grad.addColorStop(0, Qt.rgba(1, 1, 1, 0.20))
                grad.addColorStop(1, Qt.rgba(1, 1, 1, 0.02))
                ctx.beginPath()
                let started = false
                for (let i = 0; i < n; ++i) {
                    if (vals[i] === null)
                        continue
                    if (!started) {
                        ctx.moveTo(chart.xOf(i), chart.plotY + chart.plotH)
                        started = true
                    }
                    ctx.lineTo(chart.xOf(i), chart.yOf(vals[i]))
                }
                ctx.lineTo(chart.xOf(n - 1), chart.plotY + chart.plotH)
                ctx.closePath()
                ctx.fillStyle = grad
                ctx.fill()
                // line, one segment per hour so it follows the colour ramp
                ctx.lineWidth = 2.5
                ctx.lineCap = "round"
                for (let i = 1; i < n; ++i) {
                    if (vals[i] === null || vals[i - 1] === null)
                        continue
                    ctx.beginPath()
                    ctx.strokeStyle = chart.colorOf((vals[i] + vals[i - 1]) / 2)
                    ctx.moveTo(chart.xOf(i - 1), chart.yOf(vals[i - 1]))
                    ctx.lineTo(chart.xOf(i), chart.yOf(vals[i]))
                    ctx.stroke()
                }
            }
            // now: dashed vertical line
            if (chart.nowFrac >= 0) {
                const x = chart.plotX + chart.nowFrac * chart.plotW
                ctx.strokeStyle = Sky.inkSecondary
                ctx.lineWidth = 1
                ctx.setLineDash([3, 3])
                ctx.beginPath()
                ctx.moveTo(x, chart.plotY)
                ctx.lineTo(x, chart.plotY + chart.plotH)
                ctx.stroke()
                ctx.setLineDash([])
            }
        }
    }

    // "now" dot on the line
    Rectangle {
        objectName: "nowDot"
        readonly property int i: Math.round(chart.nowFrac * Math.max(0, chart.hours.length - 1))
        visible: chart.nowFrac >= 0 && !chart.bars && chart.values[i] !== null && chart.values[i] !== undefined && chart._scrub < 0
        x: chart.xOf(i) - width / 2
        y: visible ? chart.yOf(chart.values[i]) - height / 2 : 0
        width: 10
        height: 10
        radius: 5
        color: Sky.ink
        border.width: 2
        border.color: Sky.ringColor
    }

    // scrubber
    Item {
        objectName: "scrubber"
        visible: chart._scrub >= 0 && chart._scrub < chart.hours.length
        x: visible ? chart.xOf(chart._scrub) : 0
        height: chart.height
        Rectangle { x: -0.5; y: chart.plotY; width: 1; height: chart.plotH; color: Sky.ink }
        Rectangle {
            objectName: "scrubBubble"
            x: Math.max(-parent.x, Math.min(chart.plotW - parent.x - width, -width / 2))
            y: 0
            width: bubbleText.implicitWidth + 16
            height: 26
            radius: 13
            color: Sky.ink
            KitText {
                id: bubbleText
                anchors.centerIn: parent
                text: chart._scrub >= 0 && chart._scrub < chart.hours.length
                      ? Fmt.hhmm(chart.hours[chart._scrub].t) + "  " + Fmt.metricText(chart.values[chart._scrub], chart.metric, chart.imperial) : ""
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.footnote.pixelSize
                font.weight: Font.DemiBold
                color: Sky.inkOnLight
            }
        }
    }

    // Accessibility: one element per hour.
    Repeater {
        model: chart.hours
        delegate: Item {
            required property var modelData
            required property int index
            x: chart.xOf(index) - 4
            y: chart.plotY
            width: 8
            height: chart.plotH
            Accessible.role: Accessible.StaticText
            Accessible.name: Fmt.hhmm(modelData.t) + ", " + Fmt.metricSpoken(chart.values[index], chart.metric, chart.imperial)
                             + (chart.metric === "conditions" ? ", " + Fmt.kindWord(modelData.kind) : "")
        }
    }
    Accessible.role: Accessible.Chart
    Accessible.name: Fmt.metricName(metric) + " chart"

    MouseArea {
        id: scrubArea
        anchors.fill: parent
        preventStealing: true
        function hourAt(x) {
            const n = chart.hours.length
            if (n === 0)
                return -1
            return Math.max(0, Math.min(n - 1, Math.round((x - chart.plotX) / chart.plotW * (n - 1))))
        }
        function scrubTo(x) {
            const h = hourAt(x)
            if (h !== chart._scrub) {
                if (chart._scrub >= 0)
                    KitHaptics.selection()
                chart._scrub = h
                canvas.requestPaint()
            }
        }
        onPressed: (m) => scrubTo(m.x)
        onPositionChanged: (m) => scrubTo(m.x)
        onReleased: { chart._scrub = -1; canvas.requestPaint() }
        onCanceled: { chart._scrub = -1; canvas.requestPaint() }
    }
}
