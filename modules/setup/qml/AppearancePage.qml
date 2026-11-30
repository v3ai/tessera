// AppearancePage — Light / Dark / Auto. The whole assistant switches live
// (ShellState.darkMode), plus a miniature home screen previews the choice.
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_appearance"
    title: qsTr("Appearance")
    subtitle: qsTr("Choose a look. Auto switches to dark in the evening.")

    // Effective selection: "light" | "dark" | "auto".
    readonly property string selected: assistant.store.appearance === "auto" ? "auto"
                                     : (ShellState.darkMode ? "dark" : "light")
    onPrimaryClicked: assistant.next()

    // Miniature home screen.
    Item {
        id: preview
        objectName: "preview"
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.spacing.s
        width: 150
        height: 230
        Rectangle {
            id: frame
            anchors.fill: parent
            radius: 22
            color: Theme.dark ? "#101014" : "#E9EDF5"
            border.width: 4
            border.color: Theme.dark ? "#2C2C2E" : "#D1D1D6"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 18
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.dark ? "#1B2150" : "#9CC3FF" }
                    GradientStop { position: 1; color: Theme.dark ? "#2A1240" : "#FFC9E3" }
                }
                opacity: 0.95
            }
            ShellText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 18
                text: Clock.time
                font.family: Theme.displayFontFamily
                font.pixelSize: 38
                font.weight: Font.DemiBold
                color: "white"
            }
            Grid {
                x: 14
                y: 82
                columns: 4
                spacing: 8
                Repeater {
                    model: 12
                    Rectangle {
                        required property int index
                        width: 22
                        height: 22
                        radius: 6
                        color: [Theme.blue, Theme.green, Theme.orange, Theme.pink, Theme.purple, Theme.teal][index % 6]
                        opacity: 0.95
                    }
                }
            }
            Rectangle {
                x: 10
                width: parent.width - 20
                height: 32
                y: parent.height - 44
                radius: 11
                color: Theme.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.5)
            }
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: preview.y + preview.height + Theme.spacing.xl
        spacing: Theme.spacing.m
        Repeater {
            model: [
                { id: "light", name: qsTr("Light") },
                { id: "dark", name: qsTr("Dark") },
                { id: "auto", name: qsTr("Auto") }
            ]
            Item {
                id: option
                required property var modelData
                objectName: "appearance_" + modelData.id
                readonly property bool on: page.selected === modelData.id
                width: 96
                height: 100
                scale: tap.pressed ? 0.96 : 1
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }

                Rectangle {
                    id: swatch
                    width: parent.width
                    height: 64
                    radius: Theme.radius.medium
                    clip: true
                    color: option.modelData.id === "dark" ? "#1C1C1E" : "#F2F2F7"
                    border.width: option.on ? 2.5 : 0.5
                    border.color: option.on ? Theme.accent : Theme.separator
                    Rectangle { // second half for Auto
                        visible: option.modelData.id === "auto"
                        x: parent.width / 2
                        width: parent.width / 2
                        height: parent.height
                        color: "#1C1C1E"
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: 5
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                width: 44 - index * 8
                                height: 6
                                radius: 3
                                color: option.modelData.id === "dark" ? "#5A5A5E" : "#C7C7CC"
                            }
                        }
                    }
                }
                ShellText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: swatch.height + Theme.spacing.s
                    text: option.modelData.name
                    font: Theme.subheadline
                    color: option.on ? Theme.accent : Theme.label
                    Component.onCompleted: weightFix.target = this
                    Binding { id: weightFix; property: "font.weight"; value: option.on ? Font.DemiBold : Font.Normal }
                }
                TapHandler {
                    id: tap
                    onTapped: {
                        Haptics.selection()
                        page.assistant.setAppearance(option.modelData.id)
                    }
                }
            }
        }
    }
}
