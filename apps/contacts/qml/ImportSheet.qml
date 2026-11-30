import QtQuick
import Tessera.Kit

// Lists the .vcf files found in the usual folders; tapping one imports its contacts.
Sheet {
    id: sheet
    objectName: "importSheet"
    title: "Import Contacts"
    detents: ["medium", "large"]
    property var files: []
    signal finished(int count, string name)

    leading: NavButton {
        text: "Cancel"
        onClicked: sheet.dismiss()
    }

    function openSheet() {
        files = ContactStore.importCandidates()
        present("medium")
    }

    EmptyState {
        objectName: "importEmpty"
        visible: sheet.files.length === 0
        anchors.fill: parent
        iconName: "tray"
        title: "No contact files found"
        message: "Put a .vcf file in Downloads or Documents, then try again."
    }
    InsetGroupedList {
        anchors.fill: parent
        visible: sheet.files.length > 0
        ListSection {
            header: "Found on this device"
            Repeater {
                model: sheet.files
                delegate: ListRow {
                    required property var modelData
                    objectName: "importFile"
                    iconName: "person"
                    iconColor: KitTheme.gray
                    title: modelData.name
                    subtitle: modelData.folder
                    chevron: true
                    onClicked: {
                        const n = ContactStore.importFile(modelData.path)
                        sheet.dismiss()
                        sheet.finished(n, modelData.name)
                    }
                }
            }
        }
    }
}
