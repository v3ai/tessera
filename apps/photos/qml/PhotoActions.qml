// PhotoActions - the sheets every photo screen shares: delete confirmation, "Add to Album",
// "New Album", the share placeholder and a toast. Declare one inside each Page (or the viewer):
//
//   PhotoActions { id: actions; anchors.fill: parent; onTrashed: (paths) => ... }
//   actions.confirmDelete([path]); actions.addToAlbum(paths); actions.share(paths)
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Item {
    id: root

    property var _paths: []
    property string _deleteLabel: ""
    property string _renameId: ""

    Connections {
        target: Library
        function onOperationFailed(message) { root.toast(message) }
    }

    signal trashed(var paths)
    signal albumChosen(string albumId, var paths)
    signal restored(var paths)

    function confirmDelete(paths) {
        _paths = paths
        _deleteLabel = paths.length === 1 ? "Delete Photo" : "Delete " + paths.length + " Photos"
        deleteSheet.present()
    }
    function confirmPurge(paths) {
        _paths = paths
        purgeSheet.title = paths.length === 1 ? "Delete this photo forever?" : "Delete " + paths.length + " photos forever?"
        purgeSheet.present()
    }
    function addToAlbum(paths) {
        _paths = paths
        albumSheet.present("medium")
    }
    function share(paths) {
        _paths = paths
        shareSheet.present("medium")
    }
    function toast(text) {
        toastText.text = text
        toastSpring.snapTo(0)
        toastSpring.animateTo(1, 0)
        toastTimer.restart()
    }
    function rename(albumId) {
        _renameId = albumId
        nameField.text = Library.albumName(albumId)
        newAlbumSheet.present("medium")
        nameField.forceActiveFocus()
    }
    function newAlbum(paths) {
        _paths = paths
        _renameId = ""
        nameField.text = ""
        newAlbumSheet.present("medium")
        nameField.forceActiveFocus()
    }

    // ---------------------------------------------------------------- delete
    ActionSheet {
        id: deleteSheet
        objectName: "deleteSheet"
        anchors.fill: parent
        title: root._paths.length === 1 ? "This photo moves to Recently Deleted for 30 days." : "These photos move to Recently Deleted for 30 days."
        actions: [{ text: root._deleteLabel, destructive: true }]
        onTriggered: {
            const paths = root._paths
            const n = Library.trash(paths)
            if (n === 0) {
                KitHaptics.notification(KitHaptics.Error)
                return
            }
            KitHaptics.notification(KitHaptics.Success)
            root.trashed(paths)
            root.toast(n === 1 ? "Moved to Recently Deleted" : n + " photos moved to Recently Deleted")
        }
    }
    ActionSheet {
        id: purgeSheet
        objectName: "purgeSheet"
        anchors.fill: parent
        message: "This cannot be undone."
        actions: [{ text: "Delete Forever", destructive: true }]
        onTriggered: {
            Library.purge(root._paths)
            KitHaptics.notification(KitHaptics.Warning)
            root.trashed(root._paths)
        }
    }

    // ----------------------------------------------------------------- albums
    Sheet {
        id: albumSheet
        objectName: "albumSheet"
        anchors.fill: parent
        title: "Add to Album"
        leading: NavButton {
            text: "Cancel"
            onClicked: albumSheet.dismiss()
        }
        InsetGroupedList {
            anchors.fill: parent
            ListSection {
                ListRow {
                    objectName: "newAlbumRow"
                    iconName: "plus"
                    iconColor: KitTheme.accent
                    title: "New Album..."
                    onClicked: {
                        albumSheet.dismiss()
                        root.newAlbum(root._paths)
                    }
                }
            }
            ListSection {
                header: Library.albums.length > 0 ? "Albums" : ""
                Repeater {
                    model: Library.albums
                    delegate: ListRow {
                        required property var modelData
                        objectName: "albumPick_" + modelData.id
                        title: modelData.name
                        value: String(modelData.count)
                        onClicked: {
                            Library.addToAlbum(modelData.id, root._paths)
                            albumSheet.dismiss()
                            KitHaptics.notification(KitHaptics.Success)
                            root.albumChosen(modelData.id, root._paths)
                            root.toast("Added to " + modelData.name)
                        }
                    }
                }
            }
        }
    }
    Sheet {
        id: newAlbumSheet
        objectName: "newAlbumSheet"
        anchors.fill: parent
        title: root._renameId !== "" ? "Rename Album" : "New Album"
        leading: NavButton {
            text: "Cancel"
            onClicked: newAlbumSheet.dismiss()
        }
        trailing: NavButton {
            objectName: "createAlbumButton"
            text: root._renameId !== "" ? "Save" : "Create"
            bold: true
            enabled: nameField.text.trim() !== ""
            onClicked: {
                if (root._renameId !== "") {
                    Library.renameAlbum(root._renameId, nameField.text)
                    root._renameId = ""
                    newAlbumSheet.dismiss()
                    return
                }
                const id = Library.createAlbum(nameField.text, root._paths)
                newAlbumSheet.dismiss()
                KitHaptics.notification(KitHaptics.Success)
                root.albumChosen(id, root._paths)
                root.toast("Created " + Library.albumName(id))
            }
        }
        Item {
            anchors.fill: parent
            Rectangle {
                x: KitTheme.insetMargin
                y: KitTheme.spacing.s
                width: parent.width - 2 * KitTheme.insetMargin
                height: 48
                radius: KitTheme.radius.medium + 2
                color: KitTheme.groupedRowBackground
                TextInput {
                    id: nameField
                    objectName: "albumNameField"
                    anchors.fill: parent
                    anchors.leftMargin: KitTheme.margin
                    anchors.rightMargin: KitTheme.margin
                    verticalAlignment: TextInput.AlignVCenter
                    font: KitTheme.body
                    color: KitTheme.label
                    selectionColor: KitTheme.accent
                    clip: true
                    onAccepted: if (text.trim() !== "") newAlbumSheet.trailing.clicked()
                    KitText {
                        visible: nameField.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Album name"
                        color: KitTheme.tertiaryLabel
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ share
    Sheet {
        id: shareSheet
        objectName: "shareSheet"
        anchors.fill: parent
        title: root._paths.length === 1 ? "Share Photo" : "Share " + root._paths.length + " Photos"
        detents: ["medium"]
        leading: NavButton {
            text: "Done"
            bold: true
            onClicked: shareSheet.dismiss()
        }
        InsetGroupedList {
            anchors.fill: parent
            ListSection {
                ListRow {
                    objectName: "shareNearby"
                    iconName: "share"
                    iconColor: KitTheme.blue
                    title: "Send to device"
                    value: "Soon"
                    onClicked: nearbyAlert.present()
                }
                ListRow {
                    objectName: "shareMail"
                    iconName: "mail"
                    iconColor: KitTheme.green
                    title: "Mail"
                    value: "Soon"
                    onClicked: nearbyAlert.present()
                }
                ListRow {
                    objectName: "shareAddAlbum"
                    iconName: "folder"
                    iconColor: KitTheme.orange
                    title: "Add to Album"
                    chevron: true
                    onClicked: {
                        shareSheet.dismiss()
                        albumSheet.present("medium")
                    }
                }
            }
            KitText {
                x: KitTheme.margin + KitTheme.spacing.l
                width: parent.width - 2 * x
                text: "Sending photos to other devices is not available yet."
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }
    }
    Alert {
        id: nearbyAlert
        objectName: "shareAlert"
        anchors.fill: parent
        title: "Sharing is coming soon"
        message: "Photos can't be sent from this device yet. You can still copy them from the Pictures folder."
        actions: [{ text: "OK", bold: true }]
    }

    // ------------------------------------------------------------------ toast
    KitSpring {
        id: toastSpring
        epsilon: 0.0005
        preset: KitMotion.snappy
    }
    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: toastSpring.animateTo(0, 0)
    }
    Rectangle {
        id: toastPill
        objectName: "toast"
        z: 50
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - KitTheme.tabBarHeight - KitTheme.safeBottom - 66 - 10 * (1 - toastSpring.value)
        width: toastText.implicitWidth + 36
        height: 40
        radius: 20
        color: KitTheme.dark ? "#3A3A3C" : "#2B2B2E"
        opacity: KitMotion.clamp(toastSpring.value, 0, 1)
        visible: opacity > 0.01
        KitText {
            id: toastText
            anchors.centerIn: parent
            font.family: KitTheme.fontFamily
            font.pixelSize: 14
            font.weight: Font.Medium
            color: "#FFFFFF"
        }
    }
}
