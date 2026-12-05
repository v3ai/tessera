import QtQuick
import Tessera.Kit
import "Ringtones.js" as Ringtones

Page {
    id: page
    objectName: "soundPage"
    title: "Sounds & Haptics"

    readonly property string ringtone: PrefsStore.value("sound.ringtone", "pulse", PrefsStore.revision)

    Binding { target: AudioService; property: "watching"; value: page.visible }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Ringer and alerts"
            footer: AudioService.available ? "The volume keys on the side change this too." : "No audio output was found on this device."
            SliderRow {
                objectName: "volumeRow"
                leftGlyph: "sound"
                rightGlyph: "sound"
                stepSize: 0.05
                value: AudioService.volume
                enabled: AudioService.available
                opacity: enabled ? 1 : 0.4
                onMoved: (v) => AudioService.volume = v
            }
        }

        ListSection {
            header: "Sounds"
            SRow {
                objectName: "ringtoneRow"
                glyph: "sound"; tint: KitTheme.pink
                title: "Ringtone"
                value: Ringtones.nameOf(page.ringtone)
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("RingtonePage.qml"))
            }
        }

        ListSection {
            header: "System"
            ListRow {
                objectName: "keyboardClicks"
                title: "Keyboard Clicks"
                showSwitch: true
                checked: PrefsStore.value("sound.keyboardClicks", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("sound.keyboardClicks", on)
            }
            ListRow {
                objectName: "keyboardHaptics"
                visible: KitDevice.hasHaptics
                title: "Keyboard Haptics"
                showSwitch: true
                checked: PrefsStore.value("keyboard.haptics", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("keyboard.haptics", on)
            }
            ListRow {
                objectName: "lockSound"
                title: "Lock Sound"
                showSwitch: true
                checked: PrefsStore.value("sound.lockSound", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("sound.lockSound", on)
            }
        }

        ListSection {
            header: "Haptics"
            // No vibration motor: the section explains instead of offering a switch that does nothing.
            footer: KitDevice.hasHaptics ? "Short vibrations that answer taps, toggles and gestures."
                                         : "This phone has no vibration motor."
            ListRow {
                objectName: "hapticsToggle"
                visible: KitDevice.hasHaptics
                title: "System Haptics"
                showSwitch: true
                checked: PrefsStore.value("sound.haptics", true, PrefsStore.revision)
                onToggled: (on) => { PrefsStore.setValue("sound.haptics", on); if (on) KitHaptics.impact(KitHaptics.Medium) }
            }
        }
    }
}
