import QtQuick
import QtTest
import Tessera.Core
import Tessera.Android

Item {
    id: root
    width: 393
    height: 851

    AndroidLaunchSplash { id: splash; anchors.fill: parent }

    TestCase {
        name: "AndroidLaunchSplash"
        when: windowShown

        function card() { return findChild(splash, "androidLaunchSplash") }
        function text(name) { return findChild(splash, name).text }
        function windowOf(pkg) { return AppWindowModel.findByAppId("waydroid." + pkg) }

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            Android.mockReset("")
            Android.mockBootMs = 600
            Android.mockStepMs = 10
            splash.failureHoldMs = 400
            splash.clearFailure()
            tryVerify(function() { return !card().visible }, 3000)
        }
        function cleanup() {
            splash.failureHoldMs = 2500
            AppWindowModel.closeAll()
            Android.mockReset("")
            ShellState.reset()
        }

        function test_showsWhileAndroidStartsThenTheWindow() {
            Android.launchApp("org.fdroid.fdroid")
            compare(Android.state, "starting")
            tryVerify(function() { return card().visible && card().opacity > 0.9 }, 2000)
            compare(text("androidSplashLabel"), "F-Droid")
            // Whichever part of the boot it is in by now (the card needs a moment to fade in).
            verify(["Starting Android…", "Loading Android…"].indexOf(text("androidSplashStatus")) >= 0)
            verify(findChild(splash, "androidSplashProgress").visible)
            verify(!findChild(splash, "androidSplashDetail").visible)
            verify(findChild(splash, "androidSplashIcon").source.toString().indexOf("image://tessera/appicon/") === 0)
            // The card covers the app area, under the status bar.
            compare(card().y, Theme.appArea.y)
            compare(card().height, Theme.appArea.height)

            tryCompare(Android, "state", "running", 3000)
            tryVerify(function() { return windowOf("org.fdroid.fdroid") >= 0 }, 2000)
            compare(Android.pendingLaunch, "")
            tryVerify(function() { return !card().visible }, 3000)
        }

        function test_homeGestureCancelsTheLaunchNotTheBoot() {
            Android.launchApp("com.example.chat")
            tryVerify(function() { return card().visible }, 2000)
            ShellState.goHome()
            compare(Android.pendingLaunch, "")
            tryVerify(function() { return !card().visible }, 3000)
            tryCompare(Android, "state", "running", 3000)
            wait(100)
            compare(windowOf("com.example.chat"), -1)
            // Now Android runs: the next launch opens at once, no splash.
            Android.launchApp("com.example.chat")
            verify(windowOf("com.example.chat") >= 0)
            wait(50)
            verify(!card().visible)
        }

        function test_failedBootShowsUnavailable() {
            Android.mockFailNext = "Android did not finish starting"
            Android.launchApp("com.example.bank")
            tryCompare(Android, "state", "error", 3000)
            tryVerify(function() { return card().visible }, 2000)
            compare(splash.failed, true)
            compare(text("androidSplashLabel"), "Bank")
            compare(text("androidSplashStatus"), "Android apps unavailable")
            verify(findChild(splash, "androidSplashDetail").visible)
            compare(text("androidSplashDetail"), "Android did not finish starting")
            verify(!findChild(splash, "androidSplashProgress").visible)
            // It goes away on its own.
            tryVerify(function() { return !card().visible }, 3000)
            compare(splash.failed, false)
        }

        function test_notSetUpFailsAtOnce() {
            Android.mockReset("not-installed")
            Android.launchApp("org.fdroid.fdroid")
            compare(Android.state, "not-installed")
            compare(splash.failed, true)
            compare(text("androidSplashStatus"), "Android apps unavailable")
            compare(text("androidSplashDetail"), "Android is not set up")
            tryVerify(function() { return !card().visible }, 3000)
        }

        function test_lockHidesItAndUnlockBringsItBack() {
            Android.mockBootMs = 3000
            Android.launchApp("org.fdroid.fdroid")
            tryVerify(function() { return card().visible }, 2000)
            ShellState.locked = true
            tryVerify(function() { return !card().visible }, 3000)
            compare(Android.pendingLaunch, "org.fdroid.fdroid")
            ShellState.locked = false
            tryVerify(function() { return card().visible }, 2000)
        }

        // No silent wait: the bar fills while Android boots, the line says what happens.
        function test_bootShowsProgress() {
            Android.mockBootMs = 3000 // long enough to watch, also on a slow (emulated) machine
            var fill = findChild(splash, "androidSplashProgressFill")
            var thumb = findChild(splash, "androidSplashProgressThumb")
            var track = findChild(splash, "androidSplashProgress")
            Android.launchApp("com.example.chat")
            tryVerify(function() { return card().visible && card().opacity > 0.9 }, 2000)
            verify(splash.determinate)
            verify(fill.visible)
            verify(!thumb.visible)
            verify(["Starting Android…", "Loading Android…"].indexOf(text("androidSplashStatus")) >= 0)
            var early = fill.width
            var earlyPercent = Android.startPercent
            tryVerify(function() { return Android.startPercent >= Math.min(90, earlyPercent + 30) }, 8000)
            tryCompare(findChild(splash, "androidSplashStatus"), "text", "Loading Android…", 8000)
            tryVerify(function() { return fill.width > early + track.width * 0.15 }, 4000)
            verify(fill.width <= track.width)
            tryVerify(function() { return windowOf("com.example.chat") >= 0 }, 10000)
            tryVerify(function() { return !card().visible }, 3000)
        }

        // First boot: F-Droid has its launcher but is installed when first opened. The splash stays
        // up through boot and installation and says which of the two is going on.
        function test_firstOpenOfTheStoreInstallsIt() {
            Android.mockFirstBoot()
            Android.mockBootMs = 1500
            compare(Android.state, "stopped")
            verify(Android.apps.some(function(a) { return a.packageName === "org.fdroid.fdroid" }))
            var lines = []
            var status = findChild(splash, "androidSplashStatus")
            var watch = function() { if (lines.indexOf(status.text) < 0) lines.push(status.text) }
            status.textChanged.connect(watch)
            Android.launchApp("org.fdroid.fdroid")
            tryVerify(function() { return card().visible && card().opacity > 0.9 }, 2000)
            compare(text("androidSplashLabel"), "F-Droid")
            watch()
            tryCompare(Android, "storeState", "installed", 10000)
            tryVerify(function() { return windowOf("org.fdroid.fdroid") >= 0 }, 5000)
            tryVerify(function() { return !card().visible }, 3000)
            status.textChanged.disconnect(watch)
            verify(lines.indexOf("Starting Android…") >= 0, lines.join(" | "))
            verify(lines.indexOf("Installing F-Droid…") < 0 || lines.indexOf("Installing F-Droid…") > lines.indexOf("Starting Android…"), lines.join(" | "))
            compare(splash.failed, false)
        }

        function test_firstOpenOfTheStoreSaysWhyItFailed() {
            Android.mockFirstBoot()
            Android.mockBootMs = 200
            // The installation fails, not the boot.
            var arm = function() { if (Android.state === "running") Android.mockFailNext = "Not enough storage" }
            Android.stateChanged.connect(arm)
            ignoreWarning(/app store not installed/)
            Android.launchApp("org.fdroid.fdroid")
            tryCompare(splash, "failed", true, 3000)
            Android.stateChanged.disconnect(arm)
            compare(text("androidSplashStatus"), "Android apps unavailable")
            compare(text("androidSplashDetail"), "F-Droid could not be installed: Not enough storage")
            tryCompare(splash, "failed", false, 3000)
        }

        // Turned off in Settings: the launch says so instead of doing nothing.
        function test_turnedOffSaysSo() {
            Android.enabled = false
            Android.launchApp("com.example.chat")
            compare(splash.failed, true)
            compare(text("androidSplashDetail"), "Android apps are turned off in Settings")
            compare(Android.state, "stopped")
            Android.enabled = true
        }

        function test_tapsDoNotFallThrough() {
            var fellThrough = false
            var below = Qt.createQmlObject('import QtQuick; MouseArea { anchors.fill: parent; z: -1 }', root)
            below.clicked.connect(function() { fellThrough = true })
            Android.mockBootMs = 3000
            Android.launchApp("org.fdroid.fdroid")
            tryVerify(function() { return card().visible && card().opacity > 0.9 }, 2000)
            mouseClick(root, root.width / 2, root.height / 2)
            verify(!fellThrough)
            below.destroy()
        }
    }
}
