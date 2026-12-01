// ReaderAppearance - text size, font and theme of the reader (spec 5.7 "Reader appearance").
// Opened from the page menu while the reader is shown. Changes apply live; BrowserRoot persists
// them (`browser.reader.size`, `.font`, `.theme`).
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Sheet {
    id: sheet

    property int sizeIndex: 4
    property int sizeCount: 12
    property bool serif: false
    property string theme: "light"
    property var themes: ({})                   // ReaderView.themes (colours of the circles)

    signal sizeChosen(int index)
    signal serifChosen(bool serif)
    signal themeChosen(string theme)

    // Local tokens.
    readonly property real plate: 52
    readonly property real circle: 44
    readonly property var themeOrder: ["light", "sepia", "grey", "dark"]
    readonly property var themeNames: ({ light: "Light", sepia: "Sepia", grey: "Grey", dark: "Dark" })

    title: "Reader"
    detents: ["medium"]
    mediumFraction: 0.5
    trailing: NavButton { text: "Done"; bold: true; onClicked: sheet.dismiss() }

    Column {
        x: KitTheme.insetMargin
        width: parent.width - 2 * KitTheme.insetMargin
        topPadding: KitTheme.spacing.s
        spacing: KitTheme.spacing.xl

        // ---- text size: A- [steps] A+
        Rectangle {
            width: parent.width
            height: sheet.plate
            radius: KitTheme.radius.medium
            color: KitTheme.tertiaryBackground
            Row {
                anchors.fill: parent
                Repeater {
                    model: [{ name: "readerSmaller", step: -1, glyph: 14 }, { name: "readerLarger", step: 1, glyph: 22 }]
                    delegate: Item {
                        required property var modelData
                        required property int index
                        objectName: modelData.name
                        readonly property bool can: modelData.step < 0 ? sheet.sizeIndex > 0 : sheet.sizeIndex < sheet.sizeCount - 1
                        width: parent.width / 2
                        height: parent.height
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.step < 0 ? "Smaller text" : "Larger text"
                        KitIcon {
                            anchors.centerIn: parent
                            path: Glyphs.textSize
                            size: modelData.glyph
                            color: parent.can ? KitTheme.label : KitTheme.tertiaryLabel
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: parent.can
                            onClicked: {
                                KitHaptics.selection()
                                sheet.sizeChosen(sheet.sizeIndex + modelData.step)
                            }
                        }
                    }
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: KitTheme.hairline * 2
                height: parent.height - 2 * KitTheme.spacing.m
                color: KitTheme.separator
            }
            // Step dots along the bottom edge.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: KitTheme.spacing.xs
                spacing: KitTheme.spacing.xs
                Repeater {
                    model: sheet.sizeCount
                    delegate: Rectangle {
                        required property int index
                        width: 4
                        height: 4
                        radius: 2
                        color: index <= sheet.sizeIndex ? KitTheme.label : KitTheme.tertiaryLabel
                    }
                }
            }
        }

        // ---- font
        SegmentedControl {
            objectName: "readerFont"
            width: parent.width
            model: ["Sans", "Serif"]
            currentIndex: sheet.serif ? 1 : 0
            onActivated: (i) => sheet.serifChosen(i === 1)
        }

        // ---- theme circles
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: KitTheme.spacing.xxl
            Repeater {
                model: sheet.themeOrder
                delegate: Column {
                    id: themeItem
                    required property string modelData
                    objectName: "readerTheme_" + modelData
                    readonly property var colors: sheet.themes[modelData] || ({ bg: "#FFFFFF", ink: "#000000" })
                    readonly property bool selected: sheet.theme === modelData
                    spacing: KitTheme.spacing.xs
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: sheet.themeNames[modelData]
                    Accessible.checked: selected
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: sheet.circle
                        height: sheet.circle
                        radius: width / 2
                        color: themeItem.colors.bg
                        border.width: themeItem.selected ? 3 : 1
                        border.color: themeItem.selected ? KitTheme.accent : KitTheme.separator
                        KitText {
                            anchors.centerIn: parent
                            text: "Aa"
                            font: KitTheme.headline
                            color: themeItem.colors.ink
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -KitTheme.spacing.xs
                            onClicked: {
                                KitHaptics.selection()
                                sheet.themeChosen(themeItem.modelData)
                            }
                        }
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: sheet.themeNames[themeItem.modelData]
                        font: KitTheme.caption1
                        color: themeItem.selected ? KitTheme.label : KitTheme.secondaryLabel
                    }
                }
            }
        }
    }
}
