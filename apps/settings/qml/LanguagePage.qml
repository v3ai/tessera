import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "languagePage"
    title: "Language & Region"

    // Same fallback as the shell's Session.restoreLocale: setup.language[-setup.region] until a locale is chosen.
    readonly property string setupTag: {
        const lang = PrefsStore.value("setup.language", "", PrefsStore.revision)
        const region = PrefsStore.value("setup.region", "", PrefsStore.revision)
        return lang === "" ? "" : (region === "" ? lang : lang + "-" + region)
    }
    readonly property string current: PrefsStore.value("locale", setupTag !== "" ? setupTag : "en-US", PrefsStore.revision)
    readonly property var locales: [
        { tag: "en-US", name: "English", region: "United States" },
        { tag: "en-GB", name: "English", region: "United Kingdom" },
        { tag: "de-DE", name: "Deutsch", region: "Deutschland" },
        { tag: "fr-FR", name: "Français", region: "France" },
        { tag: "nl-NL", name: "Nederlands", region: "Nederland" },
        { tag: "es-ES", name: "Español", region: "España" },
        { tag: "it-IT", name: "Italiano", region: "Italia" },
        { tag: "pt-PT", name: "Português", region: "Portugal" },
        { tag: "sv-SE", name: "Svenska", region: "Sverige" },
        { tag: "pl-PL", name: "Polski", region: "Polska" }
    ]

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Preferred language and region"
            footer: "The shell applies the new language and number formats when it next starts."
            Repeater {
                model: page.locales
                delegate: ListRow {
                    required property var modelData
                    objectName: "locale-" + modelData.tag
                    title: modelData.name
                    subtitle: modelData.region
                    checkmark: page.current === modelData.tag
                    onClicked: { PrefsStore.setValue("locale", modelData.tag); KitHaptics.selection() }
                }
            }
        }
    }
}
