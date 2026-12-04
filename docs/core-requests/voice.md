# Core requests from voice (Vera)

## 1. Clock API: create and cancel alarms and timers from another process

Vera keeps her own timers and alarms (`VoiceActions`, saved in `voice.timers`, rung through her overlay)
because the Clock app has no entry point for other processes: alarms live in
`$XDG_DATA_HOME/tessera-app-clock/clock.json` and the systemd user units are written only by the running
app. Consequences: they are not listed in Clock, they ring only while the shell runs and is awake (a
suspended phone is not woken), and "what alarms do I have" cannot be answered from Clock.

Proposed (apps/clock owner): a small D-Bus API on `org.tessera.Clock` (the name it already owns):
`AddAlarm(hour, minute, repeat_mask, label) -> id`, `AddTimer(seconds, label) -> id`,
`Cancel(id)`, `List() -> a(sska{sv})`, plus `--add-alarm=HH:MM` / `--add-timer=SECONDS` command-line
equivalents that start the app headless, write `clock.json` and the systemd units, and exit. With that,
Vera would create real Clock alarms (surviving suspend through the Clock's units) and drop her own.

## 2. Idle inhibit from a QML module

While the overlay is up (listening, answering, ringing an alarm) the locked 10 s idle timeout must not
blank the screen. `PowerController.inhibitIdle()` is the right call but `power` is not a dependency of
`voice`, so `PowerLayer.qml` (which Vera is allowed to touch for the power long press) holds one counted
inhibit while `ShellState.voiceOpen`. A core-level `ShellState.keepAwake` counter (or a `Registry` object
for the inhibitor) would remove that coupling.

## 3. Tokens

`modules/voice/qml/VeraTokens.qml` holds local tokens. Wanted in core:

| Local token | Value | Wanted as |
|-------------|-------|-----------|
| `scrim` | black at 0.38 | `Theme.scrim` (a dimming veil behind full-screen overlays; power has its own 0.45) |
| `dwellMs` | 6000 | `Motion.dwell` (how long a transient answer stays up) |
| `ringHapticMs` | 1400 | `Haptics` repeating pattern for ringing alerts |
| `edgeStrip` | 24 | `Theme.bottomEdgeStrip` (the strip every overlay leaves to the home gesture) |
| `orbSize`, `orbCore`, `swipeDismiss`, `slideDistance` | 120, 60, 56, 36 | stay local (specific to the orb) |
| `snoozeSeconds` | 540 | shared with the Clock's snooze (9 min) |

## 4. Sound events

There is no shell-level way to play a sound (only haptics through feedbackd). Vera plays her generated ring tone
in-process with a `QAudioSink`. A core `Sound` service
(play a named event, loop until stopped, honour the ringer and `sound.*` settings) would replace both.

## 5. RTC wake for alarms

Vera keeps the phone from suspending while an alarm is due within 12 h (a logind sleep block inhibitor), which
costs battery. A proper fix is a wake from suspend: write the next alarm time to `/sys/class/rtc/rtc0/wakealarm`
(or use `rtcwake`). That file is `root:root 0644`, so the shell (a user session) cannot. Request: a small
privileged helper or a udev rule/group giving the session write access, and a `PowerController` API
`scheduleWake(epochSeconds)` that takes the earliest request from Clock and Vera and releases the inhibitor.
