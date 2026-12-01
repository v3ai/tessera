// Screenshot scene (not a test): Glass controls over the wallpaper (foundations 5.4).
//   tessera-shot --component modules/core/tests/shots/GlassScene.qml [--dark] \
//       [--props '{"variant":"clear"}'] --out modules/core/screens/glass-light.png
import QtQuick
import Tessera.Core

Item {
    id: root
    property string variant: "regular"

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 120
        spacing: 28

        ShellText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Glass, " + root.variant + (Theme.dark ? ", dark" : ", light")
            textStyle: "title3"
            emphasized: true
            color: Theme.onWallpaper
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 18
            Repeater {
                model: ["go-previous-symbolic", "list-add-symbolic", "edit-find-symbolic", "view-more-symbolic"]
                delegate: Glass {
                    id: button
                    required property string modelData
                    required property int index
                    width: 52
                    height: 52
                    variant: root.variant
                    source: Backdrops.wallpaper
                    pressed: index === 1
                    Icon {
                        anchors.centerIn: parent
                        name: button.modelData
                        size: 22
                        color: button.contentColor
                    }
                }
            }
        }

        Glass {
            id: bar
            anchors.horizontalCenter: parent.horizontalCenter
            width: 320
            height: 56
            variant: root.variant
            source: Backdrops.wallpaper
            Row {
                anchors.centerIn: parent
                spacing: 36
                Repeater {
                    model: ["Library", "For You", "Search"]
                    delegate: ShellText {
                        required property string modelData
                        text: modelData
                        textStyle: "subheadline"
                        emphasized: true
                        color: bar.contentColor
                    }
                }
            }
        }

        Glass {
            id: done
            anchors.horizontalCenter: parent.horizontalCenter
            width: 160
            height: 50
            variant: root.variant
            tint: Theme.accent
            source: Backdrops.wallpaper
            ShellText {
                anchors.centerIn: parent
                text: "Done"
                textStyle: "headline"
                color: done.contentColor
            }
        }
    }
}
