import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Page {
    id: page
    objectName: "timersPage"
    title: "Timers"

    property var timers: []                // [{ id, total, label, running, endAt, remaining }]
    property real tnow: Date.now()
    property string pickLabel: ""
    property int pickHours: 0
    property int pickMinutes: 5
    property int pickSeconds: 0
    readonly property real pickedMs: ((pickHours * 60 + pickMinutes) * 60 + pickSeconds) * 1000
    readonly property bool anyRunning: {
        for (const t of timers)
            if (t.running)
                return true
        return false
    }

    function _clock() { return Date.now() }
    function remainingOf(t) { return t.running ? Math.max(0, t.endAt - tnow) : t.remaining }

    function startTimer(ms, label) {
        if (ms <= 0)
            return ""
        const id = "t" + Date.now().toString(36) + Math.floor(Math.random() * 1296).toString(36)
        const next = timers.slice()
        next.unshift({ id: id, total: ms, label: label || Fmt.spokenDuration(ms / 1000), running: true, endAt: _clock() + ms, remaining: ms })
        timers = next
        tnow = _clock()
        return id
    }
    // Every change is handed to the manager: it persists the list and keeps a systemd unit per
    // running countdown, so a timer survives the app and still wakes the user.
    onTimersChanged: { if (!ClockCore.mock) AlarmManager.setTimers(timers) }
    function _patch(id, fn) {
        timers = timers.map(t => t.id === id ? fn(Object.assign({}, t)) : t)
    }
    function pause(id) {
        tnow = _clock()
        _patch(id, t => { t.remaining = Math.max(0, t.endAt - tnow); t.running = false; return t })
    }
    function resume(id) {
        tnow = _clock()
        _patch(id, t => { t.endAt = _clock() + t.remaining; t.running = true; return t })
    }
    function remove(id) {
        timers = timers.filter(t => t.id !== id)
    }
    function tick() {
        tnow = _clock()
        const done = timers.filter(t => t.running && t.endAt <= tnow)
        if (done.length === 0)
            return
        timers = timers.filter(t => !(t.running && t.endAt <= tnow))
        KitHaptics.notification(KitHaptics.Success)
        for (const t of done)
            AlarmManager.timerDone(t.id, t.label)
    }

    Component.onCompleted: {
        if (!ClockCore.mock) {
            timers = AlarmManager.timers()   // survivors of a previous run; finished ones ring on the next tick
            tnow = _clock()
        } else {
            // Deterministic demo content (mock mode only): one paused and one almost finished timer.
            timers = [{ id: "m1", total: 300000, label: "Tea", running: false, endAt: 0, remaining: 192000 },
                      { id: "m2", total: 1500000, label: "Focus", running: false, endAt: 0, remaining: 1311000 }]
        }
    }

    Connections {
        target: AlarmManager
        // A unit-started instance handed us a finished countdown (the manager already removed it).
        function onTimersChanged() {
            const keep = AlarmManager.timers().map(t => t.id)
            page.timers = page.timers.filter(t => keep.indexOf(t.id) >= 0)
        }
    }

    Timer {
        interval: 100
        repeat: true
        running: page.anyRunning
        onTriggered: page.tick()
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent

        ListSection {
            header: "New timer"
            Item {
                width: parent.width
                height: 204
                Rectangle {
                    x: KitTheme.spacing.l
                    width: parent.width - 2 * KitTheme.spacing.l
                    height: 40
                    y: (parent.height - 40) / 2
                    radius: KitTheme.radius.small + 2
                    color: KitTheme.tertiaryFill
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 0
                    WheelPicker {
                        objectName: "hoursWheel"
                        width: 104
                        height: 204
                        textWidth: 44
                        alignment: Text.AlignRight
                        fontSize: 24
                        model: { const a = []; for (let i = 0; i < 24; ++i) a.push(String(i)); return a }
                        unit: "hr"
                        value: page.pickHours
                        onMoved: (i) => page.pickHours = i
                    }
                    WheelPicker {
                        objectName: "minutesWheel"
                        width: 116
                        height: 204
                        textWidth: 44
                        alignment: Text.AlignRight
                        fontSize: 24
                        model: { const a = []; for (let i = 0; i < 60; ++i) a.push(String(i)); return a }
                        unit: "min"
                        value: page.pickMinutes
                        onMoved: (i) => page.pickMinutes = i
                    }
                    WheelPicker {
                        objectName: "secondsWheel"
                        width: 112
                        height: 204
                        textWidth: 44
                        alignment: Text.AlignRight
                        fontSize: 24
                        model: { const a = []; for (let i = 0; i < 60; ++i) a.push(String(i)); return a }
                        unit: "sec"
                        value: page.pickSeconds
                        onMoved: (i) => page.pickSeconds = i
                    }
                }
            }
            Item {
                width: parent.width
                height: KitTheme.rowHeight
                KitText {
                    x: KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Label"
                }
                TextInput {
                    id: labelInput
                    objectName: "timerLabelInput"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 110
                    width: parent.width - x - KitTheme.margin
                    horizontalAlignment: TextInput.AlignRight
                    font: KitTheme.body
                    color: KitTheme.secondaryLabel
                    selectionColor: Qt.alpha(KitTheme.orange, 0.4)
                    clip: true
                    maximumLength: 40
                    onTextEdited: page.pickLabel = text
                    KitText {
                        visible: !labelInput.text && !labelInput.activeFocus
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignRight
                        text: "Timer"
                        color: KitTheme.tertiaryLabel
                    }
                }
            }
            Item {
                width: parent.width
                height: 108
                RoundButton {
                    objectName: "startTimer"
                    anchors.centerIn: parent
                    text: "Start"
                    tint: KitTheme.green
                    enabled: page.pickedMs > 0
                    onClicked: { labelInput.focus = false; page.startTimer(page.pickedMs, page.pickLabel); page.pickLabel = ""; labelInput.text = "" }
                }
            }
        }

        ListSection {
            header: "Timers"
            visible: page.timers.length > 0
            Repeater {
                model: page.timers
                delegate: SwipeActions {
                    id: swipe
                    required property var modelData
                    objectName: "timerSwipe_" + modelData.id
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: (name) => { KitHaptics.impact(KitHaptics.Medium); page.remove(modelData.id) }
                    Item {
                        id: trow
                        objectName: "timerRow_" + swipe.modelData.id
                        property bool isLast: false
                        property bool isFirst: false
                        property real cornerRadius: 0
                        readonly property real remaining: page.remainingOf(swipe.modelData)
                        width: parent.width
                        height: 104
                        TimerRing {
                            id: ring
                            objectName: "timerRing"
                            x: KitTheme.margin
                            anchors.verticalCenter: parent.verticalCenter
                            size: 76
                            progress: swipe.modelData.total > 0 ? trow.remaining / swipe.modelData.total : 0
                            tint: swipe.modelData.running ? KitTheme.orange : KitTheme.gray
                            KitIcon {
                                anchors.centerIn: parent
                                size: 24
                                filled: true
                                strokeWidth: 1.5
                                color: KitTheme.label
                                path: swipe.modelData.running ? "M 8 5 L 8 19 M 16 5 L 16 19" : "M 8 5 L 19 12 L 8 19 Z"
                            }
                            MouseArea {
                                objectName: "timerToggle"
                                anchors.fill: parent
                                onClicked: {
                                    KitHaptics.impact(KitHaptics.Light)
                                    swipe.modelData.running ? page.pause(swipe.modelData.id) : page.resume(swipe.modelData.id)
                                }
                            }
                        }
                        Column {
                            x: ring.x + ring.width + KitTheme.spacing.l
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - KitTheme.margin
                            DigitsText {
                                objectName: "timerRemaining"
                                text: Fmt.countdown(trow.remaining)
                                pixelSize: 46
                                weight: Font.Light
                                color: swipe.modelData.running ? KitTheme.label : KitTheme.secondaryLabel
                            }
                            KitText {
                                width: parent.width
                                text: swipe.modelData.label
                                font: KitTheme.subheadline
                                color: KitTheme.secondaryLabel
                            }
                        }
                        Rectangle {
                            visible: !trow.isLast
                            anchors.bottom: parent.bottom
                            x: KitTheme.margin
                            width: parent.width - x
                            height: KitTheme.hairline
                            color: KitTheme.separator
                        }
                    }
                }
            }
        }
    }
}
