import QtQuick
import Tessera.Kit

// Vera: the voice assistant. Hold the power button or say "Hey Vera". Stored as voice.wakeWord,
// voice.pressPower (both default on), voice.speakReplies ("always" | "silent" | "never", default
// silent) and voice.whenLocked (default on); the shell (modules/voice, LiveSettings) follows live.
Page {
    id: page
    objectName: "veraPage"
    title: "Vera"

    readonly property string speakReplies: PrefsStore.value("voice.speakReplies", "silent", PrefsStore.revision)
    function repliesText(v) { return v === "always" ? "Always" : v === "never" ? "Never" : "Not in Silent Mode" }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Ask Vera"
            footer: "Say “Hey Vera” and ask for something: open an app, call or text someone, set a timer, turn the "
                    + "flashlight on. Vera only listens for the phrase while the screen is on."
            SRow {
                objectName: "wakeWordRow"
                glyph: "vera"; tint: KitTheme.indigo
                title: "Listen for “Hey Vera”"
                showSwitch: true
                checked: PrefsStore.value("voice.wakeWord", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("voice.wakeWord", on)
            }
            SRow {
                objectName: "pressPowerRow"
                glyph: "power"; tint: KitTheme.gray
                title: "Press and Hold Power"
                subtitle: "for Vera"
                showSwitch: true
                checked: PrefsStore.value("voice.pressPower", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("voice.pressPower", on)
            }
        }

        ListSection {
            footer: PrefsStore.value("voice.pressPower", true, PrefsStore.revision)
                    ? "The power menu opens when you hold the power and volume up buttons together."
                    : "Holding the power button opens the power menu."
            SRow {
                objectName: "voiceRepliesRow"
                glyph: "sound"; tint: KitTheme.pink
                title: "Voice Replies"
                value: page.repliesText(page.speakReplies)
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("VoiceRepliesPage.qml"))
            }
        }

        ListSection {
            footer: "While the phone is locked Vera only does harmless things such as timers, the flashlight, volume and the time. "
                    + "For messages, calls and apps she asks you to unlock first."
            SRow {
                objectName: "whenLockedRow"
                glyph: "lock"; tint: KitTheme.green
                title: "Allow Vera When Locked"
                showSwitch: true
                checked: PrefsStore.value("voice.whenLocked", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("voice.whenLocked", on)
            }
        }

        ListSection {
            footer: "Everything stays on this phone: Vera listens, understands and speaks here. Nothing you say is sent to a server, "
                    + "and no recording is kept."
        }
    }
}
