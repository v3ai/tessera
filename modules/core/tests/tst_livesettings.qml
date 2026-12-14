// End-to-end: the Settings app edits ~/.config/tessera/{settings.json,shell.conf}; the running shell must
// follow within a second, through the real SettingsStore / ShellState file watchers. ExternalSettings plays
// the Settings app: it only writes the files, never touches the in-process singletons.
import QtQuick
import QtTest
import Tessera.Core

TestCase {
    id: tc
    name: "LiveSettings"
    when: windowShown
    width: 100
    height: 100

    // The shell follows within ~50 ms when idle (watcher debounce); a full parallel ctest run on a
    // loaded machine can delay the file-watcher round trip past a second, so allow three.
    readonly property int within: 3000 * Session.timeoutScale

    // What is in shell.conf right now, as text ("true" / "false").
    function conf(key) { return String(ExternalSettings.readShellConf(key)) }

    function init() {
        ShellState.reset()
        Haptics.enabled = true
        verify(ExternalSettings.begin())
    }
    function cleanup() {
        ExternalSettings.end()
        ShellState.reset()
        Haptics.enabled = true
    }

    // ---------------------------------------------------------------- shell.conf
    function test_appearance_dark_light() {
        ShellState.appearanceMode = "light"
        ExternalSettings.writeShellConf("appearanceMode", "dark")
        ExternalSettings.writeShellConf("darkMode", true)
        tryVerify(() => ShellState.darkMode === true, within)
        compare(ShellState.appearanceMode, "dark")
        verify(Theme.dark)
        ExternalSettings.writeShellConf("appearanceMode", "light")
        ExternalSettings.writeShellConf("darkMode", false)
        tryVerify(() => ShellState.darkMode === false, within)
        compare(ShellState.appearanceMode, "light")
    }

    function test_appearance_mode_alone_derives_dark() {
        // A writer that only changes the mode still flips the theme (as setting the property would).
        ExternalSettings.writeShellConf("appearanceMode", "dark")
        tryVerify(() => ShellState.darkMode === true, within)
    }

    function test_appearance_auto_follows_schedule() {
        ExternalSettings.writeShellConf("appearanceMode", "auto")
        tryCompare(ShellState, "appearanceMode", "auto", within)
        // Frozen clock is 10:30 in tests: daytime.
        tryCompare(ShellState, "darkMode", false, within)
    }

    function test_dnd_lowpower_reducemotion_roundtrip() {
        ExternalSettings.writeShellConf("doNotDisturb", true)
        tryCompare(ShellState, "doNotDisturb", true, within)
        ExternalSettings.writeShellConf("lowPowerMode", true)
        tryCompare(ShellState, "lowPowerMode", true, within)
        ExternalSettings.writeShellConf("reduceMotion", true)
        tryCompare(ShellState, "reduceMotion", true, within)
        verify(Motion.reduced)
        ExternalSettings.writeShellConf("doNotDisturb", false)
        ExternalSettings.writeShellConf("lowPowerMode", false)
        ExternalSettings.writeShellConf("reduceMotion", false)
        tryCompare(ShellState, "doNotDisturb", false, within)
        tryCompare(ShellState, "lowPowerMode", false, within)
        tryCompare(ShellState, "reduceMotion", false, within)
    }

    // Control Center toggles flow back to the file (Settings shows the truth) and do not revert the
    // keys Settings wrote earlier.
    function test_shell_changes_flow_back_without_reverting_others() {
        ExternalSettings.writeShellConf("reduceMotion", true)
        tryCompare(ShellState, "reduceMotion", true, within)
        ShellState.doNotDisturb = true
        ShellState.lowPowerMode = true
        ShellState.darkMode = true
        ShellState.rotationLocked = true
        tryVerify(() => conf("doNotDisturb") === "true", within)
        compare(conf("lowPowerMode"), "true")
        compare(conf("darkMode"), "true")
        compare(conf("rotationLocked"), "true")
        compare(conf("reduceMotion"), "true")
        // Settings flips one of them while the shell toggles another: both stick.
        ExternalSettings.writeShellConf("lowPowerMode", false)
        ShellState.doNotDisturb = false
        tryCompare(ShellState, "lowPowerMode", false, within)
        tryVerify(() => conf("doNotDisturb") === "false", within)
        compare(ShellState.reduceMotion, true)
        compare(conf("lowPowerMode"), "false")
    }

    // ---------------------------------------------------------------- settings.json
    function test_haptics() {
        ExternalSettings.writeJson("sound.haptics", false)
        tryCompare(Haptics, "enabled", false, within)
        compare(LiveSettings.hapticsEnabled, false)
        ExternalSettings.writeJson("sound.haptics", true)
        tryCompare(Haptics, "enabled", true, within)
    }

    function test_text_size_scales_theme() {
        const base = Theme.body.pixelSize
        compare(base, 17)
        ExternalSettings.writeJson("display.textSize", 6)
        tryVerify(() => Theme.body.pixelSize > base, within)
        compare(Theme.body.pixelSize, 23)   // xxxLarge in the text-size table
        compare(LiveSettings.textSize, 6)
        ExternalSettings.writeJson("display.textSize", 0)
        tryVerify(() => Theme.body.pixelSize < base, within)
        ExternalSettings.writeJson("display.textSize", 3)
        tryCompare(Theme.body, "pixelSize", base, within)
    }

    // keyboard K12: the keyboard keys of spec 2.23 apply live.
    function test_keyboard_keys() {
        const keys = {
            "keyboard.autoCapitalization": "keyboardAutoCapitalization",
            "keyboard.autoCorrection": "keyboardAutoCorrection",
            "keyboard.predictive": "keyboardPredictive",
            "keyboard.capsLock": "keyboardCapsLock",
            "keyboard.periodShortcut": "keyboardPeriodShortcut",
            "keyboard.smartPunctuation": "keyboardSmartPunctuation",
            "keyboard.characterPreview": "keyboardCharacterPreview",
            "keyboard.slideToType": "keyboardSlideToType",
            "sound.keyboardHaptics": "keyboardHaptics"
        }
        compare(LiveSettings.keyboardHaptics, false)     // off by default
        compare(LiveSettings.keyboardAutoCapitalization, true)
        for (const k in keys) {
            const prop = keys[k]
            const was = LiveSettings[prop]
            ExternalSettings.writeJson(k, !was)
            tryCompare(LiveSettings, prop, !was, within)
            ExternalSettings.writeJson(k, was)
            tryCompare(LiveSettings, prop, was, within)
        }
        compare(Motion.keyboard.response, 0.38)
        compare(Motion.keyboard.dampingFraction, 1.0)
    }

    function test_bold_text() {
        compare(Theme.body.weight, Font.Normal)
        ExternalSettings.writeJson("accessibility.boldText", true)
        tryVerify(() => Theme.body.weight >= Font.DemiBold, within)
        ExternalSettings.writeJson("accessibility.boldText", false)
        tryCompare(Theme.body, "weight", Font.Normal, within)
    }

    function test_reduce_transparency() {
        ExternalSettings.writeJson("accessibility.reduceTransparency", true)
        tryCompare(LiveSettings, "reduceTransparency", true, within)
        ExternalSettings.writeJson("accessibility.reduceTransparency", false)
        tryCompare(LiveSettings, "reduceTransparency", false, within)
    }

    // Blur Quality: efficient by default, "full" and "efficient" accepted, anything else is efficient.
    // The Theme blur tokens and Material's snapshot mode follow it.
    function test_blur_quality() {
        const m = createTemporaryQmlObject(
            "import QtQuick; import Tessera.Core; Material { width: 80; height: 40 }", tc)
        const plain = createTemporaryQmlObject("import QtQuick; Item { width: 10; height: 10 }", tc)
        compare(LiveSettings.blurQuality, "efficient")
        verify(Theme.blurEfficient)
        compare(Theme.blurTexScale, 0.5)
        compare(Theme.blurTexSize(393, 851), Qt.size(197, 426))
        // the blur passes run on a proxy: 1 texel per point at the screen's pixel ratio (no proxy at
        // 1x); blurMax for it keeps full's look (scaled radius times the fitted gain)
        const dpr = Math.max(1, Screen.devicePixelRatio)
        compare(Theme.blurProxyScale, Math.min(1, 1 / dpr), 1e-9)
        if (dpr > 1)
            compare(Theme.blurProxyMax(64), 64 / dpr * Theme.blurProxyGain, 1e-9)
        else
            compare(Theme.blurProxyMax(64), 64)
        verify(Theme.blurProxyGain > 1)
        verify(Theme.blurSnapshot)
        const under = Backdrops.underlay
        Backdrops.underlay = plain
        m.source = plain
        verify(m.snapshot)                      // the underlay is a snapshot in efficient mode...
        m.source = tc
        verify(!m.snapshot)                     // ...other sources stay live
        m.source = plain
        ExternalSettings.writeJson("display.blurQuality", "full")
        tryCompare(LiveSettings, "blurQuality", "full", within)
        compare(Theme.blurTexScale, 1)
        compare(Theme.blurMax, 64)
        compare(Theme.blurProxyScale, 1)
        compare(Theme.blurTexSize(393, 851), Qt.size(393, 851))
        verify(!Theme.blurSnapshot)
        verify(!m.snapshot)                     // Full keeps today's live capture
        ExternalSettings.writeJson("display.blurQuality", "bogus")
        tryCompare(LiveSettings, "blurQuality", "efficient", within)
        ExternalSettings.writeJson("display.blurQuality", "full")
        tryCompare(LiveSettings, "blurQuality", "full", within)
        ExternalSettings.writeJson("display.blurQuality", "efficient")
        tryCompare(LiveSettings, "blurQuality", "efficient", within)
        Backdrops.underlay = under
    }

    // developer.showTouches: off by default, live.
    function test_show_touches() {
        compare(LiveSettings.showTouches, false)
        ExternalSettings.writeJson("developer.showTouches", true)
        tryCompare(LiveSettings, "showTouches", true, within)
        ExternalSettings.writeJson("developer.showTouches", false)
        tryCompare(LiveSettings, "showTouches", false, within)
    }

    // developer.perfOverlay: off by default, live.
    function test_perf_overlay() {
        compare(LiveSettings.perfOverlay, false)
        ExternalSettings.writeJson("developer.perfOverlay", true)
        tryCompare(LiveSettings, "perfOverlay", true, within)
        ExternalSettings.writeJson("developer.perfOverlay", false)
        tryCompare(LiveSettings, "perfOverlay", false, within)
    }

    // voice.*: Vera options, defaults and live updates.
    function test_voice_options() {
        compare(LiveSettings.voiceEnabled, false)
        compare(LiveSettings.voiceWakeWord, true)
        compare(LiveSettings.voicePressPower, true)
        compare(LiveSettings.voiceWhenLocked, true)
        compare(LiveSettings.voiceSpeakReplies, "silent")
        ExternalSettings.writeJson("voice.enabled", true)
        tryCompare(LiveSettings, "voiceEnabled", true, within)
        ExternalSettings.writeJson("voice.pressPower", false)
        tryCompare(LiveSettings, "voicePressPower", false, within)
        ExternalSettings.writeJson("voice.wakeWord", false)
        tryCompare(LiveSettings, "voiceWakeWord", false, within)
        ExternalSettings.writeJson("voice.speakReplies", "never")
        tryCompare(LiveSettings, "voiceSpeakReplies", "never", within)
        ExternalSettings.writeJson("voice.speakReplies", "bogus")
        tryCompare(LiveSettings, "voiceSpeakReplies", "silent", within)
        ExternalSettings.writeJson("voice.whenLocked", false)
        tryCompare(LiveSettings, "voiceWhenLocked", false, within)
    }

    function test_use24h() {
        ExternalSettings.writeJson("datetime.use24h", false)
        tryCompare(Clock, "use24h", false, within)
        ExternalSettings.writeJson("datetime.use24h", true)
        tryCompare(Clock, "use24h", true, within)
    }

    function test_locale() {
        ExternalSettings.writeJson("locale", "de-DE")
        tryCompare(Session, "locale", "de-DE", within)
        ExternalSettings.writeJson("locale", "en-US")
        tryCompare(Session, "locale", "en-US", within)
    }

    function test_auto_lock_value() {
        compare(LiveSettings.autoLockSeconds, 120)          // default: 2 minutes
        ExternalSettings.writeJson("display.autoLock", 30)
        tryCompare(LiveSettings, "autoLockSeconds", 30, within)
        ExternalSettings.writeJson("display.autoLock", 0)
        tryCompare(LiveSettings, "autoLockSeconds", 0, within)
    }

    function test_sound_keys() {
        compare(LiveSettings.keyboardClicks, false)      // click sounds are opt-in
        ExternalSettings.writeJson("sound.keyboardClicks", true)
        ExternalSettings.writeJson("sound.lockSound", false)
        ExternalSettings.writeJson("sound.ringtone", "ripple")
        tryCompare(LiveSettings, "keyboardClicks", true, within)
        tryCompare(LiveSettings, "lockSound", false, within)
        tryCompare(LiveSettings, "ringtone", "ripple", within)
    }

    function test_home_options() {
        ExternalSettings.writeJson("home.newApps", "library")
        ExternalSettings.writeJson("home.labels", false)
        ExternalSettings.writeJson("home.badges", false)
        ExternalSettings.writeJson("home.suggestions", false)
        tryCompare(LiveSettings, "newAppsToHome", false, within)
        tryCompare(LiveSettings, "homeLabels", false, within)
        tryCompare(LiveSettings, "homeBadges", false, within)
        tryCompare(LiveSettings, "homeSuggestions", false, within)
    }

    function test_notification_prefs() {
        ExternalSettings.writeJson("notifications.apps", { "org.tessera.Notes": { allow: false, banners: true, sounds: false } })
        ExternalSettings.writeJson("notifications.previews", false)
        tryCompare(LiveSettings, "notificationPreviews", false, within)
        const p = LiveSettings.notificationPrefs("org.tessera.Notes")
        compare(p.allow, false)
        compare(p.banners, true)
        compare(p.sounds, false)
        compare(LiveSettings.notificationPrefs("org.tessera.Other").allow, true)
    }

    // Focus schedule: 10:30 is inside 9..12, outside 22..7.
    function test_focus_schedule_turns_dnd_on_inside_window() {
        ExternalSettings.writeJson("focus.fromHour", 9)
        ExternalSettings.writeJson("focus.toHour", 12)
        ExternalSettings.writeJson("focus.scheduled", true)
        tryCompare(ShellState, "doNotDisturb", true, within)
        compare(LiveSettings.focusScheduled, true)
    }

    function test_focus_schedule_outside_window_leaves_manual_dnd() {
        ShellState.doNotDisturb = true
        ExternalSettings.writeJson("focus.fromHour", 22)
        ExternalSettings.writeJson("focus.toHour", 7)
        ExternalSettings.writeJson("focus.scheduled", true)
        tryCompare(LiveSettings, "focusScheduled", true, within)
        wait(100)
        compare(ShellState.doNotDisturb, true)
    }

    function test_focus_option_change_leaves_manual_dnd_off_inside_window() {
        ExternalSettings.writeJson("focus.fromHour", 9)
        ExternalSettings.writeJson("focus.toHour", 12)
        ExternalSettings.writeJson("focus.scheduled", true)
        tryCompare(ShellState, "doNotDisturb", true, within)
        ShellState.doNotDisturb = false             // the user switches it off inside the window
        ExternalSettings.writeJson("focus.allowCalls", 2)
        tryCompare(LiveSettings, "focusAllowCalls", 2, within)
        ExternalSettings.writeJson("focus.repeatCalls", false)
        tryCompare(LiveSettings, "focusRepeatCalls", false, within)
        wait(100)
        compare(ShellState.doNotDisturb, false)
    }

    function test_control_center_style_dark_toggle_keeps_appearance_mode_in_step() {
        ShellState.appearanceMode = "light"
        ShellState.darkMode = true                  // the Control Center tile
        compare(ShellState.appearanceMode, "dark")
        tryVerify(() => conf("appearanceMode") === "dark", within)
        ShellState.darkMode = false
        compare(ShellState.appearanceMode, "light")
        tryVerify(() => conf("appearanceMode") === "light", within)
        ShellState.appearanceMode = "auto"
        ShellState.darkMode = !ShellState.darkMode  // auto keeps following the schedule
        compare(ShellState.appearanceMode, "auto")
    }

    function test_focus_options() {
        ExternalSettings.writeJson("focus.allowCalls", 2)
        ExternalSettings.writeJson("focus.repeatCalls", false)
        tryCompare(LiveSettings, "focusAllowCalls", 2, within)
        compare(LiveSettings.focusRepeatCalls, false)
    }

    function test_reset_launch_history() {
        ExternalSettings.writeJson("usage", { "org.tessera.test": { count: 5, last: 1700000000000 } })
        tryVerify(() => AppModel.launchCount("org.tessera.test") === 5, within)
        // Settings > Home Screen > Reset Launch History
        ExternalSettings.removeJson("usage")
        tryVerify(() => AppModel.launchCount("org.tessera.test") === 0, within)
    }

    // Efficient blur snapshots the underlay: a change behind an open veil (here the Home Screen
    // page) re-captures it once, Theme.blurSettleMs after the last change; nothing while no
    // veil uses the underlay.
    SignalSpy { id: invalidatedSpy; target: Backdrops; signalName: "underlayInvalidated" }
    function test_underlaySnapshotRefreshesAfterChanges() {
        verify(Theme.blurSnapshot)
        const users = Backdrops.underlayUsers
        try {
            Backdrops.underlayUsers = 1
            invalidatedSpy.clear()
            ShellState.homePage = 1
            ShellState.homePage = 2        // a burst of changes: one refresh
            compare(invalidatedSpy.count, 0)
            tryCompare(invalidatedSpy, "count", 1, Theme.blurSettleMs + 1000)
            wait(Theme.blurSettleMs + 100)
            compare(invalidatedSpy.count, 1)

            Backdrops.underlayUsers = 0
            invalidatedSpy.clear()
            ShellState.homePage = 0
            wait(Theme.blurSettleMs + 200)
            compare(invalidatedSpy.count, 0)
        } finally {
            Backdrops.underlayUsers = users
        }
    }

    // A snapshot (or live: false) capture is only drawn again when asked: a veil that shows again, gets
    // another source, or hears of a change behind it grabs again (`grabSerial`), so it never shows
    // the picture from the last time it was open. Hidden veils ask for nothing.
    function test_veilGrabsAgainWhenItShows() {
        const plain = createTemporaryQmlObject("import QtQuick; Item { width: 100; height: 100 }", tc)
        const other = createTemporaryQmlObject("import QtQuick; Item { width: 100; height: 100 }", tc)
        const wasVisible = tc.visible
        tc.visible = true       // Material.visible follows the ancestors
        const under = Backdrops.underlay
        Backdrops.underlay = plain
        try {
            const m = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { width: 80; height: 40; visible: false }", tc)
            m.source = plain
            verify(m.snapshot)
            verify(m.grabsOnce)
            const n0 = m.grabSerial
            Backdrops.invalidateUnderlay()
            compare(m.grabSerial, n0, "nothing while hidden")
            m.visible = true
            compare(m.grabSerial, n0 + 1, "shows: grab")
            m.visible = false
            m.visible = true
            compare(m.grabSerial, n0 + 2, "shows again: grab again")
            Backdrops.invalidateUnderlay()
            compare(m.grabSerial, n0 + 3, "change behind the veil: grab")
            m.source = other
            verify(!m.snapshot)
            verify(!m.grabsOnce, "a live source needs no grabs")
            compare(m.grabSerial, n0 + 3)
            m.live = false
            verify(m.grabsOnce)
            m.visible = false
            m.visible = true
            compare(m.grabSerial, n0 + 4, "live: false grabs when it shows")
            m.source = plain
            compare(m.grabSerial, n0 + 5, "a new source is grabbed")
            m.refresh()
            compare(m.grabSerial, n0 + 6)
            m.destroy()
        } finally {
            Backdrops.underlay = under
            tc.visible = wasVisible
        }
    }

    // A veil that stays open also shows what an appearance change did to the screen behind it:
    // the dark/light switch asks the underlay to be captured again once the crossfade is over.
    function test_appearanceChangeInvalidatesTheUnderlay() {
        const users = Backdrops.underlayUsers
        const dark = ShellState.darkMode
        try {
            Backdrops.underlayUsers = 1
            invalidatedSpy.clear()
            ShellState.darkMode = !dark
            compare(invalidatedSpy.count, 0, "not before the crossfade")
            tryCompare(invalidatedSpy, "count", 1, 3000)
        } finally {
            Backdrops.underlayUsers = users
            ShellState.darkMode = dark
        }
    }
}
