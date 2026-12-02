import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Phone

// Behaviour tests for the call screen: layout, controls, ending and minimising.
// Runs against the mock backends (TESSERA_MOCK=1) and the shared mock address book (the Contacts
// app's people: Amir Haddad +1 555 0101, Ada Brandt with a mobile and a work number, ...).
PhoneTestCase {
    name: "PhoneCall"

    // ------------------------------------------------------------------ call screen

    function test_callScreenGridFollowsTheSpec() {
        const r = make()
        r.call("+1 555 0101")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        const names = ["callSpeaker", "callMute", "callKeypad", "callHold", "callEnd", "callMessage"]
        const centers = names.map(n => {
            const b = find(screen, n)
            verify(b, n)
            compare(b.width, 76)
            return b.mapToItem(screen, b.width / 2, b.height / 2)
        })
        const H = screen.height
        for (let i = 0; i < 6; ++i) {
            const col = i % 3, row = Math.floor(i / 3)
            fuzzyCompare(centers[i].x, screen.width / 2 + (col - 1) * 106, 0.5)
            fuzzyCompare(centers[i].y, H - KitTheme.safeBottom - 92 - (row === 0 ? 112 : 0), 0.5)
        }
        compare(find(screen, "callAvatar").visible, true)
        compare(find(screen, "callAvatar").size, 96)
        // captions, lower case, none under End
        compare(find(find(screen, "callHold"), "caption").text, "hold")
        compare(find(find(screen, "callEnd"), "caption"), null)
    }

    function test_callScreenClearsTheStatusBarAndAsksForLightContent() {
        const r = make()
        compare(r.callShown, false)
        r.call("+1 555 0101")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        compare(r.callShown, true)
        verify(find(screen, "callCollapse").y >= KitTheme.safeTop)
        compare(find(screen, "callCollapse").Accessible.name, "Minimise call")
    }

    function test_callControlsMuteSpeakerHoldAndDtmf() {
        const r = make()
        r.call("+1 555 0101")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        compare(KitHaptics.lastEvent, "notification-success")   // connected

        mouseClick(find(screen, "callMute"))
        compare(r.engine.muted, true)
        compare(find(screen, "callMute").active, true)
        mouseClick(find(screen, "callMute"))
        compare(r.engine.muted, false)
        mouseClick(find(screen, "callSpeaker"))
        compare(r.engine.speaker, true)
        mouseClick(find(screen, "callHold"))
        compare(r.engine.state, CallEngine.Held)
        compare(find(screen, "callStatus").text, "on hold")
        mouseClick(find(screen, "callHold"))
        compare(r.engine.state, CallEngine.Active)

        // the in-call keypad sends DTMF and shows it instead of the status
        mouseClick(find(screen, "callKeypad"))
        compare(screen.showKeypad, true)
        wait(300)
        const pad = find(screen, "dtmfPad")
        mouseClick(find(pad, "key_4"))
        mouseClick(find(pad, "key_2"))
        mouseClick(find(pad, "key_#"))
        compare(r.engine.dtmf, "42#")
        compare(find(screen, "dtmfDisplay").text, "42#")
        tryVerify(() => find(screen, "callStatus").opacity < 0.05, 1000)
        compare(find(screen, "callAvatar").opacity < 1, true)
        mouseClick(find(screen, "hideKeypad"))
        compare(screen.showKeypad, false)
        r.engine.hangup()
    }

    function test_holdIsDisabledWithoutModemSupport() {
        const r = make()
        r.engine.simulateHoldSupport(false)
        r.call("+1 555 0101")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        const hold = find(find(r, "callScreen"), "callHold")
        compare(hold.enabled, false)
        compare(hold.opacity, 0.35)
        mouseClick(hold)
        compare(r.engine.state, CallEngine.Active)
        r.engine.simulateHoldSupport(true)
        compare(hold.enabled, true)
        r.engine.hangup()
    }

    function test_messageButtonOpensMessagesAndKeepsTheCall() {
        const r = make()
        r.call("+1 555 0101")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        mouseClick(find(screen, "callMessage"))
        compare(r.links.lastOpened, "sms:+15550101")
        compare(r.engine.state, CallEngine.Active)
        r.engine.hangup()
    }

    function test_callEndedStaysUpForAMoment() {
        const r = make()
        r.call("+1 555 0101")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        mouseClick(find(screen, "callEnd"))
        compare(find(screen, "callStatus").text, "Call Ended")
        compare(find(screen, "callMute").enabled, false)       // all buttons disabled
        compare(find(screen, "callMessage").enabled, false)
        wait(1000)
        compare(screen.shown, true)
        compare(find(screen, "callStatus").text, "Call Ended")
        tryCompare(screen, "shown", false, 2000)
    }

    function test_collapseShowsTheReturnBanner() {
        const r = make()
        r.call("+1 555 0101")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        mouseClick(find(screen, "callCollapse"))
        tryCompare(screen, "shown", false, 1000)
        const banner = find(r, "returnBanner")
        tryCompare(banner, "height", PhoneTokens.returnBanner, 1000)
        compare(r.engine.state, CallEngine.Active)            // the call goes on
        mouseClick(banner)
        tryCompare(screen, "shown", true, 1000)
        compare(banner.visible, false)
        r.engine.hangup()
    }

    function test_shellDrawsTheCallUi() {
        const r = make()
        r.engine.shellCallUi = true
        typeNumber(r, "5550101")
        mouseClick(find(keypad(r), "callButton"))
        compare(r.engine.state, CallEngine.Dialing)
        const screen = find(r, "callScreen")
        compare(screen.shown, false)
        compare(screen.visible, false)
        tryCompare(keypad(r), "number", "", 2000)
        compare(find(r, "returnBanner").visible, false)
        r.engine.hangup()
        r.engine.shellCallUi = false
    }

    function test_callStartedElsewhereIsShownAndLogged() {
        const r = make()
        const before = r.callLog.count
        r.engine.simulateRemoteCall("+1 555 0101", true)   // the shell answered it
        const screen = find(r, "callScreen")
        tryCompare(screen, "shown", true, 1000)
        compare(find(screen, "callName").text, "Amir Haddad")   // resolved from the contacts
        r.engine.simulateRemoteHangup()
        compare(r.callLog.count, before + 1)
        compare(r.callLog.get(0).direction, "in")
        compare(r.callLog.get(0).name, "Amir Haddad")
        tryCompare(screen, "shown", false, 3000)
    }

    function test_unansweredIncomingCallBecomesMissedAndStaysOffTheCallScreen() {
        const r = make()
        const before = r.callLog.missedCount
        const badge = find(r, "tabBadge1").count
        r.engine.simulateIncomingRing("+1 555 0148")   // the shell shows this one, not us
        compare(r.engine.state, CallEngine.Ringing)
        compare(r.engine.present, false)
        compare(find(r, "callScreen").shown, false)
        r.engine.simulateRemoteHangup()                // nobody answered
        compare(r.callLog.missedCount, before + 1)
        compare(r.callLog.get(0).direction, "missed")
        compare(find(r, "tabBadge1").count, badge + 1)
    }

    function test_unavailablePhoneShowsAReasonInsteadOfCalling() {
        const r = make()
        compare(r.engine.available, true)
        verify(!r.call("*#06#"))                               // service codes are not voice calls
        compare(r.engine.failure !== "", true)
        compare(find(find(r, "callScreen"), "callStatus").text, r.engine.failure)
        tryCompare(r.engine, "state", CallEngine.Idle, 4000)
    }
}
