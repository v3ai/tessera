import QtQuick
import QtTest
import Tessera.Core
import Tessera.Android

Item {
    width: 393
    height: 851

    AndroidStatusCard { id: card; width: parent.width; fillBackground: true }

    TestCase {
        name: "AndroidStatusCard"
        when: windowShown

        function child(name) { return findChild(card, name) }
        function shown(name) { return child(name).visible }
        function click(name) {
            var b = child(name)
            verify(b.visible, name + " visible")
            // The Column positions its buttons on the next polish after a state change.
            waitForItemPolished(b.parent)
            mouseClick(b, b.width / 2, b.height / 2)
        }

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            Android.mockReset("")
            Android.mockStepMs = 10
            Android.mockBootMs = 100
        }
        function cleanup() {
            AppWindowModel.closeAll()
            Android.mockReset("")
        }

        function test_setUpThenStartAndStop() {
            Android.mockReset("not-installed")
            Android.mockStepMs = 10
            compare(child("androidStatusText").text, "Android is not set up")
            verify(shown("androidSetupVanilla"))
            verify(shown("androidSetupGapps"))
            verify(!shown("androidSessionButton"))
            verify(!shown("androidSetupProgress"))

            click("androidSetupVanilla")
            compare(Android.state, "installing")
            verify(shown("androidSetupProgress"))
            verify(!shown("androidSetupVanilla"))
            tryVerify(function() { return Android.setupPercent >= 50 }, 3000)
            tryVerify(function() { return child("androidSetupProgressFill").width > child("androidSetupProgress").width * 0.3 }, 3000)
            tryCompare(Android, "state", "stopped", 3000)
            compare(Android.variant, "vanilla")
            compare(child("androidStatusDetail").text, "4 Android apps")

            verify(shown("androidSessionButton"))
            compare(child("androidSessionButton").text, "Start Android")
            click("androidSessionButton")
            compare(Android.state, "starting")
            verify(!child("androidSessionButton").enabled)
            tryCompare(Android, "state", "running", 3000)
            compare(child("androidSessionButton").text, "Stop Android")
            compare(child("androidStatusText").text, "Android is running")
            click("androidSessionButton")
            compare(Android.state, "stopped")
        }

        function test_gappsVariant() {
            Android.mockReset("not-installed")
            Android.mockStepMs = 10
            click("androidSetupGapps")
            tryCompare(Android, "state", "stopped", 3000)
            compare(Android.variant, "gapps")
        }

        function test_unsupportedShowsWhyAndNoActions() {
            Android.mockReset("unsupported")
            compare(child("androidStatusText").text, "Android apps unavailable")
            compare(child("androidStatusDetail").text, "Waydroid is not installed")
            verify(!shown("androidSetupVanilla"))
            verify(!shown("androidSetupGapps"))
            verify(!shown("androidSessionButton"))
            verify(!shown("androidRetry"))
        }

        function test_failedStartOffersRetry() {
            Android.mockFailNext = "The Android container service is not running"
            click("androidSessionButton")
            tryCompare(Android, "state", "error", 3000)
            compare(child("androidStatusText").text, "The Android container service is not running")
            verify(shown("androidRetry"))
            verify(!shown("androidSetupVanilla"))
            click("androidRetry")
            tryCompare(Android, "state", "running", 3000)
            verify(!shown("androidRetry"))
        }

        function test_failedSetupOffersSetupAgain() {
            Android.mockReset("not-installed")
            Android.mockStepMs = 10
            Android.mockFailNext = "Download failed"
            click("androidSetupVanilla")
            tryCompare(Android, "state", "error", 3000)
            compare(child("androidStatusText").text, "Download failed")
            verify(shown("androidSetupVanilla"))
            verify(!shown("androidRetry"))
        }
    }
}
