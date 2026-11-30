import QtQuick
import Tessera.Kit
import "Ringtones.js" as Ringtones

Page {
    id: page
    objectName: "ringtonePage"
    largeTitle: false
    title: "Ringtone"

    readonly property string current: PrefsStore.value("sound.ringtone", "pulse", PrefsStore.revision)

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Ringtones"
            footer: "Tone previews are not available yet."
            Repeater {
                model: Ringtones.tones
                delegate: ListRow {
                    required property var modelData
                    objectName: "tone-" + modelData.id
                    title: modelData.name
                    checkmark: page.current === modelData.id
                    onClicked: { PrefsStore.setValue("sound.ringtone", modelData.id); KitHaptics.selection() }
                }
            }
        }
    }
}
