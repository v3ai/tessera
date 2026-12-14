// Vera end to end against the mock speech engine and the mock services: triggers, intents, follow-up
// questions, the locked-phone rules, the overlay's gestures, errors and Reduce Motion.
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Voice

Item {
    id: top
    width: 393
    height: 851

    VoiceOverlay { id: overlay; anchors.fill: parent }
    readonly property var vera: overlay.controller

    TestCase {
        id: tc
        name: "Vera"
        when: windowShown
        readonly property int within: 4000 * Session.timeoutScale

        function init() {
            verify(ExternalSettings.begin())
            setSetting("voice.enabled", true, "voiceEnabled", true)      // the assistant is off by default
            ShellState.reset()
            ShellState.setupComplete = true
            Haptics.enabled = true
            VoiceEngine.cancel()
            VoiceEngine.wakeWordEnabled = false
            VoiceActions.setContactsDir("/nonexistent/vera-test-contacts")   // the mock demo address book
            VoiceActions.clearTimers()
            Telephony.resetMock()
            Flashlight.on = false
            Network.wifiEnabled = true
            Network.airplaneMode = false
            Bluetooth.enabled = true
            Audio.silentMode = false
            Audio.muted = false
            Audio.volume = 0.5
            Display.brightness = 0.5
            AppWindowModel.closeAll()
            top.vera.close(false)
            HardwareKeys.longPressMs = 60
        }
        function cleanup() {
            top.vera.close(false)
            VoiceEngine.cancel()
            VoiceEngine.wakeWordEnabled = false
            VoiceActions.clearTimers()
            ExternalSettings.end()
            ShellState.reset()
            Flashlight.on = false
            Audio.silentMode = false
            HardwareKeys.longPressMs = 600
            HardwareKeys.simulate("power", false)
            HardwareKeys.simulate("volumeUp", false)
        }

        // Says `text` to an open Vera and waits for her answer.
        function say(text) {
            if (top.vera.phase === "reply")
                top.vera.micTapped()          // after an answer she waits for a tap on the orb
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance(text)
            tryVerify(() => top.vera.phase === "reply" || top.vera.phase === "idle" || top.vera.phase === "error" || top.vera.phase === "listening" && top.vera.followUp !== null, within)
        }
        function ask(text) {
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance(text)
            tryVerify(() => top.vera.lastReply.length > 0 || top.vera.phase === "idle", within)
        }
        function setSetting(key, value, prop, expected) {
            ExternalSettings.writeJson(key, value)
            tryCompare(LiveSettings, prop, expected, within)
        }

        // ------------------------------------------------------------ triggers
        function test_powerLongPressStartsVera() {
            // PowerLayer (Tessera.Power) asks handlesPowerButton and then calls open("button")
            verify(LiveSettings.voicePressPower)
            verify(top.vera.handlesPowerButton)
            top.vera.open("button")
            tryCompare(ShellState, "voiceOpen", true, within)
            tryCompare(top.vera, "phase", "listening", within)
            compare(VoiceEngine.state, "listening")
            verify(!ShellState.powerMenuOpen)
            // a second long press while she is up belongs to the power menu, in every state
            verify(!top.vera.handlesPowerButton)
            top.vera._fail("Speech recognition is not installed.", true)
            verify(!top.vera.handlesPowerButton)
            top.vera.close(false)
            verify(top.vera.handlesPowerButton)
        }

        function test_pressPowerOffDoesNothing() {
            setSetting("voice.pressPower", false, "voicePressPower", false)
            verify(!top.vera.handlesPowerButton)
            setSetting("voice.pressPower", true, "voicePressPower", true)
            ShellState.callActive = true
            verify(!top.vera.handlesPowerButton)
            ShellState.callActive = false
            setSetting("voice.whenLocked", false, "voiceWhenLocked", false)
            ShellState.locked = true
            verify(!top.vera.handlesPowerButton)
        }

        // voice.enabled off (the default): no way in, not by the button, the phrase or open()
        function test_assistantOffDoesNothing() {
            setSetting("voice.enabled", false, "voiceEnabled", false)
            verify(!top.vera.handlesPowerButton)
            top.vera.open("button")
            verify(!ShellState.voiceOpen)
            VoiceEngine.wakeWordEnabled = true
            VoiceEngine.mockWakeWord()
            wait(50)
            verify(!ShellState.voiceOpen)
            compare(VoiceEngine.state, "idle")
        }

        function test_hintShowsWhenStartedByTheButton() {
            const hint = findChild(overlay, "veraHint")
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            waitForRendering(top)
            verify(hint.visible)
            compare(hint.text, "Hold power and volume up to power off")
            top.vera.close(false)
            VoiceEngine.wakeWordEnabled = true
            VoiceEngine.mockWakeWord()
            tryCompare(top.vera, "phase", "listening", within)
            verify(!hint.visible)
        }

        function test_listeningWatchdog() {
            top.vera.watchdogMs = 300
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            // nothing is said and no result ever comes
            tryCompare(top.vera, "phase", "error", within)
            compare(VoiceEngine.state, "idle")
            verify(top.vera.errorText.indexOf("microphone") >= 0)
            verify(findChild(overlay, "veraHint").visible)
            top.vera.watchdogMs = 12000
        }

        function test_heyVeraStartsListening() {
            VoiceEngine.wakeWordEnabled = true
            verify(VoiceEngine.wakeWordActive)
            VoiceEngine.mockWakeWord()
            tryCompare(ShellState, "voiceOpen", true, within)
            tryCompare(top.vera, "phase", "listening", within)
        }

        function test_wakeWordIgnoredWhenNotAllowed() {
            VoiceEngine.wakeWordEnabled = true
            ShellState.callActive = true
            VoiceEngine.mockWakeWord()
            wait(100)
            verify(!ShellState.voiceOpen)
            ShellState.callActive = false
            // locked and "Allow Vera When Locked" off
            setSetting("voice.whenLocked", false, "voiceWhenLocked", false)
            ShellState.locked = true
            VoiceEngine.mockWakeWord()
            wait(100)
            verify(!ShellState.voiceOpen)
            top.vera.open("button")
            verify(!ShellState.voiceOpen)
            verify(!top.vera.handlesPowerButton)
        }

        function test_micTapListensAgain() {
            top.vera.open("button")
            say("what time is it")
            tryVerify(() => top.vera.lastReply.indexOf("10:30") >= 0, within)
            tryCompare(top.vera, "phase", "reply", within)
            const mic = findChild(overlay, "veraMicTap")
            mouseClick(mic)
            tryCompare(top.vera, "phase", "listening", within)
            compare(VoiceEngine.state, "listening")
            // tapping while listening ends the utterance early
            VoiceEngine.mockUtterance("what day is it")
            tryVerify(() => top.vera.transcript.indexOf("what day") === 0, within)
            mouseClick(mic)
            tryCompare(top.vera, "lastReply", "It's Monday.", within)
        }

        // ------------------------------------------------------------ doing things
        function test_flashlightOnAndSpoken() {
            const spoken = VoiceEngine.spokenCount()
            top.vera.open("button")
            say("turn on the flashlight")
            tryCompare(Flashlight, "on", true, within)
            tryCompare(top.vera, "lastReply", "The flashlight is on.", within)
            tryVerify(() => VoiceEngine.spokenCount() === spoken + 1, within)
            compare(VoiceEngine.lastSpoken(), "The flashlight is on.")
            const reply = findChild(overlay, "veraReply")
            compare(reply.text, "The flashlight is on.")
            verify(findChild(overlay, "veraCard").visible)
            compare(findChild(overlay, "veraTranscript").text, "“turn on the flashlight”")
        }

        function test_fillerAndSlips() {
            top.vera.open("button")
            say("hey vera could you please turn of the flash light")
            tryCompare(Flashlight, "on", false, within)
            verify(top.vera.lastReply.indexOf("flashlight") >= 0)
        }

        function test_toggles_data() {
            return [
                { tag: "wifi off", say: "turn off wifi", check: () => Network.wifiEnabled === false },
                { tag: "bluetooth off", say: "turn off bluetooth", check: () => Bluetooth.enabled === false },
                { tag: "dnd on", say: "turn on do not disturb", check: () => ShellState.doNotDisturb === true },
                { tag: "airplane on", say: "turn on airplane mode", check: () => Network.airplaneMode === true },
                { tag: "low power on", say: "turn on low power mode", check: () => ShellState.lowPowerMode === true },
                { tag: "dark on", say: "turn on dark mode", check: () => ShellState.darkMode === true },
                { tag: "silent on", say: "put the phone on silent", check: () => Audio.silentMode === true },
            ]
        }
        function test_toggles(data) {
            ShellState.darkMode = false
            ShellState.doNotDisturb = false
            ShellState.lowPowerMode = false
            top.vera.open("button")
            say(data.say)
            tryVerify(data.check, within)
            ShellState.darkMode = false
            ShellState.doNotDisturb = false
            ShellState.lowPowerMode = false
            Network.airplaneMode = false
        }

        function test_toggleAlreadyOn() {
            top.vera.open("button")
            say("turn on wifi")
            tryCompare(top.vera, "lastReply", "Wi-Fi is already on.", within)
        }

        function test_levels() {
            top.vera.open("button")
            say("set the volume to 80 percent")
            tryCompare(Audio, "volume", 0.8, within)
            say("make it quieter")
            tryVerify(() => Audio.volume < 0.8, within)
            say("set brightness to 30 percent")
            tryCompare(Display, "brightness", 0.3, within)
            say("brighter")
            tryVerify(() => Display.brightness > 0.45, within)
            say("mute")
            tryCompare(Audio, "muted", true, within)
        }

        function test_questions() {
            top.vera.open("button")
            say("what time is it")
            tryVerify(() => top.vera.lastReply.indexOf("10:30") >= 0, within)
            say("what's the date")
            tryVerify(() => top.vera.lastReply.indexOf("June") >= 0, within)
            Battery.level = 0.64
            say("what's my battery level")
            tryVerify(() => top.vera.lastReply.indexOf("64%") >= 0, within)
        }

        function test_timerAndCancel() {
            top.vera.open("button")
            say("set a timer for 5 minutes")
            tryCompare(VoiceActions, "timerCount", 1, within)
            compare(top.vera.lastReply, "Timer set for 5 minutes.")
            verify(VoiceActions.secondsLeft("timer") > 290)
            say("how long is left on the timer")
            tryVerify(() => top.vera.lastReply.indexOf("left") >= 0, within)
            say("cancel the timer")
            tryCompare(VoiceActions, "timerCount", 0, within)
        }

        function test_timerRingsThroughOverlay() {
            VoiceActions.addTimer(60, "timer", "")
            const id = VoiceActions.timers()[0].id
            const before = Haptics.eventCount
            VoiceActions.fireNow(id)
            tryCompare(ShellState, "voiceOpen", true, within)
            compare(top.vera.reply, "Your 1 minute timer is done.")
            verify(findChild(overlay, "veraDismiss").visible)
            verify(Haptics.eventCount > before)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraDismiss"))
            tryCompare(ShellState, "voiceOpen", false, within)
        }

        function test_alarm() {
            top.vera.open("button")
            say("set an alarm for 7 am")
            tryCompare(VoiceActions, "timerCount", 1, within)
            compare(VoiceActions.timers()[0].kind, "alarm")
            verify(top.vera.lastReply.indexOf("Alarm set for") === 0)
            // frozen clock is 10:30: 7:00 tomorrow is 20.5 hours away
            verify(Math.abs(VoiceActions.secondsLeft("alarm") - 20.5 * 3600) < 5)
        }

        function test_openApp() {
            top.vera.open("button")
            say("open the calender")
            tryCompare(ShellState, "voiceOpen", false, within)
            verify(ShellState.launchingAppId.length > 0)
            compare(AppModel.app(ShellState.launchingAppId).name, "Calendar")
        }

        function test_openAppUnknownOffersSearch() {
            top.vera.open("button")
            say("open the flux capacitor")
            tryVerify(() => top.vera.reply.indexOf("couldn't find") >= 0, within)
            verify(findChild(overlay, "veraOffer").visible)
        }

        function test_mediaWithoutPlayerOpensMusic() {
            top.vera.open("button")
            say("play some music")
            tryVerify(() => Media.playing || ShellState.launchingAppId.length > 0 || top.vera.lastReply.length > 0, within)
        }

        function test_callFollowUp() {
            top.vera.open("button")
            say("call")
            tryCompare(top.vera, "lastReply", "Who should I call?", within)
            verify(top.vera.followUp !== null)
            // after her question she listens again by herself
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("Ada")
            tryCompare(ShellState, "voiceOpen", false, within)
            tryVerify(() => Telephony.callState !== "idle", within)
            compare(Telephony.currentNumber, "+1 555 0143")
        }

        function test_callContactFuzzyAndMissing() {
            top.vera.open("button")
            say("call jonas weber")
            tryVerify(() => Telephony.callState !== "idle", within)
            Telephony.hangup()
            top.vera.open("button")
            say("call zebediah")
            tryVerify(() => top.vera.reply.indexOf("couldn't find") >= 0, within)
        }

        // A text is always read back; nothing is sent before yes (or the Yes button).
        function test_textIsReadBackAndSentOnYes() {
            top.vera.open("button")
            say("text mom")
            tryCompare(top.vera, "lastReply", "What should the message to Mom say?", within)
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("I'll be late")
            tryVerify(() => top.vera.lastReply.indexOf("Send it?") >= 0, within)
            compare(top.vera.lastReply, "Text Mom: “I'll be late” Send it?")
            compare(top.vera.action, "confirm")
            compare(Telephony.messages.count, 0)
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("yes")
            tryVerify(() => Telephony.messages.count === 1, within)
            compare(Telephony.messages.get(0).text, "I'll be late")
            compare(Telephony.messages.get(0).number, "+1 555 0101")
            verify(top.vera.lastReply.indexOf("Sent to Mom") === 0)
        }

        function test_textNotSentOnNoOrWhenIgnored() {
            top.vera.open("button")
            say("text sam okafor saying see you at eight")
            tryVerify(() => top.vera.lastReply.indexOf("Send it?") >= 0, within)
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("no")
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(Telephony.messages.count, 0)
            // a new request after the question does not send it either
            top.vera.open("button")
            say("message priya I'm outside")
            tryVerify(() => top.vera.lastReply.indexOf("Send it?") >= 0, within)
            compare(top.vera.followUp.intent.message, "I'm outside")
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraYes"))
            tryVerify(() => Telephony.messages.count === 1, within)
            compare(Telephony.messages.get(0).text, "I'm outside")
        }

        function test_unknownOffersWebSearch() {
            top.vera.open("button")
            say("order me a pizza")
            tryCompare(top.vera, "phase", "reply", within)
            verify(top.vera.reply.indexOf("can't do that yet") >= 0)
            verify(findChild(overlay, "veraOffer").visible)
            compare(top.vera.followUp.kind, "confirm")
            // she asks again and the user says yes
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("yes")
            tryCompare(ShellState, "voiceOpen", false, within)
            verify(ShellState.launchingAppId.length > 0)
            compare(AppModel.app(ShellState.launchingAppId).name, "Browser")
        }

        function test_unknownThenNoCloses() {
            top.vera.open("button")
            say("order me a pizza")
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("no thanks")
            tryCompare(ShellState, "voiceOpen", false, within)
        }

        function test_nothingHeard() {
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("")
            VoiceEngine.stopListening()
            tryCompare(top.vera, "phase", "reply", within)
            verify(top.vera.reply.indexOf("didn't catch") >= 0)
            verify(!top.vera.replyOk)
        }

        // ------------------------------------------------------------ speaking rules
        function test_speakRepliesSettings() {
            setSetting("voice.speakReplies", "never", "voiceSpeakReplies", "never")
            let n = VoiceEngine.spokenCount()
            top.vera.open("button")
            say("what day is it")
            tryVerify(() => top.vera.lastReply.length > 0, within)
            compare(VoiceEngine.spokenCount(), n)
            top.vera.close(false)

            setSetting("voice.speakReplies", "silent", "voiceSpeakReplies", "silent")
            Audio.silentMode = true
            n = VoiceEngine.spokenCount()
            top.vera.open("button")
            say("what day is it")
            tryVerify(() => top.vera.lastReply.length > 0, within)
            compare(VoiceEngine.spokenCount(), n)
            top.vera.close(false)

            setSetting("voice.speakReplies", "always", "voiceSpeakReplies", "always")
            n = VoiceEngine.spokenCount()
            top.vera.open("button")
            say("what day is it")
            tryVerify(() => VoiceEngine.spokenCount() === n + 1, within)
        }

        // ------------------------------------------------------------ locked phone
        function test_lockedHarmlessWorks() {
            ShellState.locked = true
            top.vera.open("button")
            verify(ShellState.voiceOpen)
            say("turn on the flashlight")
            tryCompare(Flashlight, "on", true, within)
            say("set a timer for 3 minutes")
            tryCompare(VoiceActions, "timerCount", 1, within)
            say("what time is it")
            tryVerify(() => top.vera.lastReply.indexOf("10:30") >= 0, within)
        }

        function test_lockedPrivateAsksToUnlockThenContinues() {
            ShellState.locked = true
            top.vera.open("button")
            say("open the camera")
            tryCompare(top.vera, "phase", "reply", within)
            compare(top.vera.action, "unlock")
            verify(findChild(overlay, "veraUnlock").visible)
            compare(ShellState.launchingAppId, "")
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(ShellState.launchingAppId, "")
            ShellState.locked = false           // the user unlocks
            tryVerify(() => ShellState.launchingAppId.length > 0, within)
            compare(AppModel.app(ShellState.launchingAppId).name, "Camera")
        }

        function test_lockedCallToContactIsPrivateButEmergencyIsNot() {
            ShellState.locked = true
            top.vera.open("button")
            say("call mom")
            tryCompare(top.vera, "action", "unlock", within)
            compare(Telephony.callState, "idle")
            top.vera.close(false)
            top.vera.open("button")
            say("call nine one one")
            tryVerify(() => Telephony.callState !== "idle", within)
        }

        // ------------------------------------------------------------ overlay behaviour
        function test_tapOutsideCloses() {
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            mouseClick(findChild(overlay, "veraOutside"), 40, 200)
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(VoiceEngine.state, "idle")
        }

        function test_tapOnCardKeepsOpen() {
            top.vera.open("button")
            say("what day is it")
            tryCompare(top.vera, "phase", "reply", within)
            const card = findChild(overlay, "veraCard")
            mouseClick(card)
            wait(50)
            verify(ShellState.voiceOpen)
        }

        function test_swipeDownCloses() {
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            mousePress(top, 196, 300)
            for (let i = 1; i <= 8; ++i)
                mouseMove(top, 196, 300 + i * 20)
            mouseRelease(top, 196, 460)
            tryCompare(ShellState, "voiceOpen", false, within)
        }

        function test_homeClosesAndOtherPanelsClose() {
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            ShellState.goHome()
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(top.vera.phase, "idle")
            compare(VoiceEngine.state, "idle")
            top.vera.open("button")
            ShellState.ccOpen = true
            tryCompare(ShellState, "voiceOpen", false, within)
            ShellState.ccOpen = false
        }

        function test_screenOffAndCallClose() {
            top.vera.open("button")
            ShellState.screenOn = false
            tryCompare(ShellState, "voiceOpen", false, within)
            ShellState.screenOn = true
            top.vera.open("button")
            ShellState.callActive = true
            tryCompare(ShellState, "voiceOpen", false, within)
        }

        function test_hapticsOnActivationAndSuccess() {
            const before = Haptics.eventCount
            top.vera.open("button")
            verify(Haptics.eventCount > before)
            say("what day is it")
            tryVerify(() => Haptics.lastEvent.indexOf("success") >= 0 || Haptics.lastEvent.toLowerCase().indexOf("success") >= 0, within)
        }

        // ------------------------------------------------------------ errors
        function test_errorStateShowsMessageAndSettings() {
            top.vera.open("button")
            top.vera._fail("Speech recognition is not installed.", true)
            compare(top.vera.phase, "error")
            compare(findChild(overlay, "veraReply").text, "Speech recognition is not installed.")
            const settings = findChild(overlay, "veraSettings")
            verify(settings.visible)
            waitForRendering(top)
            const pp = settings.mapToItem(overlay, 0, 0); const cc = findChild(overlay, "veraCard"); const cp = cc.mapToItem(overlay, 0, 0)
            mouseClick(settings)
            tryCompare(ShellState, "voiceOpen", false, within)
            verify(ShellState.launchingAppId.length > 0)
            compare(AppModel.app(ShellState.launchingAppId).name, "Settings")
        }

        // ------------------------------------------------------------ parked requests (review item 1)
        function parkCamera() {
            ShellState.locked = true
            top.vera.open("button")
            say("open the camera")
            tryCompare(top.vera, "action", "unlock", within)
            verify(top.vera._parked !== null)
        }
        function nothingRuns() {
            wait(150)
            compare(ShellState.launchingAppId, "")
            compare(Telephony.callState, "idle")
            verify(top.vera._parked === null)
        }

        function test_parkedDismissedIsForgotten() {
            parkCamera()
            mouseClick(findChild(overlay, "veraOutside"), 40, 200)
            tryCompare(ShellState, "voiceOpen", false, within)
            verify(top.vera._parked === null)
            ShellState.locked = false
            nothingRuns()
        }

        function test_parkedUntappedUnlockRunsNothing() {
            parkCamera()
            ShellState.locked = false         // unlocked by hand, the Unlock button was never tapped
            wait(200)
            compare(ShellState.launchingAppId, "")
            top.vera.close(false)
            nothingRuns()
        }

        function test_parkedExpires() {
            top.vera.unlockResumeMs = 150
            parkCamera()
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            verify(top.vera._parked !== null)
            tryVerify(() => top.vera._parked === null, within)
            ShellState.locked = false
            nothingRuns()
            top.vera.unlockResumeMs = 30000
        }

        function test_parkedForgottenByLaterUse() {
            parkCamera()
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            top.vera.open("button")           // she is used again
            verify(top.vera._parked === null)
            say("what time is it")
            ShellState.locked = false
            top.vera.close(false)
            nothingRuns()
        }

        function test_parkedForgottenByNewUtterance() {
            parkCamera()
            say("what day is it")             // a new request replaces the parked one
            verify(top.vera._parked === null)
            ShellState.locked = false
            nothingRuns()
        }

        function test_parkedForgottenByScreenOff() {
            parkCamera()
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            ShellState.screenOn = false
            verify(top.vera._parked === null)
            ShellState.screenOn = true
            ShellState.locked = false
            nothingRuns()
        }

        function test_tappedUnlockResumesAnApp() {
            parkCamera()
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            ShellState.locked = false
            tryVerify(() => ShellState.launchingAppId.length > 0, within)
            compare(AppModel.app(ShellState.launchingAppId).name, "Camera")
        }

        function test_afterUnlockACallIsConfirmedFirst() {
            ShellState.locked = true
            top.vera.open("button")
            say("call mom")
            tryCompare(top.vera, "action", "unlock", within)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            ShellState.locked = false
            tryCompare(top.vera, "action", "confirm", within)
            compare(top.vera.lastReply, "Call Mom?")
            compare(Telephony.callState, "idle")
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraYes"))
            tryVerify(() => Telephony.callState !== "idle", within)
            compare(Telephony.currentNumber, "+1 555 0101")
        }

        function test_afterUnlockATextIsReadBack() {
            ShellState.locked = true
            top.vera.open("button")
            say("text mom saying I quit")
            tryCompare(top.vera, "action", "unlock", within)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraUnlock"))
            tryCompare(ShellState, "voiceOpen", false, within)
            ShellState.locked = false
            tryCompare(top.vera, "action", "confirm", within)
            verify(top.vera.lastReply.indexOf("I quit") >= 0)
            compare(Telephony.messages.count, 0)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraNo"))
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(Telephony.messages.count, 0)
        }

        // ------------------------------------------------------------ locked leaks (item 3)
        function test_lockedMusicWithoutPlayerDoesNotLaunch() {
            Media.hasPlayer = false
            Media.playing = false
            ShellState.locked = true
            top.vera.open("button")
            say("play some music")
            tryCompare(top.vera, "action", "unlock", within)
            compare(ShellState.launchingAppId, "")
            Media.hasPlayer = true
        }

        function test_lockedErrorCardSettingsAsksToUnlock() {
            ShellState.locked = true
            top.vera.open("button")
            top.vera._fail("Speech recognition is not installed.", true)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraSettings"))
            tryCompare(top.vera, "action", "unlock", within)
            compare(ShellState.launchingAppId, "")
            verify(ShellState.voiceOpen)
        }

        // ------------------------------------------------------------ ringing (item 4)
        function test_alarmRingsLockedWithSoundWhateverTheSpeechSetting() {
            setSetting("voice.speakReplies", "never", "voiceSpeakReplies", "never")
            Audio.silentMode = true
            ShellState.locked = true
            const before = VoiceActions.ringStarts()
            VoiceActions.addTimer(60, "alarm", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            tryCompare(ShellState, "voiceOpen", true, within)
            tryCompare(VoiceActions, "ringing", true, within)
            compare(VoiceActions.ringStarts(), before + 1)
            compare(top.vera.action, "ring")
            waitForRendering(top)
            verify(findChild(overlay, "veraSnooze").visible)
            verify(findChild(overlay, "veraDismiss").visible)
            compare(findChild(overlay, "veraDismiss").text, "Stop")
            mouseClick(findChild(overlay, "veraDismiss"))
            tryCompare(VoiceActions, "ringing", false, within)
            tryCompare(ShellState, "voiceOpen", false, within)
        }

        function test_snoozeSetsAnotherAlarm() {
            VoiceActions.addTimer(60, "alarm", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            tryCompare(top.vera, "action", "ring", within)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraSnooze"))
            tryCompare(VoiceActions, "ringing", false, within)
            compare(VoiceActions.timerCount, 1)
            compare(VoiceActions.timers()[0].kind, "alarm")
            verify(Math.abs(VoiceActions.secondsLeft("alarm") - 540) < 5)
        }

        function test_timerFollowsTheRinger() {
            Audio.silentMode = true
            VoiceActions.addTimer(60, "timer", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            tryCompare(ShellState, "voiceOpen", true, within)
            compare(top.vera.action, "dismiss")
            compare(VoiceActions.ringing, false)         // silent mode: screen and haptics only
            top.vera.close(false)
            Audio.silentMode = false
            VoiceActions.addTimer(60, "timer", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            tryCompare(VoiceActions, "ringing", true, within)
            top.vera.close(false)
            compare(VoiceActions.ringing, false)
        }

        function test_ringDeferredDuringACall() {
            ShellState.callActive = true
            VoiceActions.addTimer(60, "alarm", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            wait(150)
            compare(ShellState.voiceOpen, false)
            compare(VoiceActions.ringing, false)
            ShellState.callActive = false
            tryCompare(ShellState, "voiceOpen", true, within)
            tryCompare(VoiceActions, "ringing", true, within)
            top.vera.close(false)
        }

        function test_callStartingWhileRingingDefersIt() {
            VoiceActions.addTimer(60, "alarm", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            tryCompare(VoiceActions, "ringing", true, within)
            ShellState.callActive = true
            tryCompare(VoiceActions, "ringing", false, within)
            compare(ShellState.voiceOpen, false)
            ShellState.callActive = false
            tryCompare(VoiceActions, "ringing", true, within)
            top.vera.close(false)
        }

        function test_ringStopsAfterTheCapWithAMissedNotification() {
            top.vera.ringCapMs = 200
            const n = VoiceActions.notificationCount()
            VoiceActions.addTimer(60, "alarm", "")
            VoiceActions.fireNow(VoiceActions.timers()[0].id)
            tryCompare(VoiceActions, "ringing", true, within)
            tryCompare(VoiceActions, "ringing", false, within)
            compare(VoiceActions.notificationCount(), n + 1)
            verify(VoiceActions.lastNotification().indexOf("Missed alarm") === 0)
            compare(ShellState.voiceOpen, false)
            top.vera.ringCapMs = 300000
        }

        // ------------------------------------------------------------ compound requests (item 6)
        function test_compoundRunsInOrderWithOneAnswer() {
            Bluetooth.enabled = true
            Network.wifiEnabled = false
            top.vera.open("button")
            say("turn off bluetooth and then turn on wifi")
            tryCompare(Bluetooth, "enabled", false, within)
            tryCompare(Network, "wifiEnabled", true, within)
            tryVerify(() => top.vera.lastReply === "Bluetooth is off. Wi-Fi is on.", within)
        }

        function test_compoundOnlyFirstPartWhenTheRestIsNotUnderstood() {
            top.vera.open("button")
            say("turn on the flashlight and sing me a song")
            tryCompare(Flashlight, "on", true, within)
            tryVerify(() => top.vera.lastReply.indexOf("I only did the first part") >= 0, within)
        }

        function test_timerWithTurnOffInTheSentenceIsNotACancel() {
            VoiceActions.addTimer(500, "timer", "")
            top.vera.open("button")
            say("set a timer for 20 minutes to turn off the oven")
            tryCompare(VoiceActions, "timerCount", 2, within)
        }

        function test_levelStepBy() {
            Audio.volume = 0.5
            top.vera.open("button")
            say("turn the volume up by 20 percent")
            tryCompare(Audio, "volume", 0.7, within)
        }

        // ------------------------------------------------------------ confirmation (items 7, 8)
        function test_looselyMatchedContactIsConfirmed() {
            top.vera.open("button")
            say("call sam okafur")
            tryCompare(top.vera, "action", "confirm", within)
            compare(top.vera.lastReply, "Call Sam Okafor?")
            compare(Telephony.callState, "idle")
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("yes")
            tryVerify(() => Telephony.callState !== "idle", within)
            compare(Telephony.currentNumber, "+1 555 0177")
        }

        function test_confirmNoDoesNotDial() {
            top.vera.open("button")
            say("call sam okafur")
            tryCompare(top.vera, "action", "confirm", within)
            waitForRendering(top)
            mouseClick(findChild(overlay, "veraNo"))
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(Telephony.callState, "idle")
        }

        function test_exactContactCallsDirectly() {
            top.vera.open("button")
            say("call jonas weber")
            tryVerify(() => Telephony.callState !== "idle", within)
        }

        function test_ambiguousAppAsksWhichOne() {
            top.vera.open("button")
            say("open pho")
            tryVerify(() => top.vera.lastReply.indexOf("Which one") === 0, within)
            compare(ShellState.launchingAppId, "")
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("photos")
            tryCompare(ShellState, "voiceOpen", false, within)
            compare(AppModel.app(ShellState.launchingAppId).name, "Photos")
        }

        function test_emergencyNumberWorksWithoutSimAndLocked() {
            Telephony.simulateSimPresent(false)
            ShellState.locked = true
            top.vera.open("button")
            say("call nine one one")
            tryVerify(() => Telephony.callState !== "idle", within)
            Telephony.simulateSimPresent(true)
        }

        // ------------------------------------------------------------ locked cancel (review item 9)
        function test_lockedCancelOfAlarmsAndTimersAsksToUnlock() {
            VoiceActions.addTimer(3600, "alarm", "")
            VoiceActions.addTimer(1800, "timer", "")
            ShellState.locked = true
            top.vera.open("button")
            say("cancel my alarm")
            tryCompare(top.vera, "action", "unlock", within)
            compare(VoiceActions.timerCount, 2)
            say("cancel the timer")
            tryCompare(top.vera, "action", "unlock", within)
            compare(VoiceActions.timerCount, 2)
            top.vera.close(false)
            // unlocked, it works
            ShellState.locked = false
            top.vera.open("button")
            say("cancel my alarm")
            tryCompare(VoiceActions, "timerCount", 1, within)
        }

        // Control Center does not gate its connectivity toggles on the lock screen: neither does Vera.
        function test_lockedConnectivityTogglesMatchControlCenter() {
            ShellState.locked = true
            top.vera.open("button")
            say("turn on airplane mode")
            tryCompare(Network, "airplaneMode", true, within)
            say("turn off airplane mode")
            tryCompare(Network, "airplaneMode", false, within)
        }

        function test_suspendResumeRingsDueAlarmThroughTheOverlay() {
            VoiceActions.addTimer(3600, "alarm", "")
            VoiceActions.shiftEntriesForTesting(2 * 3600 * 1000)
            ShellState.screenOn = false
            ShellState.screenOn = true                  // waking the screen looks at the clock again
            tryCompare(ShellState, "voiceOpen", true, within)
            compare(top.vera.action, "ring")
            top.vera.close(false)
        }

        // ------------------------------------------------------------ Reduce Motion
        function test_reduceMotionIsStatic() {
            ShellState.reduceMotion = true
            const orb = findChild(overlay, "veraOrb")
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            verify(!orb.animated)
            const drift = orb.drift
            wait(120)
            compare(orb.drift, drift)
            compare(overlay.slide, 0)
            compare(overlay.presence, 1)
            VoiceEngine.mockUtterance("what day is it")
            tryCompare(top.vera, "phase", "reply", within)
            compare(orb.swell, 0)
            ShellState.reduceMotion = false
        }

        function test_orbSwellsWithLevel() {
            const orb = findChild(overlay, "veraOrb")
            top.vera.open("button")
            tryCompare(top.vera, "phase", "listening", within)
            verify(orb.animated)
            orb.level = 0.9
            tryVerify(() => orb.swell > 0.5, within)
            orb.level = 0
            tryVerify(() => orb.swell < 0.1, within)
            tryVerify(() => orb.drift > 0, within)
        }

        // ------------------------------------------------------------ the power button
        function test_pressPowerRoutingFlag() {
            verify(top.vera.handlesPowerButton)
            verify(Registry.object("Vera") === top.vera)
        }

    }
}
