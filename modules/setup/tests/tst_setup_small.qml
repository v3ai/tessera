import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Setup

// The passcode page on a short screen (360 x 640): nothing overlaps.
Item {
    id: root
    width: 360
    height: 640

    SetupAssistant { id: setup; anchors.fill: parent }

    TestCase {
        name: "SetupSmall"
        when: windowShown

        function init() {
            ShellState.reset()
            ShellState.setupComplete = false
            setup.store.complete = false
            setup.passcodeStepEnabled = true
        }
        function cleanup() { ShellState.reset() }

        function rect(item) {
            var p = item.mapToItem(root, 0, 0)
            return { top: p.y, bottom: p.y + item.height }
        }
        function check() {
            var pp = findChild(setup, "page_passcode")
            var sub = rect(findChild(pp, "subtitle"))
            var dots = rect(findChild(pp, "dots"))
            var pad = rect(findChild(pp, "keypad"))
            var opt = rect(findChild(pp, "passcodeOptions"))
            var sec = rect(findChild(pp, "secondary"))
            verify(dots.top >= sub.bottom, "dots below subtitle " + dots.top + " " + sub.bottom)
            verify(pad.top >= dots.bottom, "keypad below dots")
            verify(opt.top >= pad.bottom - 1, "options below keypad " + opt.top + " " + pad.bottom)
            verify(sec.top >= opt.bottom, "Set Up Later below options " + sec.top + " " + opt.bottom)
            var pr = findChild(pp, "primary")
            if (pr.visible && pr.height > 0)
                verify(rect(pr).top >= opt.bottom, "Next below options")
            return pp
        }
        function test_noOverlap() {
            setup.goTo(setup.stepPasscode)
            tryCompare(setup, "position", setup.stepPasscode)
            wait(100)
            var pp = check()
            pp.chooseFormat("custom", 0)
            wait(100)
            check()
        }
    }
}
