import QtQuick
import Tessera.Kit

// General > Keyboard: the on-screen keyboard's typing aids. Each switch writes its `keyboard.*`
// key in settings.json; the keyboard module applies them live (docs/specs/keyboard.md 2.23).
Page {
    id: page
    objectName: "keyboardPage"
    title: "Keyboard"

    readonly property var options: [
        { key: "autoCapitalization", title: "Auto-Capitalisation" },
        { key: "autoCorrection", title: "Auto-Correction" },
        { key: "checkSpelling", title: "Check Spelling" },
        { key: "capsLock", title: "Enable Caps Lock" },
        { key: "predictive", title: "Predictive" },
        { key: "smartPunctuation", title: "Smart Punctuation" },
        { key: "characterPreview", title: "Character Preview" },
        { key: "periodShortcut", title: "“.” Shortcut" }
    ]

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "All Keyboards"
            footer: "Double-tapping the space bar inserts a full stop followed by a space."
            Repeater {
                model: page.options
                delegate: ListRow {
                    required property var modelData
                    objectName: "kb-" + modelData.key
                    title: modelData.title
                    showSwitch: true
                    checked: PrefsStore.value("keyboard." + modelData.key, true, PrefsStore.revision)
                    onToggled: (on) => PrefsStore.setValue("keyboard." + modelData.key, on)
                }
            }
        }

        ListSection {
            header: "Feedback"
            footer: "Sounds & Haptics has the same switches."
            ListRow {
                objectName: "kb-clicks"
                title: "Keyboard Clicks"
                showSwitch: true
                checked: PrefsStore.value("sound.keyboardClicks", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("sound.keyboardClicks", on)
            }
            ListRow {
                objectName: "kb-haptics"
                title: "Keyboard Haptics"
                showSwitch: true
                checked: PrefsStore.value("keyboard.haptics", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("keyboard.haptics", on)
            }
        }
    }
}
