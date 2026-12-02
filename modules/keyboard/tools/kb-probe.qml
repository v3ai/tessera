// kb-probe.qml - timing and screenshot probe for the keyboard presentation, loaded into a
// nested tessera by kb-timing.sh (through --eval; not part of the module).
//
// Logs "kb-probe: <epoch ms> <event>": the field asking for the keyboard (fieldActive), the
// ShellState writes, then one line per frame while the panel slides (time since the show /
// hide started, frame gap, panel top, the app view's height and its client buffer's height)
// and a summary line once it settled. With shotPrefix / shotTimes it also grabs the whole
// screen that many ms after each show and hide starts.
import QtQuick
import Tessera.Core

Item {
    id: p
    property Item kb: parent
    property string shotPrefix: ""
    property var shotTimes: []
    property bool tracking: false
    property real tStart: 0
    property real tLast: 0
    property int frames: 0
    property int shotIndex: 0
    property real maxGap: 0

    function now() { return Date.now() }
    function log(s) { console.info("kb-probe: " + now() + " " + s) }
    function appView() {
        const l = Registry.object("slot.appwindows")
        if (!l)
            return null
        for (let i = 0; i < l.children.length; ++i) {
            const c = l.children[i]
            if (c.surfaceHeight !== undefined && c.visible && c.windowId >= 0)
                return c
        }
        return null
    }

    Connections {
        target: p.kb
        function on_FieldActiveChanged() { p.log("fieldActive " + p.kb._fieldActive) }
        function onPresentedChanged() {
            p.log("presented " + p.kb.presented)
            p.tracking = true
            p.tStart = p.now()
            p.tLast = p.tStart
            p.frames = 0
            p.maxGap = 0
            p.shotIndex = 0
            shotTimer.schedule()
        }
    }
    Connections {
        target: ShellState
        function onKeyboardHeightChanged() { p.log("ShellState.keyboardHeight " + ShellState.keyboardHeight) }
    }
    Connections {
        target: p.Window.window
        function onFrameSwapped() {
            if (!p.tracking)
                return
            const t = p.now()
            const v = p.kb.view
            const a = p.appView()
            const gap = t - p.tLast
            if (p.frames > 0 && gap > p.maxGap)
                p.maxGap = gap
            p.frames++
            const top = v.visible ? v.y + v.height - p.kb.engine.totalHeight : -1
            p.log("frame " + p.frames + " +" + (t - p.tStart) + "ms gap " + gap + " panelTop " + top.toFixed(1)
                  + (a ? " appHeight " + a.height.toFixed(1) + " bufferHeight " + a.surfaceHeight.toFixed(1) : ""))
            p.tLast = t
            if (p.frames > 3 && p.kb.presented && Math.abs(v.y - (p.kb.height - v.height)) < 1) {
                p.log("settled after " + (t - p.tStart) + " ms, " + p.frames + " frames, longest frame gap " + p.maxGap + " ms")
                p.tracking = false
            } else if (p.frames > 3 && !p.kb.presented && !v.visible) {
                p.log("hidden after " + (t - p.tStart) + " ms, " + p.frames + " frames, longest frame gap " + p.maxGap + " ms")
                p.tracking = false
            }
        }
    }
    Timer {
        id: shotTimer
        function schedule() {
            if (p.shotPrefix === "" || p.shotIndex >= p.shotTimes.length)
                return
            interval = Math.max(1, p.tStart + p.shotTimes[p.shotIndex] - p.now())
            restart()
        }
        onTriggered: {
            const name = p.shotPrefix + (p.kb.presented ? "show" : "hide") + "-" + p.shotTimes[p.shotIndex] + ".png"
            p.Window.window.contentItem.grabToImage(function(r) { r.saveToFile(name); p.log("shot " + name) })
            p.shotIndex++
            schedule()
        }
    }
    Component.onCompleted: {
        // Xvfb has no window manager: without focus the shell's window routes no input
        // method requests to the keyboard.
        p.Window.window.requestActivate()
        log("ready")
    }
}
