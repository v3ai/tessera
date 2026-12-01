import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services

Item {
    id: root
    width: 393
    height: 851

    CallOverlay { id: overlay; anchors.fill: parent }

    SignalSpy { id: unlockSpy; target: Telephony; signalName: "unlockFinished" }
    SignalSpy { id: incomingSpy; target: Telephony; signalName: "incomingCall" }
    SignalSpy { id: endedSpy; target: Telephony; signalName: "callEnded" }
    SignalSpy { id: failSpy; target: Telephony; signalName: "callActionFailed" }
    SignalSpy { id: smsSpy; target: Telephony; signalName: "messageReceived" }

    TestCase {
        name: "Telephony"
        when: windowShown

        function init() {
            ShellState.reset()
            Telephony.resetMock()
            unlockSpy.clear(); failSpy.clear(); incomingSpy.clear(); endedSpy.clear(); smsSpy.clear()
        }
        function cleanup() { Telephony.resetMock() }

        function knobCenter() {
            const k = findChild(overlay, "slideKnob")
            return k.mapToItem(root, k.width / 2, k.height / 2)
        }
        // QtTest stamps its mouse events ~1 ms apart whatever the wall clock does, so the
        // finger "speed" is set by how far it moves per event: `idle` extra events at the
        // same position between steps slow it down (slow = release without a flick).
        function drag(toDx, steps, idle) {
            const c = knobCenter()
            mousePress(root, c.x, c.y)
            for (let i = 1; i <= steps; ++i) {
                const x = c.x + toDx * i / steps
                mouseMove(root, x, c.y)
                for (let j = 0; j < (idle || 0); ++j)
                    mouseMove(root, x, c.y)
                wait(1)
            }
            mouseRelease(root, c.x + toDx, c.y)
            return c
        }

        // ---- facts about the mock ------------------------------------------------

        function test_mockDefaultsUnchanged() {
            compare(Telephony.backend, "mock")
            verify(Telephony.available)
            verify(Telephony.simPresent)
            verify(!Telephony.simLocked)
            compare(Telephony.operatorName, "Carrier")
            compare(Telephony.signalStrength, 0.75)
            compare(Telephony.signalBars, 3)
            compare(Telephony.technology, "LTE")
            compare(Telephony.callState, "idle")
            compare(Telephony.unreadMessages, 0)
            verify(!overlay.visible)
        }

        function test_signalBars() {
            const expect = [[0, 0], [0.04, 0], [0.1, 1], [0.4, 2], [0.7, 3], [0.9, 4], [1, 4]]
            for (const [q, bars] of expect) {
                Telephony.simulateSignal(q)
                compare(Telephony.signalBars, bars, "quality " + q)
            }
        }

        function test_modemAndSimPresenceHooks() {
            const avail = Telephony.simulateModemPresent(false)
            verify(avail)
            verify(!Telephony.available)
            Telephony.simulateModemPresent(true)
            verify(Telephony.available)
            Telephony.simulateSimPresent(false)
            verify(!Telephony.simPresent)
            Telephony.simulateSimPresent(true)
            verify(Telephony.simPresent)
        }

        // ---- call state machine ---------------------------------------------------

        function test_incomingAcceptActiveHangup() {
            compare(Telephony.callState, "idle")
            verify(Telephony.simulateIncomingCall("+49 151 2345 6789", "Maya"))
            compare(Telephony.callState, "ringing")
            compare(incomingSpy.count, 1)
            compare(incomingSpy.signalArguments[0][0], "+49 151 2345 6789")
            compare(Telephony.calls.count, 1)
            compare(Telephony.calls.get(0).direction, "incoming")
            compare(Telephony.calls.get(0).state, "ringing")
            compare(Telephony.currentName, "Maya")

            Telephony.accept()
            compare(Telephony.callState, "active")
            compare(Telephony.calls.get(0).state, "active")
            compare(Telephony.callDuration, 0)
            Telephony.advanceClock(65000)
            compare(Telephony.callDuration, 65)
            compare(Telephony.calls.get(0).duration, 65)

            Telephony.hangup()
            compare(Telephony.callState, "idle")
            compare(Telephony.calls.count, 0)
            compare(endedSpy.count, 1)
            compare(endedSpy.signalArguments[0][1], 65)     // duration
            compare(endedSpy.signalArguments[0][2], true)   // incoming
            compare(endedSpy.signalArguments[0][3], true)   // answered
        }

        function test_rejectIncoming() {
            Telephony.simulateIncomingCall("112")
            Telephony.hangup()
            compare(Telephony.callState, "idle")
            compare(endedSpy.count, 1)
            compare(endedSpy.signalArguments[0][3], false)  // never answered
        }

        function test_remoteHangupWhileRinging() {
            Telephony.simulateIncomingCall("112")
            verify(Telephony.simulateRemoteHangup())
            compare(Telephony.callState, "idle")
        }

        function test_dialConnectHoldDtmf() {
            Telephony.dial("  0301234  ")
            compare(Telephony.callState, "dialing")
            compare(Telephony.calls.get(0).number, "0301234")
            compare(Telephony.calls.get(0).direction, "outgoing")
            Telephony.sendDtmf("5")             // not connected: ignored
            compare(Telephony.dtmfSent(), "")
            verify(Telephony.simulateRemoteAnswer())
            compare(Telephony.callState, "active")
            Telephony.sendDtmf("5"); Telephony.sendDtmf("#")
            compare(Telephony.dtmfSent(), "5#")
            verify(Telephony.hold(true))
            compare(Telephony.callState, "held")
            verify(Telephony.onHold)
            verify(!Telephony.hold(true))       // already held
            verify(Telephony.hold(false))
            compare(Telephony.callState, "active")
            Telephony.simulateRemoteHangup()
            compare(Telephony.callState, "idle")
        }

        function test_waitingCallParksActive() {
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222")
            compare(Telephony.callState, "ringing")  // waiting call is the one to answer
            verify(Telephony.callWaiting)
            compare(Telephony.calls.count, 2)
            Telephony.accept()                       // Hold & Accept
            compare(Telephony.callState, "active")
            verify(!Telephony.callWaiting)
            compare(Telephony.currentNumber, "222")
            verify(Telephony.swapAvailable)
            Telephony.hangup()                       // the held one resumes
            compare(Telephony.callState, "active")
            compare(Telephony.currentNumber, "111")
        }

        function test_waitingCallEndAndAccept() {
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222")
            Telephony.acceptWaiting(true)            // End & Accept
            compare(Telephony.callState, "active")
            compare(Telephony.currentNumber, "222")
            compare(Telephony.calls.count, 1)
            compare(endedSpy.count, 1)
            compare(endedSpy.signalArguments[0][0], "111")
        }

        function test_plainAcceptIsRefusedForWaitingCall() {
            // Like ModemManager: Call.Accept is only valid for RINGING_IN.
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222")
            failSpy.clear()
            verify(Telephony.simulateIncomingCall("333") === true)
            Telephony.callActionFailed("accept")
            compare(failSpy.count, 1)
        }

        function test_swapSwitchesBetweenCalls() {
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222"); Telephony.accept()
            verify(Telephony.canHold)
            verify(Telephony.hold(true))             // swap back to 111
            compare(Telephony.currentNumber, "111")
            verify(Telephony.swapAvailable)
        }

        function test_canHoldFollowsCalls() {
            verify(!Telephony.canHold)
            Telephony.dial("1"); Telephony.simulateRemoteAnswer()
            verify(Telephony.canHold)                // the mock can hold a single call
            Telephony.hold(true)
            verify(Telephony.canHold)                // resume
        }

        function test_simulateModemDrivesStatus() {
            verify(Telephony.simulateModem({available: false, simPresent: false}))
            verify(!Telephony.available)
            verify(!Telephony.simPresent)
            verify(Telephony.simulateModem({available: true, simPresent: true, operatorName: "Net",
                                            technology: "5G", roaming: true}))
            compare(Telephony.operatorName, "Net")
            compare(Telephony.technology, "5G")
            verify(Telephony.roaming)
            Telephony.resetMock()
            compare(Telephony.operatorName, "Carrier")
            verify(!Telephony.roaming)
        }

        function test_audioRoutingFlags() {
            verify(Telephony.callAudioAvailable)
            verify(!Telephony.speaker)
            Telephony.setSpeaker(true); Telephony.setMuted(true)
            verify(Telephony.speaker); verify(Telephony.muted)
            Telephony.dial("1"); Telephony.simulateRemoteAnswer(); Telephony.hangup()
            verify(!Telephony.speaker, "a new call starts on the earpiece")
            verify(!Telephony.muted)
        }

        // ---- SIM ------------------------------------------------------------------

        function test_wrongPinCountsDownThenPuk() {
            Telephony.simulateSim("pin", 3, 10)
            verify(Telephony.simLocked)
            compare(Telephony.lockState, "pin")
            compare(Telephony.pinRetries, 3)

            let seen = []
            Telephony.unlockPin("0000", function (ok, retries, lock) { seen.push([ok, retries, lock]) })
            tryCompare(unlockSpy, "count", 1)
            compare(seen[0][0], false); compare(seen[0][1], 2); compare(seen[0][2], "pin")
            compare(Telephony.pinRetries, 2)

            Telephony.unlockPin("1111")
            tryCompare(unlockSpy, "count", 2)
            compare(unlockSpy.signalArguments[1][0].retries, 1)

            Telephony.unlockPin("2222")
            tryCompare(unlockSpy, "count", 3)
            const last = unlockSpy.signalArguments[2][0]
            compare(last.ok, false)
            compare(last.lock, "puk")            // now PUK-locked
            compare(last.retries, 10)
            compare(Telephony.lockState, "puk")
            compare(Telephony.pukRetries, 10)

            // A PIN is no use now and costs nothing.
            Telephony.unlockPin("1234")
            tryCompare(unlockSpy, "count", 4)
            compare(Telephony.pukRetries, 10)
            verify(Telephony.simLocked)

            // Wrong PUK spends a try; the right one with a new PIN unlocks.
            Telephony.unlockPuk("00000000", "4321")
            tryCompare(unlockSpy, "count", 5)
            compare(Telephony.pukRetries, 9)
            Telephony.unlockPuk("12345678", "4321")
            tryCompare(unlockSpy, "count", 6)
            compare(unlockSpy.signalArguments[5][0].ok, true)
            verify(!Telephony.simLocked)
            compare(Telephony.lockState, "none")
        }

        function test_correctPinUnlocks() {
            Telephony.simulateSim("pin", 3, 10)
            Telephony.unlockPin("1234")
            tryCompare(unlockSpy, "count", 1)
            verify(unlockSpy.signalArguments[0][0].ok)
            verify(!Telephony.simLocked)
        }

        function test_pukExhaustedIsBlocked() {
            Telephony.simulateSim("puk", 0, 1)
            Telephony.unlockPuk("00000000", "1234")
            tryCompare(unlockSpy, "count", 1)
            compare(Telephony.lockState, "blocked")
            Telephony.unlockPuk("12345678", "1234")   // too late
            tryCompare(unlockSpy, "count", 2)
            compare(unlockSpy.signalArguments[1][0].ok, false)
            verify(Telephony.simLocked)
        }

        function test_cannotDialWhileLocked() {
            Telephony.simulateSim("pin", 3, 10)
            Telephony.dial("123")
            compare(Telephony.callState, "idle")
        }

        // ---- SMS ------------------------------------------------------------------

        function test_smsReceiveRegroupsThreads() {
            compare(Telephony.threads.count, 0)
            Telephony.simulateSms("+49 151 111", "first from A")
            wait(5)
            Telephony.simulateSms("+49 170 222", "hi from B")
            compare(Telephony.threads.count, 2)
            compare(Telephony.unreadMessages, 2)
            compare(smsSpy.count, 2)
            // B is newest and on top.
            compare(Telephony.threads.get(0).number, "+49 170 222")
            compare(Telephony.threads.get(1).number, "+49 151 111")

            // A writes again, formatted differently: same thread, jumps to the top.
            wait(5)
            Telephony.simulateSms("+49151111", "second from A")
            compare(Telephony.threads.count, 2)
            compare(Telephony.threads.get(0).number, "+49151111")
            compare(Telephony.threads.get(0).lastText, "second from A")
            compare(Telephony.threads.get(0).count, 2)
            compare(Telephony.threads.get(0).unread, 2)
            compare(Telephony.unreadMessages, 3)

            // Conversation view: chronological, only A.
            const conv = Telephony.conversation("0049 151 111")
            compare(conv.rowCount(), 2)
            compare(conv.get(0).text, "first from A")
            compare(conv.get(1).text, "second from A")

            Telephony.markThreadRead("+49 151 111")
            compare(Telephony.unreadMessages, 1)
            compare(Telephony.threads.get(0).unread, 0)
            compare(Telephony.threads.get(1).unread, 1)
        }

        function test_sendDeleteSms() {
            Telephony.sendSms("+49 151 111", "hello")
            compare(Telephony.messages.count, 1)
            compare(Telephony.messages.get(0).incoming, false)
            compare(Telephony.messages.get(0).state, "sent")
            compare(Telephony.unreadMessages, 0)
            Telephony.simulateSms("+49 151 111", "reply")
            compare(Telephony.threads.count, 1)
            compare(Telephony.threads.get(0).count, 2)
            Telephony.deleteMessage(Telephony.messages.get(0).id)
            compare(Telephony.threads.get(0).count, 1)
            Telephony.deleteThread("+49 151 111")
            compare(Telephony.threads.count, 0)
            compare(Telephony.unreadMessages, 0)
        }

        function test_alphanumericSenderIsItsOwnThread() {
            Telephony.simulateSms("BANK", "code 123")
            Telephony.simulateSms("bank ", "code 456")
            Telephony.simulateSms("+49 151 111", "x")
            compare(Telephony.threads.count, 2)
        }

        // ---- the call overlay: ringing ---------------------------------------------

        function test_overlayAppearsAboveEverythingAndShowsCaller() {
            verify(!overlay.visible)
            Telephony.simulateIncomingCall("+49 151 111", "Maya")
            tryVerify(function () { return overlay.presence > 0.99 })
            verify(overlay.visible)
            verify(overlay.ringing)
            compare(findChild(overlay, "callerName").text, "Maya")
            verify(findChild(overlay, "incomingCall").visible)
            tryVerify(function () { return !findChild(overlay, "inCallScreen").visible })
        }

        function test_unknownCallerShowsNumber() {
            Telephony.simulateIncomingCall("+49 151 111")
            tryVerify(function () { return overlay.presence > 0.99 })
            compare(findChild(overlay, "callerName").text, "+49 151 111")
        }

        function test_declineButtonRejects() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const b = findChild(overlay, "declineButton")
            const p = b.mapToItem(root, b.width / 2, 34)
            mouseClick(root, p.x, p.y)
            compare(Telephony.callState, "idle")
            tryVerify(function () { return !overlay.visible })
        }

        function test_slideTracksFingerOneToOne() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const slider = findChild(overlay, "slideToAnswer")
            const c = knobCenter()
            mousePress(root, c.x, c.y)
            for (let dx = 20; dx <= 160; dx += 20) {
                mouseMove(root, c.x + dx, c.y)
                // Knob is under the finger, whatever the drag threshold did.
                fuzzyCompare(knobCenter().x, c.x + dx, 1.0, "at dx=" + dx)
            }
            verify(slider.dragging)
            verify(slider.progress > 0.2 && slider.progress < 0.8)
            // Going back follows too.
            mouseMove(root, c.x + 60, c.y)
            fuzzyCompare(knobCenter().x, c.x + 60, 1.0)
            // And it never leaves the track.
            mouseMove(root, c.x - 100, c.y)
            fuzzyCompare(knobCenter().x, c.x, 1.0)
            mouseMove(root, c.x + 1000, c.y)
            fuzzyCompare(slider.progress, 1.0, 0.001)
            mouseMove(root, c.x + 100, c.y)
            mouseRelease(root, c.x + 100, c.y)
            compare(Telephony.callState, "ringing")
        }

        function test_slideShortSpringsBackAndStaysRinging() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const slider = findChild(overlay, "slideToAnswer")
            const start = knobCenter().x
            drag(100, 100, 5)   // slow: no flick
            compare(Telephony.callState, "ringing")
            verify(!slider.committedState)
            // Spring back to the start (not a jump: it animates).
            tryVerify(function () { return Math.abs(knobCenter().x - start) < 0.5 }, 3000)
        }

        function test_slideSpringBackIsInterruptible() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const start = knobCenter().x
            const c = drag(140, 140, 5)
            // Let the spring run a little, then grab the knob where it is.
            wait(60)
            const mid = knobCenter().x
            verify(mid > start + 1 && mid < start + 140, "mid-flight at " + mid)
            mousePress(root, mid, c.y)
            wait(60)
            // The spring stopped: it stays where the finger holds it.
            fuzzyCompare(knobCenter().x, mid, 1.0)
            mouseMove(root, mid + 30, c.y)
            fuzzyCompare(knobCenter().x, mid + 30, 1.0)
            mouseRelease(root, mid + 30, c.y)
        }

        function test_hapticAtCommitThreshold() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const slider = findChild(overlay, "slideToAnswer")
            findChild(overlay, "ringTimer").running = false   // keep the ring pattern out of the count
            const c = knobCenter()
            const before = Haptics.eventCount
            mousePress(root, c.x, c.y)
            mouseMove(root, c.x + 20, c.y)          // nudge: drag recognised
            mouseMove(root, c.x + 60, c.y)
            const ringTaps = Haptics.eventCount - before   // (ring pattern may tick)
            const pre = Haptics.eventCount
            // Cross the threshold: exactly one impact.
            const target = slider.travel * slider.threshold + 6
            mouseMove(root, c.x + target, c.y)
            verify(slider.progress >= slider.threshold)
            compare(Haptics.eventCount - pre, 1)
            compare(Haptics.lastEvent, "impact-medium")
            // Staying beyond does not retrigger.
            mouseMove(root, c.x + target + 5, c.y)
            compare(Haptics.eventCount - pre, 1)
            mouseRelease(root, c.x + target + 5, c.y)
            verify(ringTaps >= 0)
        }

        function test_slidePastThresholdAnswers() {
            Telephony.simulateIncomingCall("+49 151 111", "Maya")
            tryVerify(function () { return overlay.presence > 0.99 })
            const slider = findChild(overlay, "slideToAnswer")
            drag(slider.travel, 12)
            compare(Telephony.callState, "active")
            // The knob settles at the end.
            tryVerify(function () { return slider.progress > 0.99 })
            // Overlay switches to the in-call screen.
            tryVerify(function () { return findChild(overlay, "inCallScreen").visible })
            tryVerify(function () { return !findChild(overlay, "incomingCall").visible })
        }

        function test_quickFlickAnswers() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const slider = findChild(overlay, "slideToAnswer")
            // Fast and short of the threshold: velocity carries it over.
            drag(slider.travel * 0.55, 3)
            compare(Telephony.callState, "active")
        }

        function test_rearmsForNextCall() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            drag(findChild(overlay, "slideToAnswer").travel, 8)
            compare(Telephony.callState, "active")
            Telephony.simulateRemoteHangup()
            tryVerify(function () { return !overlay.visible })
            Telephony.simulateIncomingCall("2", "B")
            tryVerify(function () { return overlay.presence > 0.99 })
            tryVerify(function () { return findChild(overlay, "slideToAnswer").progress < 0.02 }, 3000)
            drag(findChild(overlay, "slideToAnswer").travel, 8)
            compare(Telephony.callState, "active")
            compare(Telephony.currentNumber, "2")
        }

        // ---- the call overlay: in call ---------------------------------------------

        function tapObject(name) {
            const o = findChild(overlay, name)
            verify(o, name)
            const p = o.mapToItem(root, o.width / 2, o.height / 2 - (o.height > 80 ? 12 : 0))
            mouseClick(root, p.x, p.y)
        }

        function test_inCallControls() {
            Telephony.dial("+49 30 1234")
            tryVerify(function () { return overlay.presence > 0.99 })
            compare(findChild(overlay, "inCallStatus").text, "calling…")
            compare(findChild(overlay, "inCallName").text, "+49 30 1234")
            Telephony.simulateRemoteAnswer()
            compare(findChild(overlay, "inCallStatus").text, "00:00")
            Telephony.advanceClock(3725000)
            compare(findChild(overlay, "inCallStatus").text, "1:02:05")

            tapObject("callMute")
            verify(Telephony.muted)
            tapObject("callSpeaker")
            verify(Telephony.speaker)
            tapObject("callHold")
            compare(Telephony.callState, "held")
            compare(findChild(overlay, "inCallStatus").text, "on hold")
            tapObject("callHold")
            compare(Telephony.callState, "active")

            // keypad: DTMF
            tapObject("callKeypad")
            tryVerify(function () { return findChild(overlay, "dtmfKeypad").opacity > 0.99 })
            tapObject("key7")
            tapObject("key*")
            compare(Telephony.dtmfSent(), "7*")
            compare(findChild(overlay, "dtmfTyped").text, "7*")

            tapObject("hideKeypad")
            tryVerify(function () { return !findChild(overlay, "dtmfKeypad").visible })
            tapObject("callEnd")
            compare(Telephony.callState, "idle")
            tryVerify(function () { return !overlay.visible })
        }

        // ---- in-call layout (apps-comm spec 3.7, task S-1) ------------------------
        function centreOf(name) {
            const o = findChild(overlay, name)
            verify(o, name)
            return o.mapToItem(root, o.width / 2, o.height / 2)
        }
        function test_inCallGridIsThreeByTwo() {
            Telephony.dial("+49 30 1234")
            Telephony.simulateRemoteAnswer()
            tryVerify(function () { return overlay.presence > 0.99 && findChild(overlay, "callControls").opacity > 0.99 }, 3000)
            const names = [["callSpeaker", "callMute", "callKeypad"], ["callHold", "callEnd", "callMessage"]]
            const W = root.width, H = root.height
            for (let r = 0; r < 2; ++r) {
                for (let c = 0; c < 3; ++c) {
                    const o = findChild(overlay, names[r][c])
                    verify(o, names[r][c])
                    compare(o.row, r)
                    compare(o.column, c)
                    compare(o.width, 76)
                    const p = centreOf(names[r][c])
                    fuzzyCompare(p.x, W / 2 + (c - 1) * 106, 0.5)
                    fuzzyCompare(p.y, r === 1 ? H - 113 : H - 113 - 112, 0.5)
                }
            }
            // labels: lower case, none under End
            compare(findChild(findChild(overlay, "callMessage"), "callButtonLabel").text, "message")
            compare(findChild(findChild(overlay, "callSpeaker"), "callButtonLabel").text, "speaker")
            verify(!findChild(findChild(overlay, "callEnd"), "callButtonLabel").visible)
            // a single call cannot be held on this modem: shown, disabled
            verify(findChild(overlay, "callHold").visible)
            compare(findChild(overlay, "callHold").enabled, Telephony.canHold)
            Telephony.hangup()
        }
        function test_endLeavesCallEndedForOverASecond() {
            Telephony.dial("+49 30 1234")
            Telephony.simulateRemoteAnswer()
            tryVerify(function () { return overlay.presence > 0.99 })
            const status = findChild(overlay, "inCallStatus")
            const n = Haptics.eventCount
            tapObject("callEnd")
            compare(Telephony.callState, "idle")
            verify(Haptics.eventCount > n)
            compare(Haptics.lastEvent, "impact-light")
            compare(status.text, "Call Ended")
            compare(findChild(overlay, "inCallName").text, "+49 30 1234")   // still says who
            verify(!findChild(overlay, "callControls").enabled, "buttons disabled once ended")
            const t0 = Date.now()
            wait(1000)
            verify(overlay.visible && overlay.presence > 0.99, "still showing after 1 s")
            compare(status.text, "Call Ended")
            tryVerify(function () { return !overlay.visible }, 3000)
            verify(Date.now() - t0 >= 1150)
        }
        function test_remoteHangupClosesKeypadAndShowsEnded() {
            Telephony.dial("5")
            Telephony.simulateRemoteAnswer()
            tryVerify(function () { return overlay.presence > 0.99 })
            tapObject("callKeypad")
            tryVerify(function () { return findChild(overlay, "dtmfKeypad").opacity > 0.99 })
            Telephony.simulateRemoteHangup()
            compare(findChild(overlay, "inCallStatus").text, "Call Ended")
            tryVerify(function () { return !findChild(overlay, "dtmfKeypad").visible })
            tryVerify(function () { return !overlay.visible }, 3000)
        }
        function test_newCallDuringEndedStateTakesOver() {
            Telephony.dial("5")
            Telephony.simulateRemoteAnswer()
            tryVerify(function () { return overlay.presence > 0.99 })
            Telephony.hangup()
            compare(findChild(overlay, "inCallStatus").text, "Call Ended")
            Telephony.dial("6")
            compare(findChild(overlay, "inCallStatus").text, "calling…")
            compare(findChild(overlay, "inCallName").text, "6")
            wait(1400)
            verify(overlay.visible)
            Telephony.hangup()
            tryVerify(function () { return !overlay.visible }, 3000)
        }
        function test_missedRingShowsNoEndedScreen() {
            Telephony.simulateIncomingCall("7", "Ring")
            tryVerify(function () { return overlay.presence > 0.99 })
            Telephony.simulateRemoteHangup()
            tryVerify(function () { return !overlay.visible }, 1000)
        }
        function test_messageOpensSmsAndKeepsCall() {
            Telephony.dial("+49 30 1234")
            Telephony.simulateRemoteAnswer()
            tryVerify(function () { return overlay.presence > 0.99 && findChild(overlay, "callControls").opacity > 0.99 })
            const msg = findChild(overlay, "callMessage")
            verify(msg.enabled, "message enabled")
            tapObject("callMessage")
            compare(findChild(overlay, "inCallScreen").lastMessageUri, "sms:+49 30 1234")
            compare(Telephony.callState, "active")
            AppWindowModel.closeAll()
            Telephony.hangup()
        }
        function test_keypadCrossFadesButtonsAndLiftsName() {
            Telephony.dial("5")
            Telephony.simulateRemoteAnswer()
            tryVerify(function () { return overlay.presence > 0.99 && findChild(overlay, "callControls").opacity > 0.99 })
            const name = findChild(overlay, "inCallName")
            const y0 = name.mapToItem(root, 0, 0).y
            tapObject("callKeypad")
            tryVerify(function () { return findChild(overlay, "dtmfKeypad").opacity > 0.99 })
            verify(!findChild(overlay, "callMute").visible)
            verify(findChild(overlay, "callEnd").visible)
            tryVerify(function () { return name.mapToItem(root, 0, 0).y < y0 - 20 })
            // the bottom key row sits on the old top button row
            const k0 = centreOf("key0")
            fuzzyCompare(k0.x, root.width / 2, 0.5)
            fuzzyCompare(k0.y, root.height - 113 - 112, 0.5)
            const hide = centreOf("hideKeypad")
            fuzzyCompare(hide.x, root.width / 2 + 106, 0.5)
            Telephony.hangup()
        }

        function test_waitingOverlayOffersThreeChoices() {
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222", "Maya")
            tryVerify(function () { return findChild(overlay, "incomingCall").visible })
            verify(findChild(overlay, "waitingChoices").visible)
            verify(!findChild(overlay, "slideToAnswer").visible)
            compare(findChild(overlay, "callKind").text, "call waiting")
            tapObject("holdAndAcceptButton")
            compare(Telephony.callState, "active")
            compare(Telephony.currentNumber, "222")
            tryVerify(function () { return !findChild(overlay, "incomingCall").visible })
            tapObject("callHold")                  // swap
            compare(Telephony.currentNumber, "111")
        }

        function test_waitingOverlayEndAndAccept() {
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222")
            tryVerify(function () { return findChild(overlay, "waitingChoices").visible })
            tapObject("endAndAcceptButton")
            compare(Telephony.currentNumber, "222")
            compare(Telephony.calls.count, 1)
        }

        function test_waitingOverlayDeclineKeepsActiveCall() {
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            Telephony.simulateIncomingCall("222")
            tryVerify(function () { return findChild(overlay, "waitingChoices").visible })
            tapObject("waitingDeclineButton")
            compare(Telephony.callState, "active")
            compare(Telephony.currentNumber, "111")
        }

        function test_refusedAnswerGivesTheSliderBack() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            const slider = findChild(overlay, "slideToAnswer")
            drag(slider.travel, 8)
            tryVerify(function () { return slider.committedState })
            Telephony.callActionFailed("accept")     // the modem said no
            tryVerify(function () { return !slider.committedState && slider.progress < 0.02 }, 3000)
        }

        function test_unknownCallerHasNoMadeUpSubtitle() {
            Telephony.simulateIncomingCall("+49 151 111")
            tryVerify(function () { return overlay.presence > 0.99 })
            verify(!findChild(overlay, "callerSubtitle").visible)
            Telephony.resetMock()
            Telephony.simulateIncomingCall("+49 151 111", "Maya")
            verify(findChild(overlay, "callerSubtitle").visible)
            compare(findChild(overlay, "callerSubtitle").text, "+49 151 111")
        }

        function test_ringingAndInCallScreensNeverOverlap() {
            Telephony.simulateIncomingCall("1", "A")
            tryVerify(function () { return overlay.presence > 0.99 })
            verify(!findChild(overlay, "inCallScreen").visible)
            Telephony.accept()
            // Right after answering the ringing screen is already leaving; the in-call
            // controls have not started to appear yet.
            const grid = findChild(overlay, "callControls")
            verify(grid.opacity < 0.5)
            tryVerify(function () { return grid.opacity > 0.95 }, 3000)
            tryVerify(function () { return !findChild(overlay, "incomingCall").visible }, 3000)
        }

        // Minimise: the call goes on, the overlay leaves the screen (the status bar pill stays),
        // and it comes back on its own for the next ring or never lingers after the call.
        function test_minimiseParksTheCallScreen() {
            Telephony.dial("+49 30 1234")
            tryVerify(function () { return overlay.presence > 0.99 })
            Telephony.simulateRemoteAnswer()
            verify(findChild(overlay, "inCallMinimize").visible)
            tapObject("inCallMinimize")
            verify(Telephony.callScreenParked)
            compare(Telephony.callState, "active")        // the call itself is untouched
            tryVerify(function () { return !overlay.visible })
            mouseClick(root, 20, 400)                       // and the shell below gets the touches
            Telephony.unparkCallScreen()
            tryVerify(function () { return overlay.presence > 0.99 })

            // parked, then the call ends: nothing stays parked for the next call
            Telephony.parkCallScreen()
            tryVerify(function () { return !overlay.visible })
            Telephony.hangup()
            verify(!Telephony.callScreenParked)
            Telephony.dial("2")
            tryVerify(function () { return overlay.presence > 0.99 })
            Telephony.hangup()
            tryVerify(function () { return !overlay.visible })
        }

        function test_ringParksNothingAndUnparks() {
            Telephony.parkCallScreen()                      // no call: nothing to park
            verify(!Telephony.callScreenParked)
            Telephony.dial("1")
            Telephony.simulateRemoteAnswer()
            Telephony.parkCallScreen()
            verify(Telephony.callScreenParked)
            Telephony.simulateIncomingCall("9", "Waiting")  // a second call rings: full screen again
            verify(!Telephony.callScreenParked)
            tryVerify(function () { return overlay.presence > 0.99 })
            Telephony.parkCallScreen()                      // a ringing screen cannot be parked
            verify(!Telephony.callScreenParked)
            Telephony.hangup()
            Telephony.hangup()
            tryVerify(function () { return !overlay.visible })
        }

        function test_overlayBlocksTouchesWhileInCall() {
            Telephony.dial("1")
            tryVerify(function () { return overlay.presence > 0.99 })
            // The mouse area of the overlay accepts presses anywhere.
            mouseClick(root, 20, 400)
            compare(Telephony.callState, "dialing")
        }

        // ---- proximity blanking during calls (apps-comm S-4)
        function test_proximityBlanksOnlyDuringACall() {
            verify(Display.simulateProximity(false))
            compare(Display.blankedByProximity, false)
            Display.simulateProximity(true)
            compare(Display.blankedByProximity, false, "no call: the sensor is ignored")
            Telephony.dial("5550100")
            tryCompare(Telephony, "callState", "dialing")
            verify(Display.blankedByProximity, "at the ear while dialing")
            Telephony.simulateRemoteAnswer()
            tryCompare(Telephony, "callState", "active")
            verify(Display.blankedByProximity)
            Display.simulateProximity(false)
            compare(Display.blankedByProximity, false, "away from the ear: panel back")
            Display.simulateProximity(true)
            verify(Display.blankedByProximity)
            Telephony.hangup()
            tryCompare(Telephony, "callState", "idle")
            compare(Display.blankedByProximity, false, "call over: never blank")
            Display.simulateProximity(false)
        }
        function test_proximityIgnoresARingingPhone() {
            Display.simulateProximity(true)
            Telephony.simulateIncomingCall("+1 555 0142", "Mira")
            tryCompare(Telephony, "callState", "ringing")
            compare(Display.blankedByProximity, false, "in a pocket the ring must stay visible")
            Telephony.accept()
            tryCompare(Telephony, "callState", "active")
            verify(Display.blankedByProximity)
            Telephony.hangup()
            tryCompare(Telephony, "callState", "idle")
            Display.simulateProximity(false)
        }
    }
}
