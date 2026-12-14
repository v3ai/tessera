import QtQuick
import Tessera.Kit

// Home Screen & App Library > Icon Pack: Vera's own icons or an installed pack (tap to use it, swipe
// to delete it), and a field that adds a pack from a GitHub project (docs/ICON-PACKS.md). A pack that
// was just added is in use at once; the Home Screen follows live.
Page {
    id: page
    objectName: "iconPacksPage"
    title: "Icon Pack"

    readonly property string ownIcon: AppCatalog.icon("org.tessera.Phone")

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            SRow {
                objectName: "iconpack-vera"
                title: "Vera"
                iconSource: page.ownIcon !== "" ? "file://" + page.ownIcon : ""
                letter: page.ownIcon !== "" ? "" : "V"
                tint: page.ownIcon !== "" ? KitTheme.groupedRowBackground : KitTheme.indigo
                checkmark: IconPackService.current === ""
                onClicked: IconPackService.choose("")
            }
            Repeater {
                model: IconPackService.packs
                delegate: SwipeActions {
                    id: pack
                    required property var modelData
                    objectName: "iconpack-" + modelData.name
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: IconPackService.remove(pack.modelData.id)
                    SRow {
                        objectName: "packRow"
                        title: pack.modelData.name
                        subtitle: pack.modelData.count + " icons"
                        iconSource: pack.modelData.previews.length > 0 ? pack.modelData.previews[0] : ""
                        letter: pack.modelData.previews.length > 0 ? "" : pack.modelData.name.charAt(0).toUpperCase()
                        tint: pack.modelData.previews.length > 0 ? KitTheme.groupedRowBackground : KitTheme.indigo
                        checkmark: IconPackService.current === pack.modelData.id
                        onClicked: IconPackService.choose(pack.modelData.id)
                    }
                }
            }
        }

        Hint {
            objectName: "packsHint"
            visible: IconPackService.packs.length > 0
            mode: "footer"
            text: "Apps a pack has no icon for keep their own. Swipe a pack to delete it."
        }

        ListSection {
            header: "Add an icon pack"
            FieldRow {
                id: field
                objectName: "packField"
                placeholder: "owner/name"
                code: true
                onAccepted: IconPackService.install(field.text)
            }
            ButtonRow {
                objectName: "packButton"
                text: IconPackService.busy ? "Cancel Download" : "Download and Use"
                enabled: IconPackService.busy || field.text.trim() !== ""
                onClicked: IconPackService.busy ? IconPackService.cancel() : IconPackService.install(field.text)
                Spinner {
                    visible: IconPackService.busy
                    running: visible
                }
            }
        }
        Hint {
            objectName: "packError"
            visible: IconPackService.error !== ""
            mode: "footer"
            color: KitTheme.red
            text: IconPackService.error
        }
        Hint {
            mode: IconPackService.error !== "" ? "plain" : "footer"
            text: "Type the GitHub address of an icon pack. Packs made for Android launchers work too. "
                  + "Icons belong to whoever made them: check that you may use them."
        }
    }
}
