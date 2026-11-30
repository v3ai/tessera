// WidgetPicker - bottom sheet listing the widgets that can be placed (2x2, 4x2, 4x4).
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool open: false
    readonly property real shown: prog.value
    readonly property var catalog: [
        { widget: "ClockWidget", size: "small", label: qsTr("Clock") },
        { widget: "BatteryWidget", size: "small", label: qsTr("Batteries") },
        { widget: "WeatherWidget", size: "medium", label: qsTr("Weather") },
        { widget: "CalendarWidget", size: "medium", label: qsTr("Calendar") },
        { widget: "WeatherWidget", size: "large", label: qsTr("Weather") },
        { widget: "ClockWidget", size: "medium", label: qsTr("Clock") }
    ]

    signal picked(string widget, string size)
    signal closed()

    visible: prog.value > 0.002 || open
    enabled: open
    onOpenChanged: {
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
    }
    SpringValue { id: prog; preset: Motion.standard }

    readonly property real sheetHeight: 300

    Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.3); opacity: root.shown }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point) => { if (point.position.y < sheet.y) root.closed() }
    }

    Item {
        id: sheet
        objectName: "widgetSheet"
        width: parent.width
        height: root.sheetHeight + Theme.safeArea.bottom
        y: parent.height - height * root.shown

        Material { anchors.fill: parent; kind: "thick"; source: Backdrops.wallpaper; radius: Theme.radius.xlarge }
        Rectangle {   // the Material only blurs the wallpaper: veil the (already blurred) home screen below
            anchors.fill: parent
            radius: Theme.radius.xlarge
            color: Theme.dark ? Qt.rgba(0.12, 0.12, 0.13, 0.6) : Qt.rgba(0.97, 0.97, 0.98, 0.6)
        }
        Rectangle {   // grabber
            anchors.horizontalCenter: parent.horizontalCenter
            y: 8
            width: 36
            height: 5
            radius: 2.5
            color: Theme.tertiaryLabel
        }
        ShellText {
            x: Theme.margin
            y: 24
            text: qsTr("Widgets")
            font: Theme.title3
        }
        ListView {
            id: list
            objectName: "widgetList"
            x: 0
            y: 64
            width: parent.width
            height: 200
            orientation: ListView.Horizontal
            spacing: Theme.spacing.m
            leftMargin: Theme.margin
            rightMargin: Theme.margin
            clip: true
            model: root.catalog
            delegate: Item {
                id: card
                required property var modelData
                required property int index
                objectName: "widgetCard_" + modelData.widget + "_" + modelData.size
                width: 160
                height: list.height
                readonly property real fullW: modelData.size === "small" ? 160 : 345
                readonly property real fullH: modelData.size === "large" ? 345 : 160
                readonly property real k: Math.min(160 / fullW, 140 / fullH)

                Item {
                    id: preview
                    width: 160
                    height: 140
                    scale: tap.pressed ? 0.96 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: card.fullW * card.k
                        height: card.fullH * card.k
                        y: (parent.height - height) / 2
                        WidgetHost {
                            width: card.fullW
                            height: card.fullH
                            scale: card.k
                            transformOrigin: Item.TopLeft
                            widget: card.modelData.widget
                            size: card.modelData.size
                            enabled: false
                        }
                    }
                }
                ShellText {
                    anchors.top: preview.bottom
                    anchors.topMargin: Theme.spacing.xs
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: card.modelData.label
                    font: Qt.font({ family: Theme.fontFamily, pixelSize: 13, weight: Font.DemiBold })
                }
                ShellText {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: card.modelData.size === "small" ? "2 × 2" : (card.modelData.size === "medium" ? "4 × 2" : "4 × 4")
                    font: Theme.caption1
                    color: Theme.secondaryLabel
                }
                TapHandler {
                    id: tap
                    onTapped: {
                        Haptics.selection()
                        root.picked(card.modelData.widget, card.modelData.size)
                    }
                }
            }
        }
    }
}
