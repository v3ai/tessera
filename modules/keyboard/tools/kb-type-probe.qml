// kb-type-probe.qml - per-key cost of typing into a real client, loaded into a nested
// tessera by kb-typing.sh (through --eval; not part of the module).
//
// Once a field has the keyboard it types `text` with real touches on the key caps
// (touch down, `holdMs` later touch up, one key every `keyMs`), and logs
//   kb-type: key <c> down <ms> up <ms>      GUI-thread time inside the two touch calls
//   kb-type: summary ...                    totals, the slowest key, frame gaps while typing
// Frame gaps are the times between frameSwapped while keys are being typed: a long one is
// a frame the shell missed (GUI thread or sync busy). "stalls" come from a precise 1 ms
// timer on the GUI thread (KeyboardEngine.stallWatch): every tick more than `stallMs` late
// is time the thread was busy with something else (touch handling, context updates from
// the client, bindings, the scene graph sync), whoever caused it.
import QtQuick
import Tessera.Core

Item {
    id: p
    property Item kb: parent
    property string text: "the quick brown fox jumps over teh lazy dog. hello world again"
    property int keyMs: 120
    property int holdMs: 45
    property int startDelay: 1200
    property int index: 0
    property real downTotal: 0
    property real upTotal: 0
    property real worst: 0
    property string worstKey: ""
    property real lastFrame: 0
    property real maxGap: 0
    property int longGaps: 0
    property int frames: 0
    property bool typing: false
    property var _key: null
    property real _down: 0
    property real stallMs: 3

    function log(s) { console.info("kb-type: " + s) }
    function keyFor(c) {
        const keys = kb.engine.keys
        // "\b" taps the delete key, "\n" the return key.
        const id = c === " " ? "space" : c === "\b" ? "delete" : c === "\n" ? "return" : c
        for (let i = 0; i < keys.length; ++i)
            if (keys[i].id === id)
                return keys[i]
        return null
    }
    Connections {
        target: p.kb
        function on_FieldActiveChanged() { if (p.kb._fieldActive && !p.typing && p.index === 0) start.restart() }
    }
    Component.onCompleted: if (kb._fieldActive) start.restart()
    Timer { id: start; interval: p.startDelay; onTriggered: { p.typing = true; p.lastFrame = 0; p.kb.engine.stallWatch(p.stallMs); step.start() } }
    Timer {
        id: step
        interval: p.keyMs
        repeat: true
        onTriggered: {
            if (p.index >= p.text.length) {
                stop()
                p.typing = false
                const w = p.kb.engine.stallWatch(0)
                p.log("summary keys " + p.index + " down " + p.downTotal.toFixed(1) + " ms up " + p.upTotal.toFixed(1)
                      + " ms mean " + ((p.downTotal + p.upTotal) / p.index).toFixed(2) + " ms/key worst " + p.worst.toFixed(1)
                      + " ms (" + p.worstKey + ") stalls>" + p.stallMs + "ms " + w.count + " total " + w.totalMs.toFixed(0)
                      + " ms max " + w.maxMs.toFixed(1) + " ms frames " + p.frames + " maxGap " + p.maxGap.toFixed(0) + " ms gaps>34ms " + p.longGaps)
                return
            }
            const c = p.text.charAt(p.index)
            p._key = p.keyFor(c)
            if (!p._key) { p.index++; return }
            const t0 = p.kb.engine.monotonicMs()
            p.kb.engine.touchDown(1, p._key.x + p._key.width / 2, p._key.y + p._key.height / 2)
            p._down = p.kb.engine.monotonicMs() - t0
            up.start()
        }
    }
    Timer {
        id: up
        interval: p.holdMs
        onTriggered: {
            const t0 = p.kb.engine.monotonicMs()
            p.kb.engine.touchUp(1, p._key.x + p._key.width / 2, p._key.y + p._key.height / 2)
            const u = p.kb.engine.monotonicMs() - t0
            p.downTotal += p._down
            p.upTotal += u
            if (p._down + u > p.worst) { p.worst = p._down + u; p.worstKey = p.text.charAt(p.index) }
            p.log("key " + JSON.stringify(p.text.charAt(p.index)) + " down " + p._down.toFixed(2) + " up " + u.toFixed(2))
            p.index++
        }
    }
    Connections {
        target: p.Window.window
        function onFrameSwapped() {
            if (!p.typing)
                return
            const t = p.kb.engine.monotonicMs()
            if (p.lastFrame > 0) {
                const gap = t - p.lastFrame
                // Only gaps inside a burst of frames count: an idle shell draws nothing.
                if (gap < 100) {
                    p.frames++
                    if (gap > p.maxGap) p.maxGap = gap
                    if (gap > 34) p.longGaps++
                }
            }
            p.lastFrame = t
        }
    }
}
