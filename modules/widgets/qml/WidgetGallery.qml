// WidgetGallery — the "add widget" sheet used by the home screen's edit mode.
//
//   WidgetGallery {
//       id: gallery; anchors.fill: parent
//       onAddRequested: (widgetId, size) => placeWidget(widgetId, size)
//   }
//   gallery.show() / gallery.hide()        (or bind `open`)
//
// Lists WidgetCatalog.list(); each card previews the widget at real size, with
// a size picker and an "Add Widget" button. The sheet follows a finger dragged
// on its header (1:1) and flings closed or springs back on release.
import QtQuick
import Tessera.Core

Item {
    id: root
    // Settled state. Prefer show()/hide(); setting it works too.
    property bool open: false
    // Material source for the sheet; the sheet sits above the home screen.
    property Item backdrop: Backdrops.underlay
    // Catalog ids to offer (default: all)
    property var widgetIds: WidgetCatalog.list().map(e => e.id)
    // 0..1 open amount (spring)
    readonly property real progress: sheetSpring.value
    signal addRequested(string widgetId, string size)
    signal dismissed()

    function show(): void { open = true }
    function hide(): void { open = false }

    visible: progress > 0.005 || open
    enabled: open

    readonly property real sheetHeight: Math.min(height - Theme.statusBarHeight - Theme.spacing.s, 640)
    readonly property real sheetTop: height - sheetHeight * progress

    SpringValue {
        id: sheetSpring
        preset: Motion.smooth
        epsilon: 0.002
    }
    onOpenChanged: {
        if (!sheetDrag.active)
            sheetSpring.animateTo(open ? 1 : 0)
        if (!open)
            dismissed()
    }

    // scrim
    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer
        opacity: root.progress
        MouseArea {
            anchors.fill: parent
            onClicked: root.hide()
        }
    }

    Item {
        id: sheet
        objectName: "gallerySheet"
        width: parent.width
        height: root.sheetHeight + Theme.radius.folder
        y: root.sheetTop

        Material {
            anchors.fill: parent
            kind: "thick"
            source: root.backdrop
            radius: Theme.radius.folder
        }

        // header: grabber, title, Done
        Item {
            id: header
            width: parent.width
            height: 56
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                width: 36; height: 5; radius: 2.5
                color: Theme.tertiaryLabel
            }
            ShellText {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 6
                text: qsTr("Widgets")
                font: Theme.headline
            }
            Item {
                objectName: "galleryDone"
                anchors.right: parent.right
                anchors.rightMargin: Theme.margin
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 6
                width: doneText.width + 16; height: 36
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Done")
                Accessible.onPressAction: root.hide()
                ShellText {
                    id: doneText
                    anchors.centerIn: parent
                    text: qsTr("Done")
                    font: Theme.headline
                    color: Theme.accent
                }
                TapHandler { onTapped: root.hide() }
            }
            DragHandler {
                id: sheetDrag
                target: null
                xAxis.enabled: false
                property real startProgress: 0
                onActiveChanged: {
                    if (active) {
                        startProgress = sheetSpring.value
                        sheetSpring.stop()
                        return
                    }
                    var v = -centroid.velocity.y / Math.max(1, root.sheetHeight) // progress per second
                    var projected = Motion.project(sheetSpring.value, v, 0.998)
                    var wantOpen = projected > 0.5
                    root.open = wantOpen
                    sheetSpring.animateTo(wantOpen ? 1 : 0, v)
                }
                onTranslationChanged: {
                    if (!active)
                        return
                    var p = startProgress - translation.y / Math.max(1, root.sheetHeight)
                    sheetSpring.snapTo(p > 1 ? 1 + Motion.rubberBand(p - 1, 1, 0.55) * 0.1 : Math.max(0, p))
                }
            }
        }
        Rectangle {
            y: header.height
            width: parent.width; height: 0.5
            color: Theme.separator
        }

        ListView {
            id: list
            objectName: "galleryList"
            y: header.height + 1
            width: parent.width
            height: parent.height - y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            topMargin: Theme.spacing.m
            bottomMargin: Theme.radius.folder + Theme.safeArea.bottom + Theme.spacing.l
            spacing: Theme.spacing.xl
            model: root.widgetIds
            delegate: Item {
                id: card
                required property string modelData
                readonly property var info: WidgetCatalog.entry(modelData)
                property string selectedSize: info ? info.sizes[0] : "small"
                width: list.width
                height: cardColumn.height
                Column {
                    id: cardColumn
                    x: Theme.margin
                    width: parent.width - 2 * Theme.margin
                    spacing: Theme.spacing.s
                    Row {
                        spacing: Theme.spacing.s
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: card.info ? card.info.glyph : ""
                            size: 18
                            color: Theme.label
                        }
                        ShellText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.info ? card.info.name : ""
                            font: Theme.headline
                        }
                    }
                    ShellText {
                        width: parent.width
                        text: card.info ? card.info.description : ""
                        font: Theme.subheadline
                        color: Theme.secondaryLabel
                    }
                    // size picker
                    Row {
                        spacing: Theme.spacing.s
                        Repeater {
                            model: card.info ? card.info.sizes : []
                            Rectangle {
                                required property string modelData
                                objectName: "gallerySize_" + card.modelData + "_" + modelData
                                readonly property bool on: card.selectedSize === modelData
                                height: 30; width: sizeText.width + 24; radius: 15
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: WidgetCatalog.sizeLabel(modelData)
                                Accessible.checked: on
                                Accessible.onPressAction: card.selectedSize = modelData
                                color: on ? Theme.label : Theme.tertiaryFill
                                ShellText {
                                    id: sizeText
                                    anchors.centerIn: parent
                                    text: WidgetCatalog.sizeLabel(parent.modelData)
                                    font: WidgetStyle.font(13, Font.DemiBold, 0)
                                    color: parent.on ? Theme.background : Theme.label
                                }
                                TapHandler {
                                    onTapped: {
                                        if (card.selectedSize !== parent.modelData)
                                            Haptics.selection()
                                        card.selectedSize = parent.modelData
                                    }
                                }
                            }
                        }
                    }
                    // preview at real size, centred
                    Item {
                        width: parent.width
                        height: preview.height + Theme.spacing.s
                        WidgetHost {
                            id: preview
                            objectName: "galleryPreview_" + card.modelData
                            x: (parent.width - width) / 2
                            y: Theme.spacing.xs
                            widgetId: card.modelData
                            size: card.selectedSize
                            interactive: false
                        }
                    }
                    // add button
                    Rectangle {
                        id: addButton
                        objectName: "galleryAdd_" + card.modelData
                        width: parent.width
                        height: 46
                        radius: 14
                        color: Theme.accent
                        scale: addTap.pressed ? 0.97 : 1
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Add Widget")
                        Accessible.description: card.info ? card.info.name : ""
                        Accessible.onPressAction: {
                            root.addRequested(card.modelData, card.selectedSize)
                            root.hide()
                        }
                        Behavior on scale { SpringBehavior { preset: Motion.interactive } }
                        ShellText {
                            anchors.centerIn: parent
                            text: qsTr("Add Widget")
                            font: Theme.headline
                            color: "#FFFFFF"
                        }
                        TapHandler {
                            id: addTap
                            onTapped: {
                                Haptics.notification(Haptics.Success)
                                root.addRequested(card.modelData, card.selectedSize)
                                root.hide()
                            }
                        }
                    }
                }
            }
        }
    }
}
