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

    // Custom plain colour from the two sliders: hue, and brightness (0 black .. 0.5 full colour .. 1 white).
    property real hue: 0.6
    property real brightness: 0.35
    readonly property string customId: Wallpapers.customId(Qt.hsla(hue, brightness > 0.5 ? 0.6 : 0.55, brightness, 1).toString().substring(0, 7))
    function choose(id) { PrefsStore.setWallpaper(targets[targetIndex], id) }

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

        KitText {
            x: KitTheme.margin
            text: "Gradients"
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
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
                        onClicked: page.choose(modelData.id)
                    }
                }
            }
        }

        KitText {
            x: KitTheme.margin
            text: "Colours"
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
        Item {
            width: parent.width
            height: Math.ceil((Wallpapers.colors.length + 1) / 3) * (page.cellH + 34) + 8
            Grid {
                x: KitTheme.margin
                columns: 3
                columnSpacing: page.gap
                rowSpacing: 34
                Repeater {
                    model: Wallpapers.colors
                    delegate: WallpaperThumb {
                        required property var modelData
                        objectName: "wp-" + modelData.id
                        width: page.cellW
                        height: page.cellH
                        entry: modelData
                        isHome: page.homeId === modelData.id
                        isLock: page.lockId === modelData.id
                        onClicked: page.choose(modelData.id)
                    }
                }
                // The colour made with the sliders below; tapping it applies it again.
                WallpaperThumb {
                    objectName: "wp-custom"
                    width: page.cellW
                    height: page.cellH
                    entry: Wallpapers.customEntry(page.customId)
                    isHome: page.homeId === page.customId
                    isLock: page.lockId === page.customId
                    onClicked: page.choose(page.customId)
                }
            }
        }
        ListSection {
            header: "Custom Colour"
            footer: "Hue, then brightness. The colour is applied when you let go."
            SliderRow {
                objectName: "customHue"
                value: page.hue
                onMoved: (v) => page.hue = v
                onReleased: page.choose(page.customId)
            }
            SliderRow {
                objectName: "customBrightness"
                value: page.brightness
                onMoved: (v) => page.brightness = v
                onReleased: page.choose(page.customId)
            }
        }

        Hint {
            objectName: "wallpaperSummary"
            text: "Home Screen: " + Wallpapers.nameOf(page.homeId) + "   Lock Screen: " + Wallpapers.nameOf(page.lockId)
        }
    }
}
