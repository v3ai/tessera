// LanguagePage — language and region pickers (persisted in the store).
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_language"
    title: qsTr("Language & Region")
    subtitle: qsTr("Choose how Tessera shows text, dates and numbers.")
    readonly property var store: assistant.store

    Flickable {
        id: flick
        objectName: "languageList"
        anchors.fill: parent // the page's content area
        contentWidth: width
        contentHeight: column.height + Theme.spacing.l
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
            id: column
            x: Theme.margin + Theme.spacing.s
            width: flick.width - x * 2
            spacing: Theme.spacing.xl

            SetupGroup {
                header: qsTr("Language")
                width: parent.width
                Repeater {
                    model: page.store.languages
                    SetupRow {
                        required property var modelData
                        required property int index
                        objectName: "lang_" + modelData.code
                        text: modelData.name
                        checked: page.store.language === modelData.code
                        last: index === page.store.languages.length - 1
                        onClicked: {
                            Haptics.selection()
                            page.store.language = modelData.code
                        }
                    }
                }
            }
            SetupGroup {
                header: qsTr("Country or Region")
                width: parent.width
                Repeater {
                    model: page.store.regions
                    SetupRow {
                        required property var modelData
                        required property int index
                        objectName: "region_" + modelData.code
                        text: modelData.name
                        checked: page.store.region === modelData.code
                        last: index === page.store.regions.length - 1
                        onClicked: {
                            Haptics.selection()
                            page.store.region = modelData.code
                        }
                    }
                }
            }
        }
    }
    onPrimaryClicked: assistant.next()
}
