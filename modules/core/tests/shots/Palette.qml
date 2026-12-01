// Screenshot scene (not a test): the semantic colour set (foundations 4.1-4.7).
//   tessera-shot --component modules/core/tests/shots/Palette.qml --backdrop none [--dark] \
//       [--props '{"increaseContrast":true}'] --out modules/core/screens/palette-light.png
import QtQuick
import Tessera.Core

Rectangle {
    id: root
    property bool increaseContrast: false
    color: Theme.groupedBackground

    Component.onCompleted: SettingsStore.setValue("accessibility.increaseContrast", increaseContrast)

    component Swatch: Column {
        property color swatch
        property string label
        spacing: 3
        width: 84
        ContinuousRect {
            width: 84
            height: 40
            radius: 12
            color: parent.swatch
            border.width: Theme.hairline
            border.color: Theme.separator
        }
        ShellText {
            text: parent.label
            textStyle: "caption2"
            color: Theme.secondaryLabel
            width: 84
            elide: Text.ElideRight
        }
    }

    component Heading: ShellText {
        textStyle: "footnote"
        emphasized: true
        color: Theme.secondaryLabel
        topPadding: 6
    }

    Column {
        x: 16
        y: 54
        width: parent.width - 32
        spacing: 6

        ShellText {
            text: (Theme.dark ? "Dark" : "Light") + (Theme.increaseContrast ? ", increased contrast" : "")
            textStyle: "title2"
            emphasized: true
            color: Theme.label
        }

        Heading { text: "LABELS ON BACKGROUNDS" }
        Repeater {
            model: [["background", false], ["secondaryBackground", false], ["groupedBackground", false],
                    ["secondaryGroupedBackground", false], ["background", true]]
            delegate: Rectangle {
                required property var modelData
                width: parent.width
                height: 34
                radius: 10
                color: Theme.bg(modelData[0], modelData[1])
                border.width: Theme.hairline
                border.color: Theme.separator
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 12
                    spacing: 12
                    ShellText { text: "Label"; textStyle: "subheadline"; color: Theme.label }
                    ShellText { text: "Secondary"; textStyle: "subheadline"; color: Theme.secondaryLabel }
                    ShellText { text: "Tertiary"; textStyle: "subheadline"; color: Theme.tertiaryLabel }
                    ShellText { text: "Link"; textStyle: "subheadline"; color: Theme.link }
                }
                ShellText {
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData[0].replace("Background", "").replace("background", "base") + (modelData[1] ? " (elevated)" : "")
                    textStyle: "caption2"
                    color: Theme.tertiaryLabel
                }
            }
        }

        Heading { text: "FILLS AND SEPARATORS" }
        Flow {
            width: parent.width
            spacing: 8
            Swatch { swatch: Theme.fill; label: "fill" }
            Swatch { swatch: Theme.secondaryFill; label: "secondaryFill" }
            Swatch { swatch: Theme.tertiaryFill; label: "tertiaryFill" }
            Swatch { swatch: Theme.quaternaryFill; label: "quaternaryFill" }
            Swatch { swatch: Theme.separator; label: "separator" }
            Swatch { swatch: Theme.opaqueSeparator; label: "opaqueSep." }
            Swatch { swatch: Theme.accent; label: "accent" }
            Swatch { swatch: Theme.destructive; label: "destructive" }
        }

        Heading { text: "SYSTEM HUES" }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: ["red", "orange", "yellow", "green", "mint", "teal", "cyan", "blue", "indigo", "purple", "pink", "brown"]
                delegate: Swatch { required property string modelData; swatch: Theme[modelData]; label: modelData }
            }
        }

        Heading { text: "GRAYS" }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: ["gray", "gray2", "gray3", "gray4", "gray5", "gray6"]
                delegate: Swatch { required property string modelData; swatch: Theme[modelData]; label: modelData }
            }
        }
    }
}
