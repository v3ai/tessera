import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "displayPage"
    title: "Display & Brightness"

    // "light" | "dark" | "auto" (ShellState.appearanceMode, persisted in shell.conf)
    readonly property string mode: PrefsStore.shellValue("appearanceMode", "light", PrefsStore.revision)
    readonly property int textSize: PrefsStore.value("display.textSize", 3, PrefsStore.revision)
    readonly property int autoLock: PrefsStore.value("display.autoLock", 30, PrefsStore.revision)
    readonly property real textScale: 0.85 + 0.075 * textSize

    function setMode(m) {
        PrefsStore.setShellValue("appearanceMode", m)
        if (m !== "auto")
            PrefsStore.setShellValue("darkMode", m === "dark")
    }
    function lockText(s) {
        if (s === 0) return "Never"
        if (s < 60) return s + " Seconds"
        return (s / 60) + (s === 60 ? " Minute" : " Minutes")
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Appearance"
            Item {
                width: parent.width
                height: 206
                Row {
                    anchors.centerIn: parent
                    spacing: 36
                    AppearanceCard {
                        objectName: "lightCard"
                        label: "Light"
                        selected: page.mode === "light"
                        onClicked: page.setMode("light")
                    }
                    AppearanceCard {
                        objectName: "darkCard"
                        label: "Dark"
                        previewDark: true
                        selected: page.mode === "dark"
                        onClicked: page.setMode("dark")
                    }
                }
            }
            ListRow {
                objectName: "autoAppearance"
                title: "Automatic"
                subtitle: "Light by day, dark after sunset"
                showSwitch: true
                checked: page.mode === "auto"
                onToggled: (on) => page.setMode(on ? "auto" : (KitTheme.dark ? "dark" : "light"))
            }
        }

        ListSection {
            header: "Brightness"
            footer: DisplayService.available ? "" : "This device has no controllable backlight."
            SliderRow {
                objectName: "brightnessRow"
                leftGlyph: "display"
                rightGlyph: "display"
                value: DisplayService.brightness
                enabled: DisplayService.available
                opacity: enabled ? 1 : 0.4
                onMoved: (v) => DisplayService.brightness = v
            }
        }

        ListSection {
            header: "Text size"
            SliderRow {
                objectName: "textSizeRow"
                leftText: "A"
                rightText: "A"
                from: 0
                to: 6
                stepSize: 1
                value: page.textSize
                onMoved: (v) => PrefsStore.setValue("display.textSize", Math.round(v))
            }
            Item {
                width: parent.width
                height: previewText.implicitHeight + 28
                KitText {
                    id: previewText
                    objectName: "textPreview"
                    x: KitTheme.margin
                    width: parent.width - 2 * KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 17 * page.textScale
                    text: "Text looks like this. Drag the slider to make it larger or smaller."
                }
            }
        }

        ListSection {
            header: "Screen"
            ListRow {
                objectName: "autoLockRow"
                title: "Auto-Lock"
                value: page.lockText(page.autoLock)
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("AutoLockPage.qml"))
            }
        }
    }
}
