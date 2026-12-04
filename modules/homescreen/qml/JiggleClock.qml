// JiggleClock - the one clock behind the edit-mode jiggle. Every jiggling item (home icons,
// widgets, Today widgets) derives its rotation from `t` with its own period and phase, so a
// single animation drives them all instead of one per item. Items register while they jiggle
// on screen (`hold` / `release`); the clock only runs while somebody does.
pragma Singleton
import QtQuick

QtObject {
    id: clock

    // Seconds since the first jiggler (wraps after a day; floats keep sub-ms precision).
    property real t: 0
    property int users: 0

    function hold(): void { users += 1 }
    function release(): void { users = Math.max(0, users - 1) }

    // sin / cos (2 pi t / period + phase) for a period in seconds.
    function wave(period: var, phase: var): var { return Math.sin(2 * Math.PI * t / period + phase) }
    function cwave(period: var, phase: var): var { return Math.cos(2 * Math.PI * t / period + phase) }

    property NumberAnimation _anim: NumberAnimation {
        target: clock
        property: "t"
        from: 0
        to: 86400
        duration: 86400000
        loops: Animation.Infinite
        running: clock.users > 0
    }
}
