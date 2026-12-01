import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Page {
    id: page
    objectName: "stopwatchPage"
    title: "Stopwatch"
    largeTitle: false

    property bool running: false
    property real accumulated: 0           // ms before the current run
    property real startedAt: 0
    property real elapsed: 0
    property var laps: []                  // [{ lap, total }] oldest first
    property real lastLapTotal: 0
    readonly property bool hasTime: elapsed > 0 || running

    function _now() { return Date.now() }
    function _update() { elapsed = accumulated + (running ? _now() - startedAt : 0) }
    // The state is saved on every change (start, stop, lap, reset) and restored when the page is
    // created, so a run keeps going while the app is closed (wall-clock start time).
    function _save() {
        ClockCore.saveStopwatch(running || accumulated > 0 || laps.length > 0
                                ? { running: running, startedAt: startedAt, accumulated: accumulated,
                                    laps: laps, lastLapTotal: lastLapTotal }
                                : {})
    }
    function _restore() {
        const s = ClockCore.loadStopwatch()
        accumulated = s.accumulated || 0
        startedAt = s.startedAt || 0
        laps = s.laps || []
        lastLapTotal = s.lastLapTotal || 0
        running = !!s.running
        _update()
    }
    Component.onCompleted: _restore()
    function start() {
        if (running)
            return
        startedAt = _now()
        running = true
        _update()
        _save()
    }
    function stop() {
        if (!running)
            return
        _update()
        accumulated = elapsed
        running = false
        _save()
    }
    function toggle() { running ? stop() : start() }
    function lap() {
        if (!running)
            return
        _update()
        const next = laps.slice()
        next.push({ lap: elapsed - lastLapTotal, total: elapsed })
        lastLapTotal = elapsed
        laps = next
        _save()
    }
    function reset() {
        if (running)
            return
        accumulated = 0
        elapsed = 0
        lastLapTotal = 0
        laps = []
        _save()
    }
    // Rows newest first: the lap in progress, then the finished ones; best green, worst red.
    readonly property var rows: {
        const out = []
        let best = -1, worst = -1
        if (laps.length >= 2) {
            let lo = Infinity, hi = -Infinity
            for (let i = 0; i < laps.length; ++i) {
                if (laps[i].lap < lo) { lo = laps[i].lap; best = i }
                if (laps[i].lap > hi) { hi = laps[i].lap; worst = i }
            }
        }
        if (laps.length > 0 || running)
            out.push({ n: laps.length + 1, text: "", kind: "current" })
        for (let i = laps.length - 1; i >= 0; --i)
            out.push({ n: i + 1, text: Fmt.stopwatch(laps[i].lap), kind: i === best ? "best" : (i === worst ? "worst" : "normal") })
        return out
    }

    Timer {
        interval: 16
        repeat: true
        running: page.running
        onTriggered: page._update()
    }

    Item {
        id: content
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight

        // Face area: swipe sideways between digits and the dial.
        KitSpring {
            id: slide
            response: 0.4
            dampingFraction: 0.9
        }
        Item {
            id: faceArea
            objectName: "faceArea"
            width: parent.width
            height: 280
            clip: true

            Item {
                id: digitsPane
                width: faceArea.width
                height: faceArea.height
                x: -slide.value * faceArea.width
                DigitsText {
                    objectName: "bigDigits"
                    anchors.centerIn: parent
                    text: Fmt.stopwatch(page.elapsed)
                    pixelSize: page.elapsed >= 3600000 ? 62 : 76
                    weight: Font.ExtraLight
                }
            }
            Item {
                id: dialPane
                width: faceArea.width
                height: faceArea.height
                x: (1 - slide.value) * faceArea.width
                StopwatchFace {
                    objectName: "dial"
                    anchors.centerIn: parent
                    size: 252
                    elapsedMs: page.elapsed
                }
            }

            DragHandler {
                id: swipe
                target: null
                xAxis.enabled: true
                yAxis.enabled: false
                property real startValue: 0
                property real lastX: 0
                property real vel: 0
                onActiveChanged: {
                    if (active) {
                        startValue = slide.value
                        lastX = 0
                        vel = 0
                    } else {
                        const projected = slide.value + vel * 0.12
                        const target = projected > 0.5 ? 1 : 0
                        if (target !== Math.round(startValue))
                            KitHaptics.selection()
                        slide.animateTo(target, vel)
                    }
                }
                onTranslationChanged: {
                    if (!active)
                        return
                    vel = -(translation.x - lastX) / faceArea.width * 60
                    lastX = translation.x
                    const v = startValue - translation.x / faceArea.width
                    slide.snapTo(v < 0 ? v * 0.3 : (v > 1 ? 1 + (v - 1) * 0.3 : v))
                }
            }
            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: slide.animateTo(slide.target > 0.5 ? 0 : 1, 0)
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: faceArea.height - 4
            spacing: 8
            Repeater {
                model: 2
                delegate: Rectangle {
                    required property int index
                    width: 7
                    height: 7
                    radius: 3.5
                    color: Math.round(slide.value) === index ? KitTheme.label : KitTheme.tertiaryLabel
                }
            }
        }

        Item {
            id: buttons
            y: faceArea.height + 20
            width: parent.width
            height: 90
            RoundButton {
                objectName: "lapButton"
                x: KitTheme.margin + 8
                text: page.running || !page.hasTime ? "Lap" : "Reset"
                tint: KitTheme.gray
                textColor: KitTheme.label
                fillColor: KitTheme.fill
                enabled: page.hasTime
                onClicked: page.running ? page.lap() : page.reset()
            }
            RoundButton {
                objectName: "startButton"
                x: parent.width - width - KitTheme.margin - 8
                text: page.running ? "Stop" : "Start"
                tint: page.running ? KitTheme.red : KitTheme.green
                onClicked: page.toggle()
            }
        }

        ListView {
            id: lapList
            objectName: "lapList"
            y: buttons.y + buttons.height + 12
            width: parent.width
            height: parent.height - y
            clip: true
            model: page.rows
            bottomMargin: KitTheme.spacing.l
            boundsBehavior: Flickable.DragAndOvershootBounds
            header: Rectangle {
                width: lapList.width - 2 * KitTheme.margin
                x: KitTheme.margin
                height: KitTheme.hairline
                color: KitTheme.separator
            }
            delegate: Item {
                id: lapRow
                required property var modelData
                objectName: "lapRow" + modelData.n
                width: lapList.width
                height: 46
                KitText {
                    x: KitTheme.margin + KitTheme.spacing.s
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Lap " + lapRow.modelData.n
                    color: lapRow.modelData.kind === "best" ? KitTheme.green
                         : lapRow.modelData.kind === "worst" ? KitTheme.red
                         : lapRow.modelData.kind === "current" ? KitTheme.secondaryLabel : KitTheme.label
                }
                DigitsText {
                    x: parent.width - width - KitTheme.margin - KitTheme.spacing.s
                    anchors.verticalCenter: parent.verticalCenter
                    text: lapRow.modelData.kind === "current" ? Fmt.stopwatch(page.elapsed - page.lastLapTotal) : lapRow.modelData.text
                    pixelSize: 19
                    weight: Font.Normal
                    digitWidth: 11.5
                    color: lapRow.modelData.kind === "best" ? KitTheme.green
                         : lapRow.modelData.kind === "worst" ? KitTheme.red
                         : lapRow.modelData.kind === "current" ? KitTheme.secondaryLabel : KitTheme.label
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    x: KitTheme.margin
                    width: parent.width - 2 * KitTheme.margin
                    height: KitTheme.hairline
                    color: KitTheme.separator
                }
            }
        }
    }
}
