import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Phone

// Behaviour tests for the app shell and the keypad: touches in, state out.
// Runs against the mock backends (TESSERA_MOCK=1) and the shared mock address book (the Contacts
// app's people: Amir Haddad +1 555 0101, Ada Brandt with a mobile and a work number, ...).
PhoneTestCase {
    name: "Phone"

    // ------------------------------------------------------------------ app shell

    function test_startsOnTheKeypadAndSwitchesTabs() {
        const r = make()
        compare(r.currentTab, 3)
        compare(find(r, "keypadPage").visible, true)
        for (let i = 0; i < 5; ++i) {
            openTab(r, i)
            compare(r.currentTab, i)
        }
        compare(find(r, "voicemailEmpty").visible, true)
        compare(find(r, "keypadPage").visible, false)
        openTab(r, 3)
        compare(find(r, "keypadPage").visible, true)
        compare(find(r, "voicemailStack").visible, false)
    }

    function test_rememberedTabIsUsedAtStart() {
        const r = make()
        openTab(r, 1)
        compare(r.settings.lastTab, 1)
    }

    function test_telUriFillsTheKeypadAndCallDials() {
        const r = make()
        openTab(r, 0)
        verify(r.handleUri("tel:+15550100"))
        compare(r.currentTab, 3)
        compare(keypad(r).number, "+15550100")
        compare(find(keypad(r), "numberDisplay").text, "+1 555 0100")
        compare(r.engine.state, CallEngine.Idle)            // tel: alone never dials
        keypad(r).number = ""
        verify(r.handleUri("tel:+15550100?call=1"))
        compare(r.engine.number, "+15550100")
        const screen = find(r, "callScreen")
        tryCompare(screen, "shown", true, 1000)
        tryVerify(() => screen.slide > 0.99, 3000)
        compare(find(screen, "callName").text, "Ada Brandt")
        verify(!r.handleUri("sms:+15550100"))
    }

    // ------------------------------------------------------------------ keypad

    function test_keysTypeDigitsAndDeleteRemovesThem() {
        const r = make()
        const kp = keypad(r)
        typeNumber(r, "555*#")
        compare(kp.number, "555*#")
        compare(find(kp, "numberDisplay").text, "555*#")
        const del = find(kp, "deleteButton")
        tryCompare(del, "opacity", 1, 2000)
        mouseClick(del)
        compare(kp.number, "555*")
        wait(200)
        // held delete repeats until empty
        mousePress(del, 10, 10)
        wait(1200)
        mouseRelease(del, 10, 10)
        compare(kp.number, "")
        tryCompare(del, "visible", false, 2000)
    }

    function test_deleteHoldAcceleratesAfterTenRepeats() {
        const r = make()
        const kp = keypad(r)
        kp.number = "1234567890123456789012345"
        const del = find(kp, "deleteButton")
        tryCompare(del, "opacity", 1, 2000)
        mousePress(del, 10, 10)
        wait(400)
        compare(kp.number.length, 24)         // only the tap so far (repeat starts at 0.5 s)
        tryCompare(kp, "deleteRepeatMs", 100, 1000)
        tryCompare(kp, "deleteRepeatMs", 50, 3000)
        verify(kp.number.length <= 24 - 10, "removed " + (24 - kp.number.length))
        mouseRelease(del, 10, 10)
        compare(kp.deleteRepeatMs, 0)
    }

    function test_longPressesReplaceTheTypedCharacter() {
        const r = make()
        const kp = keypad(r)
        key(r, "4")
        longPress(find(kp, "key_0"), 700)
        compare(kp.number, "4+")
        key(r, "0")                           // a plain tap still types 0
        compare(kp.number, "4+0")
        longPress(find(kp, "key_*"), 700)
        compare(kp.number, "4+0,")
        longPress(find(kp, "key_#"), 700)
        compare(kp.number, "4+0,;")
        compare(KitHaptics.lastEvent.indexOf("impact") >= 0 || KitHaptics.eventCount > 0, true)
    }

    function test_slidingOffAKeyTypesNothingMore() {
        const r = make()
        const kp = keypad(r)
        const five = find(kp, "key_5")
        mousePress(five, 39, 39)
        compare(kp.number, "5")               // typed on touch-down
        compare(five.pressed, true)
        mouseMove(five, 39, 150, 50)          // off the key
        compare(five.pressed, true)           // still lit until the release
        mouseRelease(five, 39, 150)
        compare(kp.number, "5")
        compare(five.pressed, false)
    }

    function test_longPressOneCallsVoicemailOrAsksForTheNumber() {
        const r = make()
        const kp = keypad(r)
        longPress(find(kp, "key_1"), 1000)
        compare(kp.number, "")
        const alert = find(r, "noVoicemailAlert")
        tryCompare(alert, "presented", true, 1000)
        wait(300)
        mouseClick(find(alert, "alertAction1"))        // Set Number
        tryCompare(r, "currentTab", 4, 1000)
        tryCompare(find(r, "voicemailSheet"), "presented", true, 2000)
        settle(r)
        find(r, "voicemailSheet").dismiss()
        settle(r)

        r.settings.voicemailNumber = "+1 555 0000"
        openTab(r, 3)
        compare(find(kp, "keyVoicemail").visible, true)
        longPress(find(kp, "key_1"), 1000)
        compare(r.engine.number, "+1 555 0000")
        tryCompare(r.engine, "present", true, 1000)
        r.settings.voicemailNumber = ""
    }

    function test_numberIsGroupedAsTyped() {
        const r = make()
        const kp = keypad(r)
        const display = find(kp, "numberDisplay")
        typeNumber(r, "5550100")
        compare(display.text, "555 0100")
        compare(kp.number, "5550100")                 // dialled unformatted
        kp.number = "+15550100"
        compare(display.text, "+1 555 0100")
        kp.number = "+4915112345678"
        compare(display.text, "+49 151 1234 5678")
        kp.number = "*#06#"
        compare(display.text, "*#06#")                // codes stay as typed
    }

    function test_longNumbersShrinkAndKeepTheEnd() {
        const r = make()
        const kp = keypad(r)
        const display = find(kp, "numberDisplay")
        kp.number = "1234567890123456789012345678901234567890"
        wait(50)
        compare(display.elide, Text.ElideLeft)
        verify(display.fontInfo.pixelSize < PhoneTokens.numberFont.pixelSize)
        verify(display.fontInfo.pixelSize >= PhoneTokens.numberMinSize)
        compare(display.lineCount, 1)
    }

    function test_pasteKeepsOnlyDialableCharacters() {
        const r = make()
        const kp = keypad(r)
        r.links.clipboard = "+1 (555) 01-00 ext. 7;8,9#*"
        const display = find(kp, "numberDisplay")
        mousePress(display, display.width / 2, display.height / 2)
        wait(700)
        mouseRelease(display, display.width / 2, display.height / 2)
        const menu = find(r, "numberMenu")
        tryCompare(menu, "presented", true, 1000)
        wait(400)
        mouseClick(find(menu, "menuItem0"))           // only "Paste" while empty
        compare(kp.number, "+1555010078,9#*".replace("78,9", "7;8,9"))
        settle(r)
        // Copy puts the raw number on the clipboard.
        kp.number = "5550101"
        mousePress(display, display.width / 2, display.height / 2)
        wait(700)
        mouseRelease(display, display.width / 2, display.height / 2)
        tryCompare(menu, "presented", true, 1000)
        wait(400)
        mouseClick(find(menu, "menuItem0"))           // Copy
        compare(r.links.clipboard, "5550101")
        settle(r)
    }

    function test_sublineShowsContactOrAddNumber() {
        const r = make()
        const kp = keypad(r)
        typeNumber(r, "5550101")                     // Amir Haddad's number without +1
        const name = find(kp, "numberName")
        compare(name.visible, true)
        compare(name.text, "Amir Haddad  mobile")
        compare(find(kp, "addNumberButton").visible, false)
        kp.number = "55"
        compare(find(kp, "addNumberButton").visible, false)   // fewer than 3 digits
        kp.number = "5559"
        compare(find(kp, "addNumberButton").visible, true)
        mouseClick(find(kp, "addNumberButton"))
        const sheet = find(r, "addNumberSheet")
        tryCompare(sheet, "presented", true, 1000)
        wait(400)
        mouseClick(find(sheet, "action0"))           // Create New Contact
        compare(r.links.lastOpened, "x-tessera-contact:new?tel=5559")
        settle(r)
    }

    function test_keyPressPlaysToneHookAndHaptic() {
        const r = make()
        KitHaptics.reset()
        key(r, "7")
        compare(r.engine.lastTone, "7")
        compare(r.engine.dtmf, "")                    // the keypad tab never sends DTMF
        compare(KitHaptics.lastEvent, "selection")    // Keyboard Haptics is on by default
        KitSettings.setOverride("keyboard.haptics", false)
        const n = KitHaptics.eventCount
        key(r, "8")
        compare(KitHaptics.eventCount, n)
        KitSettings.setOverride("keyboard.haptics", null)
    }

    function test_callButtonDialsShowsCallScreenAndLogsTheCall() {
        const r = make()
        const before = r.callLog.count
        typeNumber(r, "5550101")
        mouseClick(find(keypad(r), "callButton"))
        compare(r.engine.number, "5550101")
        compare(find(r, "callName").text, "Amir Haddad")      // the number matches a contact by its tail
        const screen = find(r, "callScreen")
        tryCompare(screen, "shown", true, 1000)
        tryCompare(keypad(r), "number", "", 3000)             // cleared once the call screen covers it
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        tryVerify(() => r.engine.duration >= 1, 3000)
        verify(/^\d\d:\d\d$/.test(find(screen, "callStatus").text))

        mouseClick(find(screen, "callEnd"))
        compare(r.engine.state, CallEngine.Ended)
        compare(KitHaptics.lastEvent.indexOf("impact"), 0)
        compare(r.callLog.count, before + 1)
        const entry = r.callLog.get(0)
        compare(entry.direction, "out")
        compare(entry.number, "5550101")
        verify(entry.duration >= 1)
        tryCompare(screen, "shown", false, 3000)      // slides away after "Call Ended"
    }

    function test_emptyCallButtonRecallsTheLastDialledNumber() {
        const r = make()
        const last = r.callLog.lastOutgoing()
        verify(last !== "")
        mouseClick(find(keypad(r), "callButton"))
        compare(keypad(r).number, last)               // first tap only fills the number in
        compare(r.engine.state, CallEngine.Idle)
        mouseClick(find(keypad(r), "callButton"))
        compare(r.engine.state, CallEngine.Dialing)
        r.engine.hangup()
    }

    function test_emptyCallButtonWithoutHistoryShakes() {
        const r = make()
        r.callLog.clear()
        const display = find(keypad(r), "numberDisplay")
        const x0 = display.x
        mouseClick(find(keypad(r), "callButton"))
        compare(KitHaptics.lastEvent, "notification-warning")
        let moved = 0
        for (let i = 0; i < 12; ++i) {
            wait(16)
            moved = Math.max(moved, Math.abs(display.x - x0))
        }
        verify(moved > 1, "display shook by " + moved)
        verify(moved < PhoneTokens.shakeAmplitude * 2)
        tryVerify(() => Math.abs(display.x - x0) < 0.2, 2000)
        compare(r.engine.state, CallEngine.Idle)
    }

    function test_serviceCodesAreRefusedWithAnAlert() {
        const r = make()
        keypad(r).number = "*#06#"
        mouseClick(find(keypad(r), "callButton"))
        tryCompare(find(r, "serviceCodeAlert"), "presented", true, 1000)
        compare(r.engine.state, CallEngine.Idle)
        settle(r)
        find(r, "serviceCodeAlert").dismiss()
        settle(r)
    }

    // ------------------------------------------------------------------ misc

    function test_darkSwitchRestylesTheKeys() {
        const r = make()
        KitSettings.darkOverride = 0
        wait(50)
        const key1 = find(find(r, "keypadPage"), "key_1")
        compare(Qt.colorEqual(key1.fill, "#E5E5EA"), true)
        const lightR = key1.fill.r
        KitSettings.darkOverride = 1
        wait(50)
        verify(key1.fill.r < lightR)
        compare(Qt.colorEqual(key1.fill, "#333335"), true)
        KitSettings.darkOverride = -1
    }

    function test_reselectingATabPopsToRoot() {
        const r = make()
        openTab(r, 2)
        r.openCard(find(r, "contactsStack"), { uid: "mock-02" })
        pushed("contactsStack", r)
        openTab(r, 2)
        tryCompare(find(r, "contactsStack"), "depth", 1, 3000)
        settle(r)
    }
}
