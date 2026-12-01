// Screenshot scene (not a test): material kinds over the wallpaper (foundations 5.2, 5.3).
//   tessera-shot --component modules/core/tests/shots/Materials.qml \
//       --props '{"reduceTransparency":true}' --out modules/core/screens/material-rt.png
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool reduceTransparency: false
    property bool increaseContrast: false

    Component.onCompleted: {
        SettingsStore.setValue("accessibility.reduceTransparency", reduceTransparency)
        SettingsStore.setValue("accessibility.increaseContrast", increaseContrast)
    }

    Column {
        x: 16
        y: 60
        width: parent.width - 32
        spacing: 14

        Repeater {
            model: ["ultraThin", "thin", "regular", "thick", "chrome", "dock"]
            delegate: Material {
                id: m
                required property string modelData
                kind: modelData
                source: Backdrops.wallpaper
                width: parent.width
                height: 96
                radius: Theme.radius.groupedCard
                Column {
                    x: 18
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    ShellText {
                        text: m.modelData + (m.reduceTransparency ? " (reduce transparency)" : "")
                        textStyle: "headline"
                        color: m.vibrant.label
                    }
                    ShellText {
                        text: "Secondary text on " + (m.darkStyle ? "a dark" : "a light") + " material"
                        textStyle: "subheadline"
                        color: m.vibrant.secondaryLabel
                    }
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    radius: 22
                    color: m.vibrant.fill
                }
            }
        }
    }
}
