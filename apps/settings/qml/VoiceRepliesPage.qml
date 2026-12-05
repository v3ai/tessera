import QtQuick
import Tessera.Kit

// Voice Replies: when Vera speaks her answers aloud. voice.speakReplies = "always" | "silent" | "never".
Page {
    id: page
    objectName: "voiceRepliesPage"
    largeTitle: false
    title: "Voice Replies"

    readonly property string current: {
        const v = PrefsStore.value("voice.speakReplies", "silent", PrefsStore.revision)
        return v === "always" || v === "never" ? v : "silent"
    }
    readonly property var options: [
        { key: "always", text: "Always" }, { key: "silent", text: "Not in Silent Mode" }, { key: "never", text: "Never" }
    ]

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            footer: "Vera always shows her answer on screen. Silent Mode is the ringer switch in Control Center and Sounds & Haptics."
            Repeater {
                model: page.options
                delegate: ListRow {
                    required property var modelData
                    objectName: "voicereplies-" + modelData.key
                    title: modelData.text
                    checkmark: page.current === modelData.key
                    onClicked: { PrefsStore.setValue("voice.speakReplies", modelData.key); KitHaptics.selection() }
                }
            }
        }
    }
}
