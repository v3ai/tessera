import QtQuick
import Tessera.Kit
import "Wallpapers.js" as Wallpapers

Page {
    id: page
    objectName: "wallpaperPage"
    title: "Wallpaper"

    readonly property var targets: ["both", "home", "lock"]
    property int targetIndex: 0
    readonly property string homeId: PrefsStore.wallpaperId("home", PrefsStore.revision)
    readonly property string lockId: PrefsStore.wallpaperId("lock", PrefsStore.revision)

    readonly property real gap: 14
    readonly property real cellW: (width - 2 * KitTheme.margin - 2 * gap) / 3
    readonly property real cellH: cellW * 1.8

    InsetGroupedList {
        anchors.fill: parent

        Item {
            width: parent.width
            height: 52
            SegmentedControl {
                objectName: "wallpaperTarget"
                anchors.centerIn: parent
                width: parent.width - 2 * KitTheme.margin
                model: ["Both", "Home Screen", "Lock Screen"]
                currentIndex: page.targetIndex
                onActivated: (i) => page.targetIndex = i
            }
        }

        Item {
            width: parent.width
            height: Math.ceil(Wallpapers.items.length / 3) * (page.cellH + 34) + 8
            Grid {
                x: KitTheme.margin
                columns: 3
                columnSpacing: page.gap
                rowSpacing: 34
                Repeater {
                    model: Wallpapers.items
                    delegate: WallpaperThumb {
                        required property var modelData
                        objectName: "wp-" + modelData.id
                        width: page.cellW
                        height: page.cellH
                        entry: modelData
                        isHome: page.homeId === modelData.id
                        isLock: page.lockId === modelData.id
                        onClicked: PrefsStore.setWallpaper(page.targets[page.targetIndex], modelData.id)
                    }
                }
            }
        }

        Hint {
            objectName: "wallpaperSummary"
            text: "Home Screen: " + Wallpapers.nameOf(page.homeId) + "   Lock Screen: " + Wallpapers.nameOf(page.lockId)
        }
    }
}
