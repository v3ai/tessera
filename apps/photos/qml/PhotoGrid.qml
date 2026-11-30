// PhotoGrid - square thumbnails of a PhotoModel, newest at the bottom.
//
//   PhotoGrid { model: photos; columns: 4; onPhotoTapped: (i, path, rect) => viewer.open(...) }
//
// Thumbnails load asynchronously at a small size (see PhotoImageProvider), cells fade in, the
// cell of the photo that is currently flying in the viewer hides (UiHost.hiddenPath). `cellRect`
// gives the window rectangle of any cell so the viewer can fly back into it.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

GridView {
    id: grid

    property int columns: 4
    property real gap: 2
    property bool selecting: false
    // path -> true
    property var selection: ({})
    readonly property int selectionCount: Object.keys(selection).length
    property bool showFavoriteBadge: true
    property real bottomInset: 0
    property string footerText: ""

    signal photoTapped(int index, string path, rect cell)
    signal photoLongPressed(int index, string path, real x, real y)
    signal selectionEdited()

    function toggle(path) {
        const s = Object.assign({}, selection)
        if (s[path])
            delete s[path]
        else
            s[path] = true
        selection = s
        KitHaptics.selection()
        selectionEdited()
    }
    function clearSelection() {
        selection = ({})
        selectionEdited()
    }
    function selectAll() {
        const s = {}
        for (let i = 0; i < count; ++i)
            s[model.pathAt(i)] = true
        selection = s
        selectionEdited()
    }
    function selectedPaths() {
        return Object.keys(selection)
    }
    // Window rectangle of the cell `index` (scrolls it into view first). null if there is no model row.
    function cellRect(index) {
        if (index < 0 || index >= count)
            return null
        positionViewAtIndex(index, GridView.Contain)
        const col = index % columns
        const row = Math.floor(index / columns)
        const p = contentItem.mapToItem(null, col * cellWidth, row * cellHeight)
        return Qt.rect(p.x, p.y, cellWidth, cellHeight)
    }
    function scrollToEnd() {
        contentY = Math.max(originY - topMargin, originY + contentHeight + bottomMargin - height)
    }

    cellWidth: width / columns
    cellHeight: cellWidth
    bottomMargin: bottomInset + KitTheme.safeBottom
    clip: true
    reuseItems: true
    cacheBuffer: 400
    boundsBehavior: Flickable.DragAndOvershootBounds
    flickableDirection: Flickable.VerticalFlick

    Rectangle {
        parent: grid
        z: -1
        anchors.fill: parent
        color: KitTheme.background
    }

    footer: Item {
        width: grid.width
        height: grid.footerText !== "" ? 72 : 0
        KitText {
            anchors.centerIn: parent
            text: grid.footerText
            font: KitTheme.body
            color: KitTheme.secondaryLabel
        }
    }

    delegate: Item {
        id: cell
        required property int index
        required property string path
        required property string thumb
        required property bool favorite
        required property bool edited
        readonly property bool picked: grid.selection[path] === true
        objectName: "cell" + index
        width: grid.cellWidth
        height: grid.cellHeight
        opacity: UiHost.hiddenPath === path ? 0 : 1

        Rectangle {
            id: tile
            anchors.fill: parent
            anchors.margins: grid.gap / 2
            color: KitTheme.tertiaryFill
            clip: true
            scale: area.pressed && !grid.selecting ? 0.96 : 1
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

            Image {
                id: img
                anchors.fill: parent
                source: cell.thumb
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 256
                sourceSize.height: 256
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
                scale: cell.picked ? 0.86 : 1
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
            }
            // Bottom shade behind the badges
            Rectangle {
                visible: cell.favorite && grid.showFavoriteBadge && !grid.selecting
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 28
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.35) }
                }
            }
            KitIcon {
                objectName: "favoriteBadge"
                visible: cell.favorite && grid.showFavoriteBadge && !grid.selecting
                x: 5
                y: parent.height - height - 5
                name: "heart"
                filled: true
                size: 13
                strokeWidth: 1.5
                color: "#FFFFFF"
            }
            // Selection check
            Rectangle {
                objectName: "selectCheck"
                visible: grid.selecting
                x: parent.width - width - 6
                y: parent.height - height - 6
                width: 22
                height: 22
                radius: 11
                color: cell.picked ? KitTheme.accent : Qt.rgba(0, 0, 0, 0.25)
                border.width: 1.5
                border.color: "#FFFFFF"
                KitIcon {
                    anchors.centerIn: parent
                    visible: cell.picked
                    name: "check"
                    size: 13
                    strokeWidth: 3
                    color: "#FFFFFF"
                }
            }
        }

        MouseArea {
            id: area
            anchors.fill: parent
            function activate() {
                if (grid.selecting) {
                    grid.toggle(cell.path)
                    return
                }
                const p = tile.mapToItem(null, 0, 0)
                grid.photoTapped(cell.index, cell.path, Qt.rect(p.x, p.y, tile.width, tile.height))
            }
            onClicked: activate()
            onDoubleClicked: activate()
            onPressAndHold: {
                if (grid.selecting)
                    return
                const p = area.mapToItem(null, mouseX, mouseY)
                grid.photoLongPressed(cell.index, cell.path, p.x, p.y)
            }
        }
    }
}
