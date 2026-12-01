// CollectionPage - a grid of one collection: a user album, Favorites, Camera or Recently Deleted.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Page {
    id: page
    objectName: "collectionPage"

    property string source: "album"
    property string albumId: ""
    property string collectionTitle: ""
    readonly property bool isAlbum: source === "album"
    readonly property bool isDeleted: source === "deleted"
    property bool selecting: false
    property string _menuPath: ""

    title: selecting ? (grid.selectionCount === 0 ? "Select Items" : grid.selectionCount + " Selected")
                     : (isAlbum && albumId !== "" && Library.albumName(albumId) !== "" ? Library.albumName(albumId) : collectionTitle)
    // The title must follow a rename.
    readonly property int _rev: Library.revision

    onSelectingChanged: {
        UiHost.tabsHidden = selecting
        if (!selecting)
            grid.clearSelection()
    }
    Component.onDestruction: UiHost.tabsHidden = false

    trailing: Row {
        spacing: 0
        NavButton {
            objectName: "albumMenuButton"
            visible: page.isAlbum && !page.selecting
            iconName: "ellipsis"
            onClicked: albumMenu.present()
        }
        NavButton {
            objectName: "selectButton"
            visible: photos.count > 0
            text: page.selecting ? "Cancel" : "Select"
            bold: page.selecting
            onClicked: page.selecting = !page.selecting
        }
    }

    PhotoModel {
        id: photos
        library: Library
        source: page.source
        albumId: page.albumId
    }

    PhotoGrid {
        id: grid
        objectName: "collectionGrid"
        anchors.fill: parent
        topMargin: page.headerHeight
        bottomInset: page.selecting ? KitTheme.tabBarHeight : 0
        model: photos
        columns: 3
        selecting: page.selecting
        showFavoriteBadge: !page.isDeleted
        showDaysLeft: page.isDeleted
        footerText: photos.count === 0 ? "" : (page.isDeleted ? "Photos are removed for good after 30 days." : photos.count + (photos.count === 1 ? " Photo" : " Photos"))
        Component.onCompleted: placeTimer.start()      // after the Page's own scroll-to-top
        Timer {
            id: placeTimer
            interval: 40
            onTriggered: grid.scrollToEnd()
        }
        onPhotoTapped: (i, path, rect) => UiHost.viewer.open(photos, i, grid, rect)
        onPhotoLongPressed: (i, path, x, y) => {
            page._menuPath = path
            if (page.isDeleted) {
                menu.popupAt(x, y, [{ text: "Recover", icon: "refresh" }, { text: "Delete Forever", icon: "trash", destructive: true }])
            } else {
                menu.popupAt(x, y, [
                    { text: Library.isFavorite(path) ? "Unfavorite" : "Favorite", icon: "heart" },
                    { text: "Share", icon: "share" },
                    page.isAlbum ? { text: "Remove from Album", icon: "minus" } : { text: "Add to Album", icon: "folder" },
                    { text: "Delete", icon: "trash", destructive: true }
                ])
            }
        }
    }

    EmptyState {
        objectName: "emptyCollection"
        anchors.fill: parent
        visible: photos.count === 0
        iconName: page.isDeleted ? "trash" : (page.source === "favorites" ? "heart" : (page.source === "camera" ? "camera" : "folder"))
        title: page.isDeleted ? "Nothing Deleted" : (page.source === "favorites" ? "No Favorites" : (page.source === "camera" ? "No Camera Photos" : "No Photos"))
        message: page.isDeleted ? "Deleted photos stay here for 30 days." : (page.source === "favorites" ? "Tap the heart on a photo to keep it here." : (page.isAlbum ? "Add photos from the Library with Select." : "Photos you take with Camera appear here."))
    }

    SelectionBar {
        objectName: "selectionBar"
        shown: page.selecting
        count: grid.selectionCount
        mode: page.isDeleted ? "deleted" : "library"
        onShareClicked: actions.share(grid.selectedPaths())
        onAlbumClicked: actions.addToAlbum(grid.selectedPaths())
        onFavoriteClicked: {
            const paths = grid.selectedPaths()
            let allFav = true
            for (const p of paths)
                if (!Library.isFavorite(p))
                    allFav = false
            Library.setFavorites(paths, !allFav)
            page.selecting = false
        }
        onRemoveClicked: page.isDeleted ? actions.confirmPurge(grid.selectedPaths()) : actions.confirmDelete(grid.selectedPaths())
        onRecoverClicked: {
            Library.restore(grid.selectedPaths())
            KitHaptics.notification(KitHaptics.Success)
            page.selecting = false
        }
    }

    ContextMenu {
        id: menu
        objectName: "photoMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const p = page._menuPath
            if (page.isDeleted) {
                if (i === 0)
                    Library.restore([p])
                else
                    actions.confirmPurge([p])
                return
            }
            if (i === 0)
                Library.setFavorite(p, !Library.isFavorite(p))
            else if (i === 1)
                actions.share([p])
            else if (i === 2) {
                if (page.isAlbum)
                    Library.removeFromAlbum(page.albumId, [p])
                else
                    actions.addToAlbum([p])
            } else
                actions.confirmDelete([p])
        }
    }

    ActionSheet {
        id: albumMenu
        objectName: "albumMenu"
        anchors.fill: parent
        actions: [{ text: "Rename Album" }, { text: "Delete Album", destructive: true }]
        onTriggered: (i) => {
            if (i === 0) {
                actions.rename(page.albumId)
            } else {
                Library.deleteAlbum(page.albumId)
                if (page.stack)
                    page.stack.pop()
            }
        }
    }

    PhotoActions {
        id: actions
        anchors.fill: parent
        onTrashed: page.selecting = false
        onAlbumChosen: page.selecting = false
    }
}
