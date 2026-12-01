// SelectionBar - bottom toolbar while selecting photos. Slides up with a spring.
//   SelectionBar { shown: grid.selecting; count: grid.selectionCount; onRemove: ... }
// mode "library": share, add to album, favourite, delete.  mode "deleted": recover, delete forever.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Item {
    id: root
    property bool shown: false
    property int count: 0
    property string mode: "library"
    signal shareClicked()
    signal albumClicked()
    signal favoriteClicked()
    signal removeClicked()
    signal recoverClicked()

    width: parent ? parent.width : 393
    height: KitTheme.tabBarHeight + KitTheme.safeBottom
    y: parent ? parent.height - height * spring.value : 0
    visible: spring.value > 0.001
    z: 40

    KitSpring {
        id: spring
        epsilon: 0.0005
        preset: KitMotion.snappy
    }
    onShownChanged: spring.animateTo(shown ? 1 : 0, 0)

    Rectangle {
        anchors.fill: parent
        color: KitTheme.chromeFill
    }
    Rectangle {
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    component BarButton: Item {
        id: btn
        property string iconName
        property string label
        property bool destructive: false
        property bool active: root.count > 0
        signal clicked()
        width: root.width / (root.mode === "library" ? 4 : 2)
        height: KitTheme.tabBarHeight
        opacity: !active ? 0.35 : (area.pressed ? 0.5 : 1)
        Column {
            anchors.centerIn: parent
            spacing: 3
            KitIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: btn.iconName
                size: 24
                color: btn.destructive ? KitTheme.red : KitTheme.accent
            }
            KitText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: btn.label
                font.family: KitTheme.fontFamily
                font.pixelSize: 10
                font.weight: Font.Medium
                color: btn.destructive ? KitTheme.red : KitTheme.accent
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            enabled: btn.active
            property double last: 0
            function fire() {
                const now = Date.now()
                if (now - last < 350)
                    return
                last = now
                btn.clicked()
            }
            onClicked: fire()
            onDoubleClicked: fire()
        }
    }

    Row {
        visible: root.mode === "library"
        width: parent.width
        BarButton { objectName: "barShare"; iconName: "share"; label: "Share"; onClicked: root.shareClicked() }
        BarButton { objectName: "barAlbum"; iconName: "folder"; label: "Album"; onClicked: root.albumClicked() }
        BarButton { objectName: "barFavorite"; iconName: "heart"; label: "Favorite"; onClicked: root.favoriteClicked() }
        BarButton { objectName: "barDelete"; iconName: "trash"; label: "Delete"; destructive: true; onClicked: root.removeClicked() }
    }
    Row {
        visible: root.mode === "deleted"
        width: parent.width
        BarButton { objectName: "barRecover"; iconName: "refresh"; label: "Recover"; onClicked: root.recoverClicked() }
        BarButton { objectName: "barPurge"; iconName: "trash"; label: "Delete"; destructive: true; onClicked: root.removeClicked() }
    }
}
