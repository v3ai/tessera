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
            verify(LiveSettings.voicePressPower)
            verify(top.vera.handlesPowerButton)
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "voiceOpen", true, within)
            tryCompare(top.vera, "phase", "listening", within)
            compare(VoiceEngine.state, "listening")
            HardwareKeys.simulate("power", false)
            verify(ShellState.voiceOpen)       // releasing keeps her open
            verify(!ShellState.powerMenuOpen)
        }

        function test_pressPowerOffDoesNothing() {
            setSetting("voice.pressPower", false, "voicePressPower", false)
            verify(!top.vera.handlesPowerButton)
            HardwareKeys.simulate("power", true)
            wait(200)
            HardwareKeys.simulate("power", false)
            verify(!ShellState.voiceOpen)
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

        function test_textWithFollowUpMessage() {
            top.vera.open("button")
            say("text mom")
            tryCompare(top.vera, "lastReply", "What should the message to Mom say?", within)
            tryCompare(top.vera, "phase", "listening", within)
            VoiceEngine.mockUtterance("I'll be late")
            tryVerify(() => Telephony.messages.count === 1, within)
            compare(Telephony.messages.get(0).text, "I'll be late")
            compare(Telephony.messages.get(0).number, "+1 555 0101")
            verify(top.vera.lastReply.indexOf("Sent to Mom") === 0)
        }

        function test_textInline() {
            top.vera.open("button")
            say("text sam okafor saying see you at eight")
            tryVerify(() => Telephony.messages.count === 1, within)
            compare(Telephony.messages.get(0).text, "See you at eight")
        }

        function test_textRestSplitsAtContact() {
            top.vera.open("button")
            say("message priya I'm outside")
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
            top.vera._fail("Speech recognition is not installed.")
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
