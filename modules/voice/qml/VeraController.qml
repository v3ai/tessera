// VeraController: the assistant's brain (no pixels). listening -> thinking -> act -> reply -> idle,
// with follow-up questions. VoiceOverlay owns one and draws its state.
//
//   phase  "idle" | "listening" | "thinking" | "reply" | "error"
//   reply / replyOk / note / offer: the card; followUp: the question Vera is waiting for.
//
// Locked phone: harmless requests (time, timers, toggles, volume, media, help) run; private ones
// (apps, calls, texts, camera, web) are parked, the card asks to unlock and Vera carries on by herself
// once the phone is unlocked.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    property string phase: "idle"
    property string transcript: ""
    property string reply: ""
    // The last answer Vera gave (kept after the card closes; tests and screenshots read it).
    property string lastReply: ""
    property bool replyOk: true
    property string note: ""
    // {label, query}: a button on the reply card (search the web for `query`).
    property var offer: null
    // {label, kind: "settings" | "unlock"}: another button.
    property string action: ""
    property string errorText: ""
    // The question Vera waits for: {kind: "contact"|"message"|"duration"|"time"|"choice"|"confirm", intent, ...}
    property var followUp: null
    property var _parked: null            // intent to run once unlocked
    property string source: ""
    // The overlay is up.
    readonly property bool active: ShellState.voiceOpen

    // Whether holding the power button should start Vera (the power menu then moves to power + volume up).
    // Not while the speech engine is missing: the long press must keep reaching the power menu.
    readonly property bool handlesPowerButton: LiveSettings.voicePressPower && VoiceEngine.available && allowedNow
    // Vera may run now: the screen is on, no call, and not locked unless "Allow Vera When Locked".
    readonly property bool allowedNow: ShellState.screenOn && ShellState.setupComplete && !ShellState.callActive
                                       && (!ShellState.locked || LiveSettings.voiceWhenLocked)

    // Local timing tokens (core has none for dwell times).
    readonly property int thinkMs: Math.round(220 * Motion.timeScale)
    readonly property int dwellMs: 6000
    readonly property int followDwellMs: 12000

    signal opened()
    signal closed()

    // ---------------------------------------------------------------- open / close
    function open(src: string): void {
        if (!allowedNow && !ShellState.voiceOpen)
            return
        _resetState()
        source = src
        errorText = ""
        _parkedExpiry.stop()
        Haptics.impact(Haptics.Medium)
        ShellState.voiceOpen = true
        opened()
        if (!VoiceEngine.available) {
            _fail(VoiceEngine.errorString.length > 0 ? VoiceEngine.errorString : qsTr("Speech recognition is not available."))
            return
        }
        listen(src)
    }

    function listen(src: string): void {
        _resetReply()
        closeTimer.stop()
        transcript = ""
        errorText = ""
        phase = "listening"
        VoiceEngine.stopSpeaking()
        VoiceEngine.startListening(src.length > 0 ? src : "tap")
    }

    // The mic on the overlay: stop listening early, or ask again.
    function micTapped(): void {
        Haptics.impact(Haptics.Light)
        if (phase === "listening") {
            VoiceEngine.stopListening()
        } else if (phase === "thinking") {
            return
        } else {
            if (!VoiceEngine.available) {
                _fail(VoiceEngine.errorString)
                return
            }
            listen("tap")
        }
    }

    function close(keepSpeech: bool): void {
        closeTimer.stop()
        thinkTimer.stop()
        alertHaptics.stop()
        if (VoiceEngine.state === "listening" || (!keepSpeech && VoiceEngine.state === "speaking"))
            VoiceEngine.cancel()
        phase = "idle"
        followUp = null
        transcript = ""
        _resetReply()
        if (ShellState.voiceOpen)
            ShellState.voiceOpen = false
        closed()
    }

    function _resetReply(): void {
        reply = ""
        note = ""
        offer = null
        action = ""
        replyOk = true
    }
    function _resetState(): void {
        thinkTimer.stop()
        closeTimer.stop()
        alertHaptics.stop()
        followUp = null
        _resetReply()
        transcript = ""
    }

    function _fail(message: string): void {
        errorText = message
        phase = "error"
        action = "settings"
        Haptics.notification(Haptics.Error)
    }

    // ---------------------------------------------------------------- speech engine
    Connections {
        target: VoiceEngine
        function onWakeWordDetected() {
            if (!ShellState.voiceOpen && root.allowedNow)
                root.open("wake")
        }
        function onPartialResult(text) {
            if (root.phase === "listening")
                root.transcript = text
        }
        function onFinalResult(text) {
            if (root.phase !== "listening")
                return
            const t = String(text).trim()
            root.transcript = t
            if (t.length === 0) {
                root.say(qsTr("I didn't catch that. Tap the microphone to try again."), { ok: false, speak: false, keepFollowUp: false })
                return
            }
            root.phase = "thinking"
            root._heard = t
            thinkTimer.restart()
        }
        function onSpeakingFinished() {
            if (root.phase === "reply")
                root._afterReply()
        }
        function onErrorOccurred(message) {
            if (ShellState.voiceOpen || root.phase === "listening")
                root._fail(message)
        }
    }
    property string _heard: ""
    Timer {
        id: thinkTimer
        interval: root.thinkMs
        onTriggered: root.handle(root._heard)
    }
    Timer {
        id: closeTimer
        onTriggered: root.close(false)
    }

    function _afterReply(): void {
        if (followUp) {
            listen("tap")
        } else {
            closeTimer.interval = reply.length > 90 ? root.dwellMs * 1.6 : root.dwellMs
            closeTimer.restart()
        }
    }

    function _shouldSpeak(): bool {
        if (!VoiceEngine.available)
            return false
        const mode = LiveSettings.voiceSpeakReplies
        if (mode === "never")
            return false
        if (mode === "always")
            return true
        return !Audio.silentMode
    }

    // Shows (and maybe speaks) a reply. opts: ok, speak (default: per setting), spoken (text to say),
    // note, offer, action, followUp, close (leave the overlay now: an app opens), relisten.
    function say(text: string, opts: var): void {
        const o = opts || {}
        thinkTimer.stop()
        reply = text
        lastReply = text
        replyOk = o.ok !== false
        note = o.note || ""
        offer = o.offer || null
        action = o.action || ""
        followUp = o.followUp || null
        phase = "reply"
        Haptics.notification(replyOk ? Haptics.Success : Haptics.Error)
        const speakIt = o.speak === undefined ? _shouldSpeak() : (o.speak && _shouldSpeak())
        if (speakIt)
            VoiceEngine.speak(o.spoken || text)
        if (o.close) {
            close(true)
            return
        }
        if (action === "unlock")
            return
        if (!speakIt)
            _afterReply()
    }

    // ---------------------------------------------------------------- understanding
    function handle(text: string): void {
        const fu = followUp
        followUp = null
        const parsed = VoiceIntents.parse(text)
        if (fu) {
            if (parsed.intent === "cancel") {
                close(false)
                return
            }
            if (_answerFollowUp(fu, parsed, text))
                return
        }
        run(parsed)
    }

    // True when the utterance answered the pending question.
    function _answerFollowUp(fu: var, parsed: var, text: string): bool {
        const real = parsed.intent !== "unknown" && parsed.intent !== "chat"
        if (fu.kind === "any")
            return false
        if (fu.kind === "confirm") {
            const yes = /^(yes|yeah|yep|sure|ok|okay|please|do it|go ahead|search|search it|search the web|yes please|sure thing)$/.test(VoiceIntents.normalize(text))
            if (yes && fu.offer) {
                run({ intent: "search", query: fu.offer.query })
                return true
            }
            if (real)
                return false
            if (/^(no|nope|no thanks|nah|never mind)$/.test(VoiceIntents.normalize(text))) {
                close(false)
                return true
            }
            return false
        }
        if (fu.kind === "choice") {
            const ans = _pickChoice(fu.options, text)
            if (ans >= 0) {
                const merged = Object.assign({}, fu.intent, { chosen: fu.options[ans] })
                run(merged)
                return true
            }
            if (real)
                return false
            say(qsTr("Sorry, which one? %1").arg(fu.options.map(o => o.name).join(qsTr(" or "))), { ok: false, followUp: fu })
            return true
        }
        if (real && fu.kind !== "message")
            return false
        const ans = VoiceIntents.parseAnswer(fu.kind, text)
        if (!ans.ok) {
            if (fu.retried) {
                say(qsTr("I still didn't get that. Let's try again later."), { ok: false })
                return true
            }
            const again = fu.kind === "contact" ? qsTr("Sorry, who?") : fu.kind === "duration" ? qsTr("Sorry, for how long?")
                : fu.kind === "time" ? qsTr("Sorry, what time?") : qsTr("Sorry, what should it say?")
            say(again, { ok: false, followUp: Object.assign({}, fu, { retried: true }) })
            return true
        }
        run(Object.assign({}, fu.intent, ans, { missing: undefined }))
        return true
    }

    function _pickChoice(options: var, text: string): int {
        const t = VoiceIntents.normalize(text)
        const ord = { "1": 0, "first": 0, "the first": 0, "the first one": 0, "2": 1, "second": 1, "the second": 1, "the second one": 1, "3": 2, "third": 2 }
        if (ord[t] !== undefined && ord[t] < options.length)
            return ord[t]
        const m = VoiceIntents.bestMatch(t, options.map(o => o.name), 0.7)
        return m.index
    }

    // ---------------------------------------------------------------- doing
    readonly property var privateIntents: ["open", "call", "text", "camera", "search", "weather"]

    function _needsUnlock(it: var): bool {
        if (!ShellState.locked)
            return false
        if (it.intent === "media")
            return !!it.query
        if (it.intent === "call" && it.number && VoiceActions.isEmergencyNumber(it.number))
            return false
        return privateIntents.indexOf(it.intent) >= 0
    }

    function run(it: var): void {
        if (_needsUnlock(it)) {
            _parked = it
            _parkedExpiry.restart()
            say(qsTr("Unlock your phone first, then I'll do that."), { ok: false, action: "unlock", spoken: qsTr("Unlock your phone first.") })
            return
        }
        switch (it.intent) {
        case "cancel": close(false); break
        case "help": say(qsTr("I can open apps, call and text people, set timers and alarms, turn Wi-Fi, Bluetooth and the flashlight on or off, change volume and brightness, tell the time and battery, and control music."),
                         { spoken: qsTr("I can open apps, make calls, send texts, set timers and alarms, switch settings, and more. Try: set a timer for five minutes."),
                           note: qsTr("Try: “Turn on the flashlight”, “Call Mom”, “Set a timer for 10 minutes”.") }); break
        case "chat": _chat(it); break
        case "open": _open(it); break
        case "call": _call(it); break
        case "text": _text(it); break
        case "timer": _timer(it); break
        case "timer.cancel": _cancelTimers("timer"); break
        case "timer.status": _timerStatus(); break
        case "alarm": _alarm(it); break
        case "alarm.cancel": _cancelTimers("alarm"); break
        case "toggle": _toggle(it); break
        case "toggle.status": _toggleStatus(it); break
        case "level": _level(it); break
        case "time": say(qsTr("It's %1.").arg(_timeText(Clock.now))); break
        case "date": say(qsTr("Today is %1.").arg(Qt.formatDate(Clock.now, "dddd, d MMMM"))); break
        case "day": say(qsTr("It's %1.").arg(Qt.formatDate(Clock.now, "dddd"))); break
        case "battery": _battery(); break
        case "weather": _weather(); break
        case "camera": _camera(it); break
        case "media": _media(it); break
        case "search": _search(it); break
        case "home": close(false); ShellState.goHome(); break
        case "lock": close(false); ShellState.lock(); break
        default: _unknown(it)
        }
    }

    function _chat(it: var): void {
        if (it.what === "thanks")
            say(qsTr("You're welcome."))
        else
            say(qsTr("Hi! What can I do for you?"), { followUp: { kind: "any" }, speak: true })
    }

    function _unknown(it: var): void {
        const q = String(it.text || it.query || "")
        say(qsTr("I can't do that yet. Should I search the web for it?"), {
            ok: false,
            offer: { label: qsTr("Search the web"), query: q },
            followUp: { kind: "confirm", offer: { query: q } },
            spoken: qsTr("I can't do that yet. Want me to search the web?")
        })
    }

    function _timeText(d: date): string {
        return Qt.formatTime(d, Clock.use24h ? "H:mm" : "h:mm AP")
    }

    function _launch(appId: string, name: string, text: string, opts: var): void {
        ShellState.beginLaunch(appId, Qt.rect(Theme.screenWidth / 2 - 30, Theme.screenHeight - 150, 60, 60))
        AppModel.launch(appId)
        say(text, Object.assign({ close: true }, opts || {}))
    }

    function _open(it: var): void {
        const m = VoiceActions.resolveApp(it.app)
        if (!m.appId) {
            _unknownApp(it.app)
            return
        }
        _launch(m.appId, m.name, qsTr("Opening %1.").arg(m.name))
    }
    function _unknownApp(name: string): void {
        say(qsTr("I couldn't find an app called “%1”.").arg(name), { ok: false, offer: { label: qsTr("Search the web"), query: name } })
    }

    // ---- people
    function _choose(it: var, matches: var): var {
        if (it.chosen)
            return it.chosen
        if (matches.length === 0)
            return null
        const a = matches[0]
        if (matches.length > 1 && matches[1].name !== a.name && matches[1].score >= a.score - 0.05 && a.score < 0.99) {
            const opts = matches.slice(0, 3).filter(x => x.score >= a.score - 0.05)
            if (opts.length > 1) {
                say(qsTr("Which one: %1?").arg(opts.map(o => o.name).join(qsTr(" or "))), {
                    followUp: { kind: "choice", intent: Object.assign({}, it), options: opts }
                })
                return "asked"
            }
        }
        return a
    }

    function _call(it: var): void {
        if (it.missing === "contact") {
            say(qsTr("Who should I call?"), { followUp: { kind: "contact", intent: { intent: "call" } } })
            return
        }
        if (!Telephony.available || !Telephony.simPresent) {
            say(qsTr("I can't place calls right now: there is no mobile service."), { ok: false })
            return
        }
        if (it.number) {
            Telephony.dial(it.number)
            say(qsTr("Calling %1.").arg(it.number), { close: true })
            return
        }
        const matches = VoiceActions.findContacts(it.contact)
        const pick = _choose(it, matches)
        if (pick === "asked")
            return
        if (!pick) {
            say(qsTr("I couldn't find “%1” in your contacts.").arg(it.contact), { ok: false })
            return
        }
        if (!pick.number) {
            say(qsTr("%1 has no phone number.").arg(pick.name), { ok: false })
            return
        }
        Telephony.dial(pick.number)
        say(qsTr("Calling %1.").arg(pick.name), { close: true })
    }

    function _text(it: var): void {
        if (it.missing === "contact") {
            say(qsTr("Who should I text?"), { followUp: { kind: "contact", intent: { intent: "text" } } })
            return
        }
        let who = it.contact || ""
        let msg = it.message || ""
        let matches = who.length > 0 ? VoiceActions.findContacts(who) : []
        if (it.rest || (matches.length === 0 && msg.length > 0)) {
            const s = VoiceActions.splitRecipient(it.rest || (who + " " + msg))
            who = s.contact
            msg = s.message
            matches = VoiceActions.findContacts(who)
        }
        const pick = _choose(Object.assign({}, it, { contact: who, message: msg, rest: undefined }), matches)
        if (pick === "asked")
            return
        if (!pick) {
            say(qsTr("I couldn't find “%1” in your contacts.").arg(who), { ok: false })
            return
        }
        if (!pick.number) {
            say(qsTr("%1 has no phone number.").arg(pick.name), { ok: false })
            return
        }
        if (msg.length === 0) {
            say(qsTr("What should the message to %1 say?").arg(pick.name), {
                followUp: { kind: "message", intent: { intent: "text", chosen: pick, contact: pick.name } }
            })
            return
        }
        if (!Telephony.available || !Telephony.simPresent) {
            say(qsTr("I can't send texts right now: there is no mobile service."), { ok: false })
            return
        }
        Telephony.sendSms(pick.number, msg)
        say(qsTr("Sent to %1: “%2”").arg(pick.name).arg(msg), { spoken: qsTr("Message sent to %1.").arg(pick.name) })
    }

    // ---- timers and alarms
    function _durationText(secs: int): string {
        const h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60), s = secs % 60
        const parts = []
        if (h > 0) parts.push(h === 1 ? qsTr("1 hour") : qsTr("%1 hours").arg(h))
        if (m > 0) parts.push(m === 1 ? qsTr("1 minute") : qsTr("%1 minutes").arg(m))
        if (s > 0 && h === 0) parts.push(s === 1 ? qsTr("1 second") : qsTr("%1 seconds").arg(s))
        return parts.join(" ")
    }
    readonly property string keptNote: qsTr("Kept by Vera: it will not appear in the Clock app.")

    function _timer(it: var): void {
        if (it.missing === "duration" || !it.seconds) {
            say(qsTr("For how long?"), { followUp: { kind: "duration", intent: { intent: "timer" } } })
            return
        }
        VoiceActions.addTimer(it.seconds, "timer", "")
        say(qsTr("Timer set for %1.").arg(_durationText(it.seconds)), { note: keptNote })
    }
    function _timerStatus(): void {
        const left = VoiceActions.secondsLeft("timer")
        if (left < 0)
            say(qsTr("You have no timer running."))
        else
            say(qsTr("%1 left on your timer.").arg(_durationText(Math.max(1, left))))
    }
    function _cancelTimers(kind: string): void {
        const n = VoiceActions.cancelAll(kind)
        if (n === 0)
            say(kind === "timer" ? qsTr("You have no timer running.") : qsTr("You have no alarm set."))
        else
            say(kind === "timer" ? qsTr("Timer cancelled.") : qsTr("Alarm cancelled."))
    }
    function _alarm(it: var): void {
        if (it.seconds) {
            VoiceActions.addTimer(it.seconds, "alarm", "")
            const at = new Date(Clock.now.getTime() + it.seconds * 1000)
            say(qsTr("Alarm set for %1.").arg(_timeText(at)), { note: keptNote })
            return
        }
        if (it.missing === "time" || it.hour === undefined) {
            say(qsTr("What time?"), { followUp: { kind: "time", intent: { intent: "alarm" } } })
            return
        }
        const secs = VoiceActions.secondsUntil(Clock.now, it.hour, it.minute, !!it.ambiguous)
        VoiceActions.addTimer(secs, "alarm", "")
        const at = new Date(Clock.now.getTime() + secs * 1000)
        say(qsTr("Alarm set for %1.").arg(_timeText(at)), { note: keptNote })
    }

    // Timers and alarms ring through the overlay.
    Connections {
        target: VoiceActions
        function onFired(kind, label, seconds) {
            root.ring(kind, seconds)
        }
    }
    function ring(kind: string, seconds: int): void {
        if (!ShellState.screenOn)
            ShellState.requestWake("timer")
        Haptics.notification(Haptics.Warning)
        if (ShellState.callActive)
            return
        _resetState()
        VoiceEngine.cancel()
        errorText = ""
        ShellState.voiceOpen = true
        const text = kind === "alarm" ? qsTr("Your alarm is ringing. It's %1.").arg(_timeText(Clock.now))
                                      : qsTr("Your %1 timer is done.").arg(_durationText(seconds))
        reply = text
        replyOk = true
        action = "dismiss"
        phase = "reply"
        if (_shouldSpeak())
            VoiceEngine.speak(text)
        alertHaptics.restart()
        alertStop.restart()
    }
    Timer {
        id: alertHaptics
        interval: 1400
        repeat: true
        onTriggered: Haptics.notification(Haptics.Warning)
    }
    Timer { id: alertStop; interval: 30000; onTriggered: if (root.action === "dismiss") root.close(false) }

    // ---- settings
    readonly property var toggleNames: ({
        wifi: qsTr("Wi-Fi"), bluetooth: qsTr("Bluetooth"), flashlight: qsTr("The flashlight"), dnd: qsTr("Do Not Disturb"),
        airplane: qsTr("Airplane Mode"), lowpower: qsTr("Low Power Mode"), darkmode: qsTr("Dark Mode"),
        mobiledata: qsTr("Mobile data"), hotspot: qsTr("The hotspot"), silent: qsTr("Silent mode"), nightshift: qsTr("Night Shift")
    })

    function _state(target: string): var {
        switch (target) {
        case "wifi": return Network.wifiAvailable ? Network.wifiEnabled : undefined
        case "bluetooth": return Bluetooth.available ? Bluetooth.enabled : undefined
        case "flashlight": return Flashlight.available ? Flashlight.on : undefined
        case "dnd": return ShellState.doNotDisturb
        case "airplane": return Network.airplaneMode
        case "lowpower": return ShellState.lowPowerMode
        case "darkmode": return ShellState.darkMode
        case "mobiledata": return Network.cellularAvailable ? Network.cellularEnabled : undefined
        case "hotspot": return Network.hotspotEnabled
        case "silent": return Audio.silentMode
        case "nightshift": return Display.nightShift
        }
        return undefined
    }
    function _setState(target: string, on: bool): void {
        switch (target) {
        case "wifi": Network.wifiEnabled = on; break
        case "bluetooth": Bluetooth.enabled = on; break
        case "flashlight": Flashlight.on = on; break
        case "dnd": ShellState.doNotDisturb = on; break
        case "airplane": Network.airplaneMode = on; break
        case "lowpower": ShellState.lowPowerMode = on; break
        case "darkmode": ShellState.darkMode = on; break
        case "mobiledata": Network.cellularEnabled = on; break
        case "hotspot": Network.hotspotEnabled = on; break
        case "silent": Audio.silentMode = on; break
        case "nightshift": Display.nightShift = on; break
        }
    }
    function _toggle(it: var): void {
        const name = toggleNames[it.target]
        const cur = _state(it.target)
        if (cur === undefined) {
            say(qsTr("%1 isn't available on this phone.").arg(name), { ok: false })
            return
        }
        const want = it.toggle ? !cur : !!it.on
        if (want === !!cur) {
            say(want ? qsTr("%1 is already on.").arg(name) : qsTr("%1 is already off.").arg(name))
            return
        }
        _setState(it.target, want)
        say(want ? qsTr("%1 is on.").arg(name) : qsTr("%1 is off.").arg(name))
    }
    function _toggleStatus(it: var): void {
        const cur = _state(it.target)
        const name = toggleNames[it.target]
        if (cur === undefined)
            say(qsTr("%1 isn't available on this phone.").arg(name), { ok: false })
        else
            say(cur ? qsTr("%1 is on.").arg(name) : qsTr("%1 is off.").arg(name))
    }

    function _level(it: var): void {
        const pct = (v) => Math.round(v * 100)
        if (it.target === "volume") {
            if (!Audio.available) {
                say(qsTr("I can't change the volume on this phone."), { ok: false })
                return
            }
            switch (it.mode) {
            case "up": Audio.muted = false; Audio.volumeUp(); break
            case "down": Audio.volumeDown(); break
            case "set": Audio.muted = false; Audio.volume = it.value / 100; break
            case "mute": Audio.muted = true; say(qsTr("Muted.")); return
            case "unmute": Audio.muted = false; say(qsTr("Volume is at %1%.").arg(pct(Audio.volume))); return
            }
            say(Audio.muted ? qsTr("Muted.") : qsTr("Volume is at %1%.").arg(pct(Audio.volume)))
        } else {
            if (!Display.available) {
                say(qsTr("I can't change the brightness on this phone."), { ok: false })
                return
            }
            const step = 0.2
            switch (it.mode) {
            case "up": Display.brightness = Math.min(1, Display.brightness + step); break
            case "down": Display.brightness = Math.max(0.03, Display.brightness - step); break
            case "set": Display.brightness = Math.max(0.03, it.value / 100); break
            }
            say(qsTr("Brightness is at %1%.").arg(pct(Display.brightness)))
        }
    }

    function _battery(): void {
        if (!Battery.present) {
            say(qsTr("This phone has no battery information."), { ok: false })
            return
        }
        const p = Math.round(Battery.level * 100)
        say(Battery.charging ? qsTr("Battery is at %1%, charging.").arg(p) : qsTr("Battery is at %1%.").arg(p),
            { spoken: Battery.charging ? qsTr("Battery is at %1 percent and charging.").arg(p) : qsTr("Battery is at %1 percent.").arg(p) })
    }

    // ---- apps for things Vera cannot do herself
    function _weather(): void {
        const id = VoiceActions.appFor(["weather"])
        if (id.length === 0) {
            say(qsTr("There is no weather app on this phone."), { ok: false })
            return
        }
        _launch(id, "Weather", qsTr("Opening Weather."), { note: qsTr("I can't read the forecast to you yet.") })
    }
    function _camera(it: var): void {
        const id = VoiceActions.appFor(["camera"])
        if (id.length === 0) {
            say(qsTr("There is no camera app on this phone."), { ok: false })
            return
        }
        _launch(id, "Camera", it.kind === "selfie" ? qsTr("Opening the camera. Switch to the front camera and tap the shutter.")
                                                      : qsTr("Opening the camera. Tap the shutter to take the photo."),
                { spoken: qsTr("Opening the camera.") })
    }
    function _media(it: var): void {
        if (it.query) {
            const id = VoiceActions.appFor(["music"])
            if (id.length > 0)
                _launch(id, "Music", qsTr("I can't pick songs by name yet. Opening Music."))
            else
                say(qsTr("I can't pick songs by name yet."), { ok: false })
            return
        }
        if (!Media.hasPlayer) {
            const id = VoiceActions.appFor(["music"])
            if (id.length > 0 && it.action === "play")
                _launch(id, "Music", qsTr("Nothing is playing. Opening Music."))
            else
                say(qsTr("Nothing is playing."), { ok: false })
            return
        }
        switch (it.action) {
        case "play": if (!Media.playing) Media.playPause(); say(qsTr("Playing.")); break
        case "pause": if (Media.playing) Media.playPause(); say(qsTr("Paused.")); break
        case "next": Media.next(); say(qsTr("Next track.")); break
        case "previous": Media.previous(); say(qsTr("Previous track.")); break
        }
    }
    function _search(it: var): void {
        const id = VoiceActions.appFor(["browser", "web"], "x-scheme-handler/https")
        if (id.length === 0) {
            say(qsTr("There is no browser on this phone."), { ok: false })
            return
        }
        const q = String(it.query || "")
        ShellState.beginLaunch(id, Qt.rect(Theme.screenWidth / 2 - 30, Theme.screenHeight - 150, 60, 60))
        AppModel.launchWithUrl(id, "https://duckduckgo.com/?q=" + encodeURIComponent(q))
        say(qsTr("Searching the web for “%1”.").arg(q), { close: true, spoken: qsTr("Searching the web.") })
    }

    // ---------------------------------------------------------------- unlock hand-over
    // "Unlock": leave the lock screen to the user; carry on with the parked request afterwards.
    function unlockTapped(): void {
        if (!_parked)
            return
        const keep = _parked
        close(false)
        _parked = keep
        _parkedExpiry.restart()
    }
    Timer { id: _parkedExpiry; interval: 90000; onTriggered: root._parked = null }
    Connections {
        target: ShellState
        function onLockedChanged() {
            if (ShellState.locked || !root._parked || !ShellState.screenOn)
                return
            const it = root._parked
            root._parked = null
            _parkedExpiry.stop()
            root._resetState()
            ShellState.voiceOpen = true
            root.phase = "thinking"
            Qt.callLater(() => root.run(it))
        }
        function onVoiceOpenChanged() {
            if (!ShellState.voiceOpen && root.phase !== "idle")
                root.close(false)
        }
        function onScreenOnChanged() {
            if (!ShellState.screenOn && ShellState.voiceOpen)
                root.close(false)
        }
        function onCallActiveChanged() {
            if (ShellState.callActive && ShellState.voiceOpen)
                root.close(false)
        }
        // Another overlay takes over the screen.
        function onCcOpenChanged() { if (ShellState.ccOpen && ShellState.voiceOpen) root.close(false) }
        function onNcOpenChanged() { if (ShellState.ncOpen && ShellState.voiceOpen) root.close(false) }
        function onPowerMenuOpenChanged() { if (ShellState.powerMenuOpen && ShellState.voiceOpen) root.close(false) }
        function onSwitcherOpenChanged() { if (ShellState.switcherOpen && ShellState.voiceOpen) root.close(false) }
    }
    Connections {
        target: HardwareKeys
        function onPowerLongPress() {
            if (root.handlesPowerButton && !ShellState.powerMenuOpen)
                root.open("button")
        }
    }
}
