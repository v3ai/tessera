// VeraController: the assistant's brain (no pixels). listening -> thinking -> act -> reply -> idle,
// with follow-up questions. VoiceOverlay owns one and draws its state.
//
//   phase  "idle" | "listening" | "thinking" | "reply" | "error"
//   reply / replyOk / note / offer / action: the card; followUp: the question Vera is waiting for.
//   action "" | "settings" | "unlock" | "confirm" (Yes / No) | "dismiss" (timer ring) | "ring" (alarm: Snooze / Stop)
//
// Locked phone: harmless requests (time, timers, toggles, volume, media controls, help) run; private ones
// (apps, calls, texts, camera, web, settings) are parked and the card asks to unlock. The parked request
// survives only a tap on Unlock followed by an unlock within VeraTokens.unlockResumeMs; closing the card,
// a new request, the screen turning off or the timeout all forget it. After such an unlock calls and texts
// are never done directly: Vera asks "Call Mom?" / reads the message back and waits for yes or a tap.
// Calls to a contact that was matched loosely, and every text, are confirmed the same way.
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
    property string action: ""
    property string errorText: ""
    // The question Vera waits for: {kind: "contact"|"message"|"duration"|"time"|"choice"|"confirm"|"yesno"|"any", intent, ...}
    property var followUp: null
    property string source: ""
    // Parked private request, and whether Unlock was tapped for it.
    property var _parked: null
    property bool _parkTapped: false
    property var _current: null           // the request being run (for the launch guard)
    property bool _partial: false         // a later part of the sentence was not understood
    property var _collect: null           // while a compound request runs: the replies so far
    property string _heard: ""
    // Ringing timer or alarm shown now, and rings waiting for a call to end.
    property string _ringKind: ""
    property int _ringSeconds: 0
    property var _deferred: []
    // The overlay is up.
    readonly property bool active: ShellState.voiceOpen

    // Whether holding the power button should start Vera (the power menu then moves to power + volume up).
    // Not while the speech engine is missing, and not while Vera is already up: then the long press goes
    // to the power menu, so power off stays reachable from every state of the overlay.
    readonly property bool handlesPowerButton: LiveSettings.voicePressPower && VoiceEngine.available && allowedNow
                                               && !ShellState.voiceOpen
    // Vera may run now: she is turned on in Settings, the screen is on, no call, and not locked unless "Allow Vera When Locked".
    readonly property bool allowedNow: LiveSettings.voiceEnabled && ShellState.screenOn && ShellState.setupComplete && !ShellState.callActive
                                       && (!ShellState.locked || LiveSettings.voiceWhenLocked)

    // Times that tests shorten (defaults: VeraTokens).
    property int watchdogMs: VeraTokens.listenWatchdogMs
    property int unlockResumeMs: VeraTokens.unlockResumeMs
    property int ringCapMs: VeraTokens.ringCapMs

    signal opened()
    signal closed()

    Component.onCompleted: Qt.callLater(_ringMissedEntries)

    // ---------------------------------------------------------------- open / close
    function open(src: string): void {
        if (!allowedNow && !ShellState.voiceOpen)
            return
        _resetState()
        _forgetParked()
        source = src
        errorText = ""
        Haptics.impact(Haptics.Medium)
        ShellState.voiceOpen = true
        opened()
        if (!VoiceEngine.available) {
            _fail(VoiceEngine.errorString.length > 0 ? VoiceEngine.errorString : qsTr("Speech recognition is not available."), true)
            return
        }
        listen(src)
    }

    function listen(src: string): void {
        if (!followUp)               // a pending question stays on the card while she listens for the answer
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
                _fail(VoiceEngine.errorString, true)
                return
            }
            if (_ringKind !== "")
                return
            listen("tap")
        }
    }

    function close(keepSpeech: bool): void {
        _closeImpl(keepSpeech, false)
    }
    function _closeImpl(keepSpeech: bool, keepParked: bool): void {
        closeTimer.stop()
        thinkTimer.stop()
        _stopRing()
        if (VoiceEngine.state === "listening" || (!keepSpeech && VoiceEngine.state === "speaking"))
            VoiceEngine.cancel()
        phase = "idle"
        followUp = null
        transcript = ""
        _collect = null
        _partial = false
        _resetReply()
        if (!keepParked)
            _forgetParked()
        if (ShellState.voiceOpen)
            ShellState.voiceOpen = false
        closed()
        if (_deferred.length > 0 && !ShellState.callActive)
            Qt.callLater(_ringNextDeferred)
    }

    function _forgetParked(): void {
        _parked = null
        _parkTapped = false
        parkedExpiry.stop()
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
        _stopRing()
        followUp = null
        _collect = null
        _partial = false
        _resetReply()
        transcript = ""
    }

    function _fail(message: string, withSettings: bool): void {
        errorText = message
        phase = "error"
        action = withSettings ? "settings" : ""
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
                root.say(qsTr("I didn't catch that. Tap the microphone to try again."), { ok: false, speak: false })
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
                root._fail(message, true)
        }
    }
    Timer {
        id: thinkTimer
        interval: VeraTokens.thinkMs
        onTriggered: root.handle(root._heard)
    }
    Timer {
        id: closeTimer
        onTriggered: root.close(false)
    }
    // No final result this long after listening began (engine stuck, microphone gone): stop and say so.
    Timer {
        id: watchdog
        interval: root.watchdogMs
        running: root.phase === "listening"
        onTriggered: {
            VoiceEngine.cancel()
            root._fail(qsTr("I didn't get an answer from the microphone. Tap it to try again."), false)
        }
    }

    function _afterReply(): void {
        if (followUp) {
            listen("tap")
        } else {
            const base = action === "unlock" || action === "confirm" ? VeraTokens.dwellMs * 2 : VeraTokens.dwellMs
            closeTimer.interval = Math.round(reply.length > 90 ? base * 1.6 : base)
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
    // note, offer, action, followUp, close (leave the overlay now: an app opens).
    function say(text: string, opts: var): void {
        const o = opts || {}
        if (_collect !== null) {
            if (o.followUp || o.action || o.offer) {
                // a question ends the batch: the card shows what was done so far plus the question
                text = _collect.texts.concat([text]).join(" ")
                _collect = null
            } else {
                _collect.texts.push(text)
                _collect.spoken.push(o.spoken || text)
                if (o.ok === false)
                    _collect.ok = false
                if (o.close)
                    _collect.close = true
                if (o.note && _collect.note.length === 0)
                    _collect.note = o.note
                return
            }
        }
        thinkTimer.stop()
        if (_partial && o.ok !== false && !o.followUp) {
            text += " " + qsTr("I only did the first part.")
            _partial = false
        }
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
        if (!speakIt)
            _afterReply()
    }

    // ---------------------------------------------------------------- understanding
    function handle(text: string): void {
        _forgetParked()               // a new request: whatever was parked before is gone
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
        const parts = VoiceIntents.parseCompound(text)
        _partial = parts.length === 1 && !!parts[0].partial
        if (parts.length > 1)
            _runParts(parts)
        else
            run(parts[0])
    }

    // Several requests in one sentence: run them in order, one combined answer.
    function _runParts(parts: var): void {
        _collect = { texts: [], spoken: [], ok: true, close: false, note: "" }
        for (const p of parts) {
            run(p)
            if (_collect === null)
                return                // a question or unlock card took over
        }
        const c = _collect
        _collect = null
        say(c.texts.join(" "), { ok: c.ok, close: c.close, note: c.note, spoken: c.spoken.join(" ") })
    }

    function _isYes(t: string): bool {
        return /^(yes|yeah|yep|yup|sure|ok|okay|please|do it|go ahead|yes please|sure thing|send it|confirm|call|call them|correct|right|that's right)$/.test(VoiceIntents.normalize(t))
    }
    function _isNo(t: string): bool {
        return /^(no|nope|nah|no thanks|don't|do not|stop|wrong|negative)$/.test(VoiceIntents.normalize(t))
    }

    // True when the utterance answered the pending question.
    function _answerFollowUp(fu: var, parsed: var, text: string): bool {
        const real = parsed.intent !== "unknown" && parsed.intent !== "chat"
        if (fu.kind === "any")
            return false
        if (fu.kind === "confirm") {
            if (_isYes(text) && fu.offer) {
                run({ intent: "search", query: fu.offer.query })
                return true
            }
            if (real)
                return false
            if (_isNo(text) || /^(no thanks|nah|never mind)$/.test(VoiceIntents.normalize(text))) {
                close(false)
                return true
            }
            return false
        }
        if (fu.kind === "yesno") {
            if (_isYes(text)) {
                run(Object.assign({}, fu.intent, { confirmed: true, forceConfirm: false }))
                return true
            }
            if (_isNo(text)) {
                say(qsTr("OK, cancelled."), { speak: false })
                return true
            }
            if (real)
                return false
            if (fu.retried) {
                close(false)
                return true
            }
            say(qsTr("Say yes to go ahead, or no to cancel."), { ok: false, action: "confirm", followUp: Object.assign({}, fu, { retried: true }) })
            return true
        }
        if (fu.kind === "choice") {
            const ans = _pickChoice(fu.options, text)
            if (ans >= 0) {
                run(Object.assign({}, fu.intent, { chosen: fu.options[ans], confirmed: true }))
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

    // Yes / No on the card.
    function confirmTapped(): void {
        const fu = followUp
        if (!fu || fu.kind !== "yesno")
            return
        followUp = null
        VoiceEngine.cancel()
        run(Object.assign({}, fu.intent, { confirmed: true, forceConfirm: false }))
    }
    function declineTapped(): void {
        close(false)
    }
    function _confirm(it: var, question: string, spoken: string): void {
        say(question, { action: "confirm", spoken: spoken, followUp: { kind: "yesno", intent: it } })
    }

    // ---------------------------------------------------------------- doing
    readonly property var privateIntents: ["open", "call", "text", "camera", "search", "weather", "settings"]

    function _needsUnlock(it: var): bool {
        if (!ShellState.locked)
            return false
        // Cancelling someone's alarms or timers is not for a bystander (stopping one that is ringing, on the
        // ring card, stays possible).
        if (it.intent === "timer.cancel" || it.intent === "alarm.cancel")
            return true
        if (it.intent === "media")
            return !!it.query
        if (it.intent === "call" && it.number && VoiceActions.isEmergencyNumber(it.number))
            return false
        return privateIntents.indexOf(it.intent) >= 0
    }

    // Parks the request and asks to unlock. Only a tap on Unlock, then an unlock soon after, resumes it.
    function _requireUnlock(it: var): void {
        _parked = it
        _parkTapped = false
        parkedExpiry.interval = VeraTokens.dwellMs * 4
        parkedExpiry.restart()
        say(qsTr("Unlock your phone first, then I'll do that."), { ok: false, action: "unlock", spoken: qsTr("Unlock your phone first.") })
    }
    // Every app launch goes through here: nothing opens behind a lock screen.
    function _guardLaunch(): bool {
        if (!ShellState.locked)
            return false
        _requireUnlock(_current)
        return true
    }

    function unlockTapped(): void {
        if (!_parked)
            return
        const keep = _parked
        _closeImpl(false, true)
        _parked = keep
        _parkTapped = true
        parkedExpiry.interval = root.unlockResumeMs
        parkedExpiry.restart()
    }
    Timer { id: parkedExpiry; onTriggered: root._forgetParked() }

    function run(it: var): void {
        _current = it
        if (_needsUnlock(it)) {
            _requireUnlock(it)
            return
        }
        switch (it.intent) {
        case "cancel": close(false); break
        case "help": say(qsTr("I can open apps, call and text people, set timers and alarms, turn Wi-Fi, Bluetooth and the flashlight on or off, change volume and brightness, tell the time and battery, and control music."),
                         { spoken: qsTr("I can open apps, make calls, send texts, set timers and alarms, switch settings, and more. Try: set a timer for five minutes."),
                           note: qsTr("Try: “Turn on the flashlight”, “Call Mom”, “Set a timer for 10 minutes”.") }); break
        case "chat": _chat(it); break
        case "open": _open(it); break
        case "settings": _openSettings(); break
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

    function _launchOrigin(): rect {
        return Qt.rect(Theme.screenWidth / 2 - Theme.iconSize.app / 2, Theme.screenHeight - 150, Theme.iconSize.app, Theme.iconSize.app)
    }
    function _launch(appId: string, name: string, text: string, opts: var): void {
        if (_guardLaunch())
            return
        ShellState.beginLaunch(appId, _launchOrigin())
        AppModel.launch(appId)
        say(text, Object.assign({ close: true }, opts || {}))
    }

    function _open(it: var): void {
        let m = it.chosen
        if (!m) {
            m = VoiceActions.resolveApp(it.app)
            if (!m.appId) {
                say(qsTr("I couldn't find an app called “%1”.").arg(it.app), { ok: false, offer: { label: qsTr("Search the web"), query: it.app } })
                return
            }
            if (m.ambiguous) {
                say(qsTr("Which one: %1?").arg(m.options.map(o => o.name).join(qsTr(" or "))), {
                    followUp: { kind: "choice", intent: { intent: "open", app: it.app }, options: m.options }
                })
                return
            }
        }
        _launch(m.appId, m.name, qsTr("Opening %1.").arg(m.name))
    }

    function _openSettings(): void {
        const id = VoiceActions.appFor(["settings"], "x-scheme-handler/tessera-settings")
        if (id.length === 0) {
            say(qsTr("There is no Settings app on this phone."), { ok: false })
            return
        }
        if (_guardLaunch())
            return
        ShellState.beginLaunch(id, _launchOrigin())
        AppModel.launchWithUrl(id, "tessera-settings:vera")
        say(qsTr("Opening Settings."), { close: true })
    }

    // ---- people
    // `it.chosen` (picked by the user) wins; several close matches ask which one.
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

    readonly property real exactScore: 0.94     // a contact matched less well than this is confirmed before calling

    function _call(it: var): void {
        if (it.missing === "contact") {
            say(qsTr("Who should I call?"), { followUp: { kind: "contact", intent: { intent: "call" } } })
            return
        }
        // Emergency numbers need no SIM, no confirmation, and work locked.
        if (it.number && VoiceActions.isEmergencyNumber(it.number)) {
            Telephony.dial(it.number)
            say(qsTr("Calling %1.").arg(it.number), { close: true })
            return
        }
        if (!Telephony.available || !Telephony.simPresent) {
            say(qsTr("I can't place calls right now: there is no mobile service."), { ok: false })
            return
        }
        if (it.number) {
            if (it.forceConfirm && !it.confirmed) {
                _confirm(it, qsTr("Call %1?").arg(it.number), qsTr("Call %1?").arg(it.number))
                return
            }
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
        if (!it.confirmed && (it.forceConfirm || pick.score < exactScore)) {
            _confirm(Object.assign({}, it, { chosen: pick }), qsTr("Call %1?").arg(pick.name), qsTr("Call %1?").arg(pick.name))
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
        if (!it.chosen && (it.rest || (matches.length === 0 && msg.length > 0))) {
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
        // Always read the message back: speech recognition makes mistakes and a text cannot be unsent.
        if (!it.confirmed) {
            _confirm({ intent: "text", chosen: pick, contact: pick.name, message: msg },
                     qsTr("Text %1: “%2” Send it?").arg(pick.name).arg(msg), qsTr("Text %1: %2. Send it?").arg(pick.name).arg(msg))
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
    // Vera keeps these herself (the Clock app has no outside entry point) and the shell timers do not
    // wake a suspended phone.
    readonly property string keptNote: qsTr("Kept by Vera, not in the Clock app. She keeps the phone from sleeping while it is due within 12 hours.")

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

    // ---- ringing: the overlay is the alarm screen. Alarms always make sound; timers follow the ringer
    // (silent mode: haptics and screen only). It rings until stopped, at most VeraTokens.ringCapMs, then a
    // "missed" notification is left. A call defers it until the call ends.
    Connections {
        target: VoiceActions
        function onFired(kind, label, seconds) {
            root.ring(kind, seconds, false)
        }
    }
    function _ringMissedEntries(): void {
        const missed = VoiceActions.takeMissed()
        for (let i = 0; i < missed.length; ++i) {
            if (i === 0 && !ShellState.callActive)
                ring(missed[i].kind, missed[i].seconds, true)
            else
                _deferred = _deferred.concat([{ kind: missed[i].kind, seconds: missed[i].seconds, missed: true }])
        }
    }
    function _ringNextDeferred(): void {
        if (_deferred.length === 0 || ShellState.callActive || ShellState.voiceOpen)
            return
        const d = _deferred[0]
        _deferred = _deferred.slice(1)
        ring(d.kind, d.seconds, !!d.missed)
    }
    function ring(kind: string, seconds: int, missed: bool): void {
        if (!ShellState.screenOn)
            ShellState.requestWake("timer")
        Haptics.notification(Haptics.Warning)
        if (ShellState.callActive || (ShellState.voiceOpen && _ringKind !== "")) {
            _deferred = _deferred.concat([{ kind: kind, seconds: seconds, missed: missed }])
            return
        }
        _resetState()
        VoiceEngine.cancel()
        errorText = ""
        _ringKind = kind
        _ringSeconds = seconds
        ShellState.voiceOpen = true
        let text
        if (kind === "alarm")
            text = missed ? qsTr("You missed an alarm.") : qsTr("Your alarm is ringing. It's %1.").arg(_timeText(Clock.now))
        else
            text = missed ? qsTr("Your %1 timer finished while the phone was off.").arg(_durationText(seconds))
                          : qsTr("Your %1 timer is done.").arg(_durationText(seconds))
        reply = text
        lastReply = text
        replyOk = true
        action = kind === "alarm" ? "ring" : "dismiss"
        phase = "reply"
        const loud = kind === "alarm" || !Audio.silentMode
        if (loud)
            VoiceActions.startRinging()
        if (kind !== "alarm" && _shouldSpeak())
            VoiceEngine.speak(text)
        ringHaptics.restart()
        ringCap.interval = root.ringCapMs
        ringCap.restart()
    }
    function _stopRing(): void {
        ringHaptics.stop()
        ringCap.stop()
        VoiceActions.stopRinging()
        _ringKind = ""
    }
    function snoozeTapped(): void {
        VoiceActions.addTimer(VeraTokens.snoozeSeconds, "alarm", "")
        close(false)
    }
    Timer {
        id: ringHaptics
        interval: VeraTokens.ringHapticMs
        repeat: true
        onTriggered: Haptics.notification(Haptics.Warning)
    }
    Timer {
        id: ringCap
        onTriggered: {
            VoiceActions.notify(root._ringKind === "alarm" ? qsTr("Missed alarm") : qsTr("Missed timer"), root.reply)
            root.close(false)
        }
    }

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
        const clamp01 = (v) => Math.max(0, Math.min(1, v))
        if (it.target === "volume") {
            if (!Audio.available) {
                say(qsTr("I can't change the volume on this phone."), { ok: false })
                return
            }
            switch (it.mode) {
            case "up":
                Audio.muted = false
                if (it.by) Audio.volume = clamp01(Audio.volume + it.by / 100); else Audio.volumeUp()
                break
            case "down":
                if (it.by) Audio.volume = clamp01(Audio.volume - it.by / 100); else Audio.volumeDown()
                break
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
            const step = it.by ? it.by / 100 : 0.2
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
        if (_guardLaunch())
            return
        const q = String(it.query || "")
        ShellState.beginLaunch(id, _launchOrigin())
        AppModel.launchWithUrl(id, "https://duckduckgo.com/?q=" + encodeURIComponent(q))
        say(qsTr("Searching the web for “%1”.").arg(q), { close: true, spoken: qsTr("Searching the web.") })
    }

    // ---------------------------------------------------------------- unlock hand-over and the world around
    Connections {
        target: ShellState
        function onLockedChanged() {
            // Resume only a request whose Unlock button was tapped, and only soon after (parkedExpiry).
            if (ShellState.locked || !root._parked || !root._parkTapped || !ShellState.screenOn)
                return
            const it = Object.assign({}, root._parked, { forceConfirm: true, confirmed: false })
            root._forgetParked()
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
            if (ShellState.screenOn)
                VoiceActions.resumed()      // ring what came due while the screen (and maybe the phone) was off
            if (!ShellState.screenOn) {
                root._forgetParked()
                if (ShellState.voiceOpen)
                    root.close(false)
            }
        }
        function onCallActiveChanged() {
            if (ShellState.callActive) {
                if (root._ringKind !== "")
                    root._deferred = root._deferred.concat([{ kind: root._ringKind, seconds: root._ringSeconds, missed: false }])
                if (ShellState.voiceOpen)
                    root.close(false)
            } else {
                Qt.callLater(root._ringNextDeferred)
            }
        }
        // Another overlay takes over the screen.
        function onCcOpenChanged() { if (ShellState.ccOpen && ShellState.voiceOpen) root.close(false) }
        function onNcOpenChanged() { if (ShellState.ncOpen && ShellState.voiceOpen) root.close(false) }
        function onPowerMenuOpenChanged() { if (ShellState.powerMenuOpen && ShellState.voiceOpen) root.close(false) }
        function onSwitcherOpenChanged() { if (ShellState.switcherOpen && ShellState.voiceOpen) root.close(false) }
    }
}
