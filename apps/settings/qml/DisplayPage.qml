import QtQuick
import Tessera.Kit
import "TextSteps.js" as TextSteps

Page {
    id: page
    objectName: "displayPage"
    title: "Display & Brightness"

    // "light" | "dark" | "auto" (ShellState.appearanceMode, persisted in shell.conf)
    // Not "auto": the card follows darkMode itself, so a toggle elsewhere (Control Center) is shown truthfully.
    readonly property string storedMode: PrefsStore.shellValue("appearanceMode", "light", PrefsStore.revision)
    readonly property string mode: storedMode === "auto" ? "auto"
        : (PrefsStore.shellBool("darkMode", false, PrefsStore.revision) ? "dark" : "light")
    readonly property int textSize: PrefsStore.value("display.textSize", TextSteps.defaultStep, PrefsStore.revision)
    readonly property int autoLock: PrefsStore.value("display.autoLock", 120, PrefsStore.revision)

    readonly property string blurQuality: PrefsStore.value("display.blurQuality", "efficient", PrefsStore.revision)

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
            footer: "Automatic switches to dark in the evening and back to light in the morning."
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
                subtitle: "Light from 7 AM, dark from 7 PM"
                showSwitch: true
                checked: page.mode === "auto"
                onToggled: (on) => page.setMode(on ? "auto" : (KitTheme.dark ? "dark" : "light"))
            }
        }

        ListSection {
            header: "Effects"
            footer: "Efficient is smoother on phones. Full looks slightly richer."
                    + (KitDevice.hasAccelerometer ? " Parallax moves the wallpaper a little as you tilt the phone; it uses the motion sensor."
                                                  : " This phone has no motion sensor, so the wallpaper cannot follow its tilt.")
            ListRow {
                objectName: "blurQualityRow"
                title: "Blur Quality"
                value: page.blurQuality === "full" ? "Full" : "Efficient"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("BlurQualityPage.qml"))
            }
            ListRow {
                objectName: "parallaxRow"
                title: "Wallpaper Parallax"
                showSwitch: true
                enabled: KitDevice.hasAccelerometer
                checked: KitDevice.hasAccelerometer && PrefsStore.value("display.parallax", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("display.parallax", on)
            }
        }

        ListSection {
            header: "Text"
            ListRow {
                objectName: "textSizeNav"
                title: "Text Size"
                value: TextSteps.names[Math.max(0, Math.min(TextSteps.count - 1, page.textSize))]
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("TextSizePage.qml"))
            }
            ListRow {
                objectName: "displayBoldText"
                title: "Bold Text"
                showSwitch: true
                checked: PrefsStore.value("accessibility.boldText", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("accessibility.boldText", on)
            }
        }

        ListSection {
            header: "Brightness"
            footer: DisplayService.available ? "" : "This device has no controllable backlight."
            SliderRow {
                objectName: "row-brightness"
                leftGlyph: "display"
                rightGlyph: "display"
                value: DisplayService.brightness
                enabled: DisplayService.available
                opacity: enabled ? 1 : 0.4
                onMoved: (v) => DisplayService.brightness = v
            }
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
