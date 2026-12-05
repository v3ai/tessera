// CCSliderExpanded — the brightness or volume slider blown up (overlays spec 4.6):
// a 320 x 440 platter with a title, a tall 112 x 300 slider and, for brightness,
// three 56 pt round toggles (Appearance, Night light, Auto-brightness); for
// volume, the output list (only the phone speaker until audio exposes outputs).
// The host animates its geometry from the small slider.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    property string kind: "brightness"      // "brightness" | "volume"
    // A finger is on the tall slider (from the press on).
    readonly property bool sliderPressed: tall.pressed
    property real contentOpacity: 1

    readonly property real value: kind === "brightness" ? Display.brightness
                                                        : (Audio.muted ? 0 : Audio.volume)
    function setValue(v: var): void {
        if (kind === "brightness") {
            Display.brightness = Math.max(0.01, v)
        } else {
            if (v > 0 && Audio.muted)
                Audio.muted = false
            Audio.volume = v
        }
    }

    Material {
        anchors.fill: parent
        kind: "overlay"
        radius: Theme.radius.widget
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.widget
        color: Theme.dimmer
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.widget
        color: Theme.tileOff
    }

    Item {
        anchors.fill: parent
        opacity: root.contentOpacity

        ShellText {
            objectName: "expandedSliderTitle"
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.spacing.l
            text: root.kind === "brightness" ? qsTr("Brightness") : qsTr("Volume")
            font: Theme.headline
            color: Theme.onWallpaper
        }

        CCSlider {
            id: tall
            objectName: "expandedSlider"
            width: CCStyle.tallSliderWidth
            height: CCStyle.tallSliderHeight
            radius: CCStyle.tallSliderRadius
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.spacing.l + 34
            expandable: false
            value: root.value
            icon: root.kind === "brightness" ? "sun"
                : value <= 0 ? "audio-volume-muted-symbolic"
                : value < 0.33 ? "audio-volume-low-symbolic"
                : value < 0.66 ? "audio-volume-medium-symbolic"
                : "audio-volume-high-symbolic"
            glyphSize: 30
            onMoved: (v) => root.setValue(v)
        }

        // Brightness: three round toggles with labels.
        Row {
            objectName: "brightnessToggles"
            visible: root.kind === "brightness"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: tall.bottom
            anchors.topMargin: Theme.spacing.l
            spacing: Theme.spacing.xl
            RoundToggle {
                objectName: "appearanceToggle"
                icon: "appearance"
                label: ShellState.darkMode ? qsTr("Dark") : qsTr("Light")
                on: ShellState.darkMode
                onToggled: ShellState.darkMode = !ShellState.darkMode
            }
            RoundToggle {
                objectName: "nightLightToggle"
                icon: "night-light-symbolic"
                label: qsTr("Night light")
                on: Display.nightShift
                onColor: Theme.orange
                onToggled: Display.nightShift = !Display.nightShift
            }
            RoundToggle {
                objectName: "autoBrightnessToggle"
                visible: DeviceCapabilities.hasAmbientLight   // no light sensor, no automatic brightness
                icon: "display-brightness-symbolic"
                label: qsTr("Auto")
                on: Display.autoBrightness
                onToggled: Display.autoBrightness = !Display.autoBrightness
            }
        }

        // Volume: output devices (stub: the phone speaker).
        Column {
            objectName: "outputList"
            visible: root.kind === "volume"
            anchors.top: tall.bottom
            anchors.topMargin: Theme.spacing.l
            x: Theme.spacing.l
            width: parent.width - 2 * Theme.spacing.l
            Item {
                objectName: "outputRow"
                width: parent.width
                height: CCStyle.outputRowHeight
                CCGlyph {
                    id: spk
                    anchors.verticalCenter: parent.verticalCenter
                    name: "audio-speakers-symbolic"
                    size: 22
                    color: Theme.onWallpaper
                }
                ShellText {
                    anchors.left: spk.right
                    anchors.leftMargin: Theme.spacing.m
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Phone speaker")
                    font: Theme.body
                    color: Theme.onWallpaper
                }
                CCGlyph {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    name: "object-select-symbolic"
                    size: 20
                    color: Theme.blue
                }
            }
        }
    }

    component RoundToggle: Item {
        id: tg
        property string icon
        property string label
        property bool on: false
        property color onColor: Theme.tileOn
        signal toggled()
        width: CCStyle.toggleSize + Theme.spacing.s
        height: CCStyle.toggleSize + Theme.spacing.xs + 18
        opacity: enabled ? 1 : 0.4
        Accessible.role: Accessible.CheckBox
        Accessible.name: label
        Accessible.checked: on
        Rectangle {
            id: disc
            width: CCStyle.toggleSize
            height: width
            radius: width / 2
            anchors.horizontalCenter: parent.horizontalCenter
            color: tg.on ? tg.onColor : Theme.tileOff
            scale: ta.pressed ? 0.92 : 1
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }
            CCGlyph {
                anchors.centerIn: parent
                name: tg.icon
                size: 24
                color: tg.on && tg.onColor === Theme.tileOn ? Theme.tileGlyphOn : Theme.onWallpaper
            }
        }
        ShellText {
            anchors.top: disc.bottom
            anchors.topMargin: Theme.spacing.xs
            anchors.horizontalCenter: parent.horizontalCenter
            text: tg.label
            font: Theme.caption1
            color: Theme.onWallpaper
        }
        TapHandler {
            id: ta
            enabled: tg.enabled
            onTapped: {
                Haptics.selection()
                tg.toggled()
            }
        }
    }
}
