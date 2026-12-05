import QtQuick
import QtTest
import Tessera.Core
import Tessera.Shell

// The whole shell at a synthetic device profile (ctest shell.profile_*, TESSERA_DEVICE=<json> from
// this directory): it loads without QML warnings (the test runner fails on any) and no visible text
// or image of the home screen, lock screen, status bar or Control Center sticks out of the screen.
Item {
    id: root
    width: Theme.screenWidth
    height: Theme.screenHeight

    Main { id: shell; anchors.fill: parent }

    TestCase {
        name: "ProfileSmoke"
        when: windowShown

        property bool instantBefore: false

        function initTestCase() {
            instantBefore = Session.instantAnimations
            Session.instantAnimations = true
        }
        function cleanupTestCase() { Session.instantAnimations = instantBefore }
        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
        }

        readonly property var slotNames: ["wallpaper", "homescreen", "appswitcher", "lockscreen", "statusbar",
                                          "controlcenter", "notificationcenter"]

        function slotsLoaded() {
            for (var i = 0; i < slotNames.length; ++i) {
                var s = findChild(shell, "slot." + slotNames[i])
                if (!s || s.item === null)
                    return false
            }
            return true
        }

        function isContent(item) {
            var t = String(item)
            if (t.indexOf("QQuickText") === 0)
                return item.text !== undefined && String(item.text).length > 0
            return t.indexOf("QQuickImage") === 0 && item.status === Image.Ready
        }

        function describe(item) {
            var path = []
            for (var p = item; p && p !== root; p = p.parent)
                if (p.objectName)
                    path.unshift(p.objectName)
            var r = item.mapToItem(root, 0, 0, item.width, item.height)
            return path.join("/") + " " + String(item).split("(")[0]
                   + (item.text !== undefined ? " '" + item.text + "'" : "")
                   + " at " + Math.round(r.x) + "," + Math.round(r.y) + " " + Math.round(r.width) + "x" + Math.round(r.height)
        }

        // Visible leaves (text, images) that are partly on screen must be wholly on screen. Clipped
        // subtrees (scroll views, cards) and the wallpaper (oversized for parallax) are not checked.
        function collect(item, out) {
            var kids = item.children
            for (var i = 0; i < kids.length; ++i) {
                var c = kids[i]
                if (!c.visible || c.opacity < 0.01 || c.objectName === "slot.wallpaper")
                    continue
                if (c.children.length === 0 && c.width > 0 && c.height > 0 && isContent(c)) {
                    var r = c.mapToItem(root, 0, 0, c.width, c.height)
                    var onScreen = r.x < root.width && r.x + r.width > 0 && r.y < root.height && r.y + r.height > 0
                    var inside = r.x >= -1 && r.y >= -1 && r.x + r.width <= root.width + 1 && r.y + r.height <= root.height + 1
                    if (onScreen && !inside)
                        out.push(describe(c))
                }
                if (!c.clip)
                    collect(c, out)
            }
        }

        function checkOnScreen(state) {
            var out = []
            collect(shell, out)
            verify(out.length === 0, state + ": laid out off-screen at " + root.width + "x" + root.height + ":\n  " + out.join("\n  "))
        }

        function test_profileGeometry() {
            compare(root.width, Session.device.logicalWidth)
            compare(root.height, Session.device.logicalHeight)
            verify(Session.device.outputScale >= Session.device.scale)
            verify(Session.deviceName !== "reference", "TESSERA_DEVICE must name a smoke-test profile")
        }

        function test_home() {
            tryVerify(slotsLoaded, 20000 * Session.timeoutScale, "every slot loads")
            ShellState.locked = false
            wait(300)
            checkOnScreen("home")
        }

        function test_lockScreen() {
            tryVerify(slotsLoaded, 20000 * Session.timeoutScale)
            ShellState.locked = true
            wait(300)
            checkOnScreen("lock screen")
        }

        function test_controlCenter() {
            tryVerify(slotsLoaded, 20000 * Session.timeoutScale)
            ShellState.locked = false
            ShellState.ccOpen = true
            wait(500)
            checkOnScreen("control center")
            ShellState.ccOpen = false
        }
    }
}
