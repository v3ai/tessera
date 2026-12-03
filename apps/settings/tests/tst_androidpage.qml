import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Settings

// Android Apps page, kept apart from tst_settings.qml so each file stays under the ctest timeout.
// Touches in, state out; AndroidService runs its mock (TESSERA_MOCK=1) and PrefsStore is memory-only.
TestCase {
    id: tc
    name: "AndroidPage"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { RootPage { } }
        }
    }

    function findChild(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    property var nav: null

    function start() {
        nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)               // first polish pass
        return nav
    }
    function root() { return findChild(nav, "rootPage") }
    function open(panel) {
        verify(root().open(panel))
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function sw(page, rowName) { return findChild(findChild(page, rowName), "rowSwitch") }
    function tapSwitch(page, rowName) {
        const s = sw(page, rowName)
        verify(s, rowName)
        mouseClick(s)
        wait(60)
    }
    function type(item, text) {
        item.forceActiveFocus()
        for (let i = 0; i < text.length; ++i)
            keyClick(text[i])
    }

    function init() {
        PasscodeStore.clear()
        PrefsStore.setShellValue("doNotDisturb", false)
        WifiService.enabled = true
        TimeService.setNtp(false)
        TimeService.setTime(new Date(Date.UTC(2026, 5, 1, 8, 30)))    // 10:30 in Amsterdam (mock start)
        TimeService.setTimezone("Europe/Amsterdam")
        TimeService.setNtp(true)
        SearchHistory.clear()
        PrefsStore.setShellValue("airplaneMode", false)
        BluetoothService.enabled = true
        MobileService.setRadioEnabled(true)
        AndroidService.mockReset("not-installed")
        AuthClient.mockReset({})
        PrefsStore.setValue("lock.requirePasscodeAfter", 0)
    }

    // ------------------------------------------------------------------ Android Apps

    function test_androidUnavailableWithoutTheService() {
        AndroidService.mockReset("absent")
        start()
        compare(findChild(findChild(nav, "row-android"), "rowValue").text, "")
        const p = open("android")
        compare(p.objectName, "androidPage")
        const empty = findChild(p, "androidUnavailable")
        verify(empty.visible)
        compare(empty.title, "Android apps unavailable")
        verify(!findChild(p, "androidSetup").visible)
        verify(!findChild(p, "androidEnabled").visible)
    }

    // What the phone is like out of the box: Android is set up (its system came with the phone), on and
    // not running; F-Droid is there. Nothing to download, nothing to set up.
    function test_androidReadyOutOfTheBox() {
        AndroidService.mockReset("stopped", "vanilla")
        AndroidService.mockSetBundled(true)
        start()
        compare(findChild(findChild(nav, "row-android"), "rowValue").text, "On")
        const p = open("android")
        verify(!findChild(p, "androidSetup").visible)
        verify(!findChild(p, "androidInstalling").visible)
        const row = findChild(p, "androidEnabled")
        verify(row.visible)
        verify(sw(p, "androidEnabled").checked)
        compare(row.subtitle, "Ready")
        compare(findChild(findChild(p, "androidVariant"), "rowValue").text, "Without Google")
        verify(findChild(p, "androidApp-org.fdroid.fdroid").visible)
        verify(!findChild(p, "androidStop").visible)                  // nothing runs
        verify(findChild(p, "androidStateHint").text.indexOf("uses no memory") >= 0)
        verify(findChild(p, "androidSystemHint").text.indexOf("part of this phone") >= 0)
        compare(findChild(p, "androidChange").text, "Add Google Play…")

        // Off: stays set up, says Off everywhere; on again.
        tapSwitch(p, "androidEnabled")
        tryCompare(AndroidService, "enabled", false, 2000)
        compare(row.subtitle, "Off")
        verify(findChild(p, "androidStateHint").text.indexOf("are off") >= 0)
        verify(!findChild(p, "androidChange").enabled)
        compare(findChild(findChild(nav, "row-android"), "rowValue").text, "Off")
        tryCompare(AndroidService, "busy", "", 2000)
        tapSwitch(p, "androidEnabled")
        tryCompare(AndroidService, "enabled", true, 2000)
        compare(row.subtitle, "Ready")
        tryCompare(AndroidService, "busy", "", 2000)
    }

    // Google Play stays a download the user asks for; going back to the bundled system needs none.
    function test_androidAddGooglePlayAndGoBack() {
        AndroidService.mockReset("stopped", "vanilla")
        AndroidService.mockSetBundled(true)
        start()
        const p = open("android")
        mouseClick(findChild(p, "androidChange"))
        const sheet = findChild(p, "androidSetupSheet")
        tryVerify(() => sheet.presented)
        tryVerify(() => sheet.position < sheet.largeY + 1, 3000)
        verify(findChild(sheet, "variant-gapps").checkmark)           // what the button was about
        verify(findChild(sheet, "variant-gapps").subtitle.indexOf("download") >= 0)
        verify(findChild(sheet, "variant-vanilla").subtitle.indexOf("no download") >= 0)
        mouseClick(findChild(sheet, "androidSetupStart"))
        tryVerify(() => !sheet.presented)
        tryCompare(AndroidService, "state", "installing", 2000)
        verify(AndroidService.progressMessage.indexOf("Downloading") >= 0)
        tryCompare(AndroidService, "state", "stopped", 6000)
        compare(AndroidService.variant, "gapps")
        tryCompare(AndroidService, "busy", "", 2000)
        compare(findChild(p, "androidChange").text, "Change Android System…")
        verify(findChild(p, "androidSystemHint").text.indexOf("needs no download") >= 0)
        verify(findChild(p, "androidApp-org.fdroid.fdroid") !== null)  // the apps are kept
        // Back to the system that came with the phone.
        wait(300)
        mouseClick(findChild(p, "androidChange"))
        tryVerify(() => sheet.presented)
        tryVerify(() => sheet.position < sheet.largeY + 1, 3000)
        verify(findChild(sheet, "variant-vanilla").checkmark)
        mouseClick(findChild(sheet, "androidSetupStart"))
        tryCompare(AndroidService, "state", "installing", 2000)
        tryCompare(AndroidService, "progressMessage", "Preparing Android…", 2000)
        tryCompare(AndroidService, "state", "stopped", 3000)
        compare(AndroidService.variant, "vanilla")
    }

    // Setting up again (a repair) asks first, runs from the phone's own system and keeps the apps.
    function test_androidSetUpAgain() {
        AndroidService.mockReset("stopped", "vanilla")
        AndroidService.mockSetBundled(true)
        start()
        const p = open("android")
        const n = AndroidService.apps.length
        mouseClick(findChild(p, "androidReset"))
        const sheet = findChild(p, "androidResetSheet")
        tryVerify(() => sheet.presented)
        verify(sheet.message.indexOf("Nothing is downloaded") >= 0)
        wait(400)
        mouseClick(findChild(sheet, "action0"))
        tryCompare(AndroidService, "state", "installing", 2000)
        tryVerify(() => findChild(p, "androidProgress").visible, 2000)
        tryCompare(AndroidService, "state", "stopped", 3000)
        compare(AndroidService.variant, "vanilla")
        compare(AndroidService.apps.length, n)
    }

    function test_androidSetupWithVariantChoiceAndProgress() {
        start()
        const p = open("android")
        verify(!findChild(p, "androidUnavailable").visible)
        const setup = findChild(p, "androidSetup")
        verify(setup.visible)
        mouseClick(setup)
        const sheet = findChild(p, "androidSetupSheet")
        tryVerify(() => sheet.presented)
        tryVerify(() => sheet.position < sheet.largeY + 1, 3000)
        verify(findChild(sheet, "variant-vanilla").checkmark)          // the default
        // The choice says what may not work, whichever is picked.
        verify(findChild(sheet, "variantWarning").text.indexOf("Banking") >= 0)
        verify(findChild(sheet, "variantWarning").text.indexOf("DRM") >= 0)
        mouseClick(findChild(sheet, "variant-gapps"))
        verify(findChild(sheet, "variant-gapps").checkmark)
        verify(!findChild(sheet, "variant-vanilla").checkmark)
        mouseClick(findChild(sheet, "androidSetupStart"))
        tryVerify(() => !sheet.presented)
        tryCompare(AndroidService, "state", "installing", 2000)
        const bar = findChild(p, "androidProgress")
        tryVerify(() => bar.visible && AndroidService.progress > 0, 2000)
        verify(AndroidService.progressMessage !== "")
        tryCompare(AndroidService, "state", "stopped", 6000)
        compare(AndroidService.variant, "gapps")
        tryVerify(() => findChild(p, "androidEnabled").visible)
        compare(findChild(findChild(p, "androidVariant"), "rowValue").text, "With Google Play")
        wait(100)
        compare(findChild(findChild(nav, "row-android"), "rowValue").text, "On")
    }

    // A setup that fails says why and offers to try again; nothing is left blank.
    function test_androidSetupFailureShowsWhyAndRetries() {
        start()
        const p = open("android")
        verify(!findChild(p, "androidSetupFailed").visible)
        AndroidService.mockFailSetup("Could not reach the Android download server. Check the internet connection.")
        mouseClick(findChild(p, "androidSetup"))
        const sheet = findChild(p, "androidSetupSheet")
        tryVerify(() => sheet.presented)
        tryVerify(() => sheet.position < sheet.largeY + 1, 3000)
        mouseClick(findChild(sheet, "androidSetupStart"))
        tryCompare(AndroidService, "state", "installing", 2000)
        tryCompare(AndroidService, "state", "error", 4000)
        // The alert with the reason, then the page keeps saying it.
        const alert = findChild(p, "androidFailure")
        tryVerify(() => alert.presented, 2000)
        compare(alert.title, "Couldn’t Set Up Android Apps")
        verify(alert.message.indexOf("download server") >= 0)
        alert.dismiss()
        const failed = findChild(p, "androidSetupFailed")
        tryVerify(() => failed.visible)
        verify(failed.subtitle.indexOf("download server") >= 0)
        verify(!findChild(p, "androidSetup").visible)
        verify(!findChild(p, "androidEnabled").visible)
        // Try Again opens the same sheet; this time it works.
        tryVerify(() => !alert.presented, 3000)
        wait(300)
        mouseClick(findChild(p, "androidSetupRetry"))
        tryVerify(() => sheet.presented)
        tryVerify(() => sheet.position < sheet.largeY + 1, 3000)
        mouseClick(findChild(sheet, "androidSetupStart"))
        tryCompare(AndroidService, "state", "installing", 2000)
        verify(!failed.visible)
        tryCompare(AndroidService, "state", "stopped", 6000)
        tryVerify(() => findChild(p, "androidApp-org.fdroid.fdroid") !== null)
    }

    function test_androidStartStopAndRemoveAnApp() {
        AndroidService.mockReset("stopped", "vanilla")
        start()
        const p = open("android")
        const app = findChild(p, "androidApp-org.fdroid.fdroid")
        verify(app && app.visible)
        verify(findChild(p, "androidApp-net.example.transit"))
        verify(!findChild(p, "androidNoApps").visible)
        // Android starts when one of its apps is opened (the shell does that); here it is started
        // from outside. While it runs the page offers stopping it and keeps the system as it is.
        const stop = findChild(p, "androidStop")
        verify(!stop.visible)
        AndroidService.start()
        tryCompare(AndroidService, "state", "running", 2000)
        tryCompare(AndroidService, "busy", "", 2000)
        compare(findChild(p, "androidEnabled").subtitle, "Running")
        verify(stop.visible)
        verify(!findChild(p, "androidChange").enabled)
        verify(!findChild(p, "androidReset").enabled)
        compare(findChild(p, "androidSystemHint").text, "Stop Android to change its system.")
        wait(100)
        compare(findChild(findChild(nav, "row-android"), "rowValue").text, "On")
        mouseClick(app)
        const sheet = findChild(p, "androidRemoveSheet")
        tryVerify(() => sheet.presented)
        compare(sheet.title, "Remove “F-Droid”?")
        wait(400)
        mouseClick(findChild(sheet, "action0"))
        tryVerify(() => AndroidService.apps.every((a) => a.package !== "org.fdroid.fdroid"), 3000)
        compare(AndroidService.apps.length, 2)
        tryVerify(() => !sheet.visible, 3000)             // the sheet is gone before the next tap
        mouseClick(stop)
        tryCompare(AndroidService, "state", "stopped", 2000)
        verify(!stop.visible)
        verify(sw(p, "androidEnabled").checked)                        // stopped, still on
        tryCompare(AndroidService, "busy", "", 2000)
        // Turning Android apps off while it runs stops it.
        AndroidService.start()
        tryCompare(AndroidService, "state", "running", 2000)
        tryCompare(AndroidService, "busy", "", 2000)
        tapSwitch(p, "androidEnabled")
        tryCompare(AndroidService, "state", "stopped", 2000)
        compare(AndroidService.enabled, false)
    }

    function test_androidDeepLinkAndSearch() {
        start()
        root().query = "android"
        wait(50)
        verify(findChild(nav, "result-Android Apps"))
        root().query = ""
        DeepLink.request("tessera-settings://android")
        tryCompare(nav.currentPage, "objectName", "androidPage", 3000)
    }
}
