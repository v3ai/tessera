import QtQuick
import Tessera.Kit

// General > Storage: one stacked bar split by category with a legend, then the apps by size.
// StorageService walks the folders on a worker thread; rows show a spinner until it is done.
Page {
    id: page
    objectName: "storagePage"
    title: "Storage"

    Component.onCompleted: StorageService.refresh()

    function tint(name) { return KitTheme[name] !== undefined ? KitTheme[name] : KitTheme.gray }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            Item {
                objectName: "storageCard"
                width: parent.width
                height: content.implicitHeight + 2 * KitTheme.spacing.l
                Column {
                    id: content
                    x: KitTheme.margin
                    y: KitTheme.spacing.l
                    width: parent.width - 2 * KitTheme.margin
                    spacing: KitTheme.spacing.m
                    Row {
                        width: parent.width
                        spacing: KitTheme.spacing.s
                        KitText {
                            objectName: "storageHeadline"
                            text: StorageService.ready
                                  ? SystemInfo.formatBytes(StorageService.used) + " of " + SystemInfo.formatBytes(StorageService.total) + " used"
                                  : "Calculating…"
                            font.family: KitTheme.fontFamily
                            font.pixelSize: KitTheme.subheadline.pixelSize
                            font.weight: Font.DemiBold
                        }
                        Spinner { visible: !StorageService.ready; size: 16; anchors.verticalCenter: parent.verticalCenter }
                    }
                    // Stacked bar: one segment per category, the free space stays as the track.
                    Rectangle {
                        id: bar
                        objectName: "storageBar"
                        width: parent.width
                        height: 12
                        radius: 4
                        color: KitTheme.fill
                        clip: true
                        Row {
                            height: parent.height
                            Repeater {
                                model: StorageService.ready ? StorageService.categories : []
                                delegate: Rectangle {
                                    required property var modelData
                                    required property int index
                                    objectName: "segment-" + modelData.id
                                    height: bar.height
                                    width: StorageService.total > 0 ? Math.round(bar.width * modelData.bytes / StorageService.total) : 0
                                    color: page.tint(modelData.color)
                                    // A hairline gap between segments so neighbours never merge.
                                    Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: KitTheme.groupedRowBackground }
                                }
                            }
                        }
                    }
                    Grid {
                        objectName: "storageLegend"
                        columns: 2
                        columnSpacing: KitTheme.spacing.l
                        rowSpacing: KitTheme.spacing.xs
                        width: parent.width
                        Repeater {
                            model: StorageService.ready ? StorageService.categories : []
                            delegate: Row {
                                required property var modelData
                                width: (content.width - KitTheme.spacing.l) / 2
                                spacing: KitTheme.spacing.s
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 8; height: 8; radius: 4
                                    color: page.tint(parent.modelData.color)
                                }
                                KitText {
                                    text: parent.modelData.name + "  " + SystemInfo.formatBytes(parent.modelData.bytes)
                                    font: KitTheme.footnote
                                    color: KitTheme.secondaryLabel
                                }
                            }
                        }
                    }
                }
            }
        }

        ListSection {
            header: "Apps"
            Repeater {
                model: StorageService.ready ? StorageService.apps : []
                delegate: SRow {
                    required property var modelData
                    readonly property string iconFile: modelData.icon ? modelData.icon : AppCatalog.icon(modelData.id)
                    objectName: "storageApp-" + modelData.name
                    letter: modelData.name.charAt(0).toUpperCase()
                    iconSource: iconFile !== "" ? "file://" + iconFile : ""
                    tint: iconFile !== "" ? "transparent" : KitTheme.gray
                    title: modelData.name
                    value: SystemInfo.formatBytes(modelData.bytes)
                    selectable: false
                }
            }
            ListRow {
                visible: !StorageService.ready
                selectable: false
                title: "Calculating sizes…"
                Spinner { size: 18 }
            }
        }
    }
}
