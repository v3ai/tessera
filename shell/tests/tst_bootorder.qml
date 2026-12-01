// Boot order (Main.qml "boot order"): with deferSlots the first frame waits only for the
// slots it shows; the rest load after it, asynchronously, in Main.bootOrder.
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Shell

Item {
    id: root
    width: 393
    height: 851

    Component {
        id: deferredMain
        Main { anchors.fill: parent; deferSlots: true }
    }

    TestCase {
        name: "BootOrder"
        when: windowShown

        property var loadOrder: []
        readonly property var alwaysAtBoot: ["wallpaper", "appwindows", "android", "appswitcher", "statusbar", "touches"]
        readonly property var deferrable: ["homescreen", "search", "lockscreen", "notificationcenter", "call", "banners",
            "controlcenter", "osd", "power", "setup", "keyboard"]

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            Session.disabledSlots = []
        }
        function cleanup() {
            Session.disabledSlots = []
            AppWindowModel.closeAll()
        }

        function slotItem(shell, name) {
            const s = findChild(shell, "slot." + name)
            verify(s, "slot " + name + " missing")
            return s.item
        }
        // Creates a deferred Main and records the order in which its deferred slots load.
        function boot() {
            const shell = createTemporaryObject(deferredMain, root)
            verify(shell)
            const order = []
            loadOrder = order
            for (const name of deferrable) {
                const s = findChild(shell, "slot." + name)
                s.loaded.connect(function () { order.push(name) })
            }
            return shell
        }
        function waitForBoot(shell) {
            tryCompare(shell, "bootComplete", true, 15000 * Session.timeoutScale)
        }
        function expectedOrder(shell, skip) {
            const out = []
            for (const s of shell.bootOrder)
                if (skip.indexOf(s.name) < 0)
                    out.push(s.name)
            return out
        }

        function test_lockedBootShowsOnlyTheLockScreen() {
            ShellState.locked = true
            ShellState.setupComplete = true
            const shell = boot()
            // Created with Main: what the locked first frame shows.
            for (const name of alwaysAtBoot.concat(["lockscreen"]))
                verify(slotItem(shell, name) !== null, name + " must load with Main")
            for (const name of ["homescreen", "controlcenter", "notificationcenter", "keyboard", "search", "setup",
                                "power", "banners", "osd", "call"])
                compare(slotItem(shell, name), null, name + " must wait for the first frame")
            verify(!shell.bootComplete)
            waitForBoot(shell)
            for (const name of deferrable)
                verify(slotItem(shell, name) !== null, name + " never loaded")
            // Home first (unlocking shows it), then the rest in bootOrder.
            compare(loadOrder, expectedOrder(shell, ["lockscreen"]))
            compare(loadOrder[0], "homescreen")
            verify(Registry.has("slot.keyboard"))
        }

        function test_unlockedBootShowsTheHomeScreen() {
            ShellState.locked = false
            ShellState.setupComplete = true
            const shell = boot()
            verify(slotItem(shell, "homescreen") !== null)
            compare(slotItem(shell, "lockscreen"), null)
            compare(slotItem(shell, "setup"), null)
            waitForBoot(shell)
            compare(loadOrder, expectedOrder(shell, ["homescreen"]))
            verify(slotItem(shell, "lockscreen") !== null)
        }

        function test_setupBootShowsTheAssistant() {
            ShellState.locked = false
            ShellState.setupComplete = false
            const shell = boot()
            verify(slotItem(shell, "setup") !== null)
            verify(slotItem(shell, "setup").visible)
            waitForBoot(shell)
            compare(loadOrder, expectedOrder(shell, ["homescreen", "setup"]))
        }

        // Disabled slots (TESSERA_DISABLE_SLOTS) are skipped and do not stall the sequence.
        function test_disabledSlotsAreSkipped() {
            ShellState.locked = true
            ShellState.setupComplete = true
            Session.disabledSlots = ["keyboard", "controlcenter"]
            const shell = boot()
            waitForBoot(shell)
            compare(slotItem(shell, "keyboard"), null)
            compare(slotItem(shell, "controlcenter"), null)
            compare(loadOrder, expectedOrder(shell, ["lockscreen", "keyboard", "controlcenter"]))
        }

        // Once booted, a deferred shell works like one created in one go: a slot that came
        // late (Control Center) still opens.
        function test_lateSlotsWork() {
            ShellState.locked = false
            ShellState.setupComplete = true
            const shell = boot()
            waitForBoot(shell)
            ShellState.ccOpen = true
            const cc = slotItem(shell, "controlcenter")
            tryVerify(function () { return cc.visible }, 3000 * Session.timeoutScale)
            ShellState.ccOpen = false
        }
    }
}
