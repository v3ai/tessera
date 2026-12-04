import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "blurQualityPage"
    largeTitle: false
    title: "Blur Quality"

    // "efficient" (default) | "full"
    readonly property string current: PrefsStore.value("display.blurQuality", "efficient", PrefsStore.revision) === "full" ? "full" : "efficient"
    readonly property var options: [
        { key: "efficient", text: "Efficient" }, { key: "full", text: "Full" }
    ]

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            footer: "Efficient is smoother on phones and saves battery. Full looks slightly richer. Reduce Transparency turns the blur off."
            Repeater {
                model: page.options
                delegate: ListRow {
                    required property var modelData
                    objectName: "blur-" + modelData.key
                    title: modelData.text
                    checkmark: page.current === modelData.key
                    onClicked: { PrefsStore.setValue("display.blurQuality", modelData.key); KitHaptics.selection() }
                }
            }
        }
    }
}
