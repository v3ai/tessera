// PasscodePad - dots and a round translucent keypad.
//
// It only collects digits; the owner verifies `completed(code)` and answers
// with `reject()` (shake + clear) or just goes away. Keys fire on touch-down.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string title: qsTr("Enter Passcode")
    // Dimmed subtitle line under the title (lockout countdown, ...).
    property string message: ""
    property int digits: 6
    // Variable-length entry (PAM backend: the code is the account password, whose
    // length we do not know). No auto-submit; an OK key submits, dots grow with input.
    property bool variableLength: false
    property int maxDigits: 32
    property bool keysEnabled: true
    property string entered: ""
    readonly property real keySize: 76
    readonly property real keyGap: 20
    readonly property real rowGap: 14

    // Key ticks are off unless the user turned keyboard haptics on (no setting UI yet: future key).
    readonly property bool keyHaptics: { SettingsStore.revision; return SettingsStore.value("sound.keyboardHaptics", false) === true }
    function _tick() { if (keyHaptics) Haptics.selection() }

    signal completed(string code)
    signal cancelled()

    // Dot-row offset, sprung (shake on a wrong code).
    readonly property real shakeOffset: _shake.value

    implicitWidth: 3 * keySize + 2 * keyGap
    implicitHeight: header.height + keypad.height + footer.height

    function press(digit) {
        if (!keysEnabled || entered.length >= (variableLength ? maxDigits : digits))
            return
        _tick()
        entered += digit
        if (!variableLength && entered.length === digits)
            completed(entered)
    }
    function submit() {
        if (!keysEnabled || !variableLength || entered.length === 0)
            return
        _tick()
        completed(entered)
    }
    function backspace() {
        if (entered.length === 0 || !keysEnabled)
            return
        _tick()
        entered = entered.slice(0, -1)
    }
    function clear() { entered = "" }
    // Wrong code: error haptic, dots shake, entry cleared.
    function reject() {
        Haptics.notification(Haptics.Error)
        _shake.snapTo(22)
        _shake.animateTo(0, -2600)
        _clearTimer.restart()
    }

    SpringValue {
        id: _shake
        preset: ({ response: 0.22, dampingFraction: 0.32 })
        epsilon: 0.05
    }
    Timer { id: _clearTimer; interval: 380; onTriggered: root.clear() }

    Column {
        id: header
        width: parent.width
        spacing: Theme.spacing.m

        ShellText {
            objectName: "passcodeTitle"
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.title
            font: Theme.headline
            color: Theme.onWallpaper
        }
        Row {
            objectName: "passcodeDots"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: root.shakeOffset
            spacing: 18
            Repeater {
                model: root.variableLength ? Math.max(root.entered.length, 4) : root.digits
                Rectangle {
                    required property int index
                    width: 13
                    height: 13
                    radius: 6.5
                    color: index < root.entered.length ? Theme.onWallpaper : "transparent"
                    border.width: 1.5
                    border.color: Theme.onWallpaper
                }
            }
        }
        ShellText {
            objectName: "passcodeMessage"
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.message
            font: Theme.footnote
            color: Theme.onWallpaperSecondary
            opacity: root.message.length > 0 ? 1 : 0
        }
        Item { width: 1; height: Theme.spacing.m }
    }

    Grid {
        id: keypad
        anchors.top: header.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        columns: 3
        columnSpacing: root.keyGap
        rowSpacing: root.rowGap
        opacity: root.keysEnabled ? 1 : 0.4
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }

        Repeater {
            model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", ""]
            delegate: Item {
                id: cell
                required property string modelData
                required property int index
                readonly property bool real: modelData.length > 0
                readonly property var letters: ["", "ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ"]
                width: root.keySize
                height: root.keySize

                Rectangle {
                    id: keyBg
                    objectName: cell.real ? "key" + cell.modelData : ""
                    anchors.fill: parent
                    visible: cell.real
                    radius: width / 2
                    color: Qt.rgba(1, 1, 1, 0.20)
                    border.width: 0.5
                    border.color: Qt.rgba(1, 1, 1, 0.12)

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Qt.rgba(1, 1, 1, 0.55)
                        opacity: keyTap.pressed ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: keyTap.pressed ? 0 : 320 } }
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: -2
                        ShellText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cell.modelData
                            font.family: Theme.fontFamily
                            font.pixelSize: 34
                            font.weight: Font.Normal
                            color: keyTap.pressed ? "#1C1C1E" : Theme.onWallpaper
                        }
                        ShellText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: cell.index < 9 && cell.index > 0
                            text: cell.index < 9 ? cell.letters[cell.index] : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.5
                            color: keyTap.pressed ? "#1C1C1E" : Theme.onWallpaper
                        }
                    }
                    TapHandler {
                        id: keyTap
                        enabled: root.keysEnabled
                        onPressedChanged: if (pressed) root.press(cell.modelData)
                    }
                }
            }
        }
    }

    Item {
        id: footer
        anchors.top: keypad.bottom
        anchors.topMargin: Theme.spacing.m
        width: parent.width
        height: 44

        ShellText {
            objectName: "passcodeOk"
            visible: root.variableLength
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 6
            text: qsTr("OK")
            font: Theme.body
            color: Theme.onWallpaper
            opacity: root.entered.length === 0 ? 0.3 : (okTap.pressed ? 0.5 : 1)
            TapHandler {
                id: okTap
                margin: 14
                enabled: root.variableLength && root.entered.length > 0 && root.keysEnabled
                onTapped: root.submit()
            }
        }
        ShellText {
            objectName: "passcodeCancel"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: 6
            text: root.entered.length > 0 ? qsTr("Delete") : qsTr("Cancel")
            font: Theme.body
            color: Theme.onWallpaper
            opacity: cancelTap.pressed ? 0.5 : 1
            TapHandler {
                id: cancelTap
                // Fat finger area around the label.
                margin: 14
                onTapped: {
                    if (root.entered.length > 0)
                        root.backspace()
                    else
                        root.cancelled()
                }
            }
        }
    }
}
