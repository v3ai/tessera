// PasscodePad - title, dots and a round translucent keypad laid out on the
// whole screen (spec lockscreen.md 4.3): title at 118, dots at 154, message at
// 178, the 3 x 4 keypad from 250 and the bottom row (Emergency / Cancel-Delete)
// centred at 790. Give it the full lock layer size.
//
// It only collects digits; the owner verifies `completed(code)` and answers
// with `reject()` (shake + clear) or just goes away. Keys fire on touch-down.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string title: qsTr("Enter Passcode")
    // Dimmed line under the dots (failed attempts, lockout countdown).
    property string message: ""
    property int digits: 6
    // Variable-length entry (PAM backend: the code is the account password, whose
    // length we do not know). No auto-submit; an OK key submits, dots grow with input.
    property bool variableLength: false
    property int maxDigits: 32
    property bool keysEnabled: true
    property string entered: ""
    // "Emergency" in the bottom row: only when an emergency dialer exists.
    property bool emergencyAvailable: false

    // ---- layout (FP4 points, 4.3)
    readonly property real keySize: 78
    readonly property real keyGap: 24
    readonly property real rowGap: 16
    readonly property real titleTop: 118
    readonly property real dotsTop: 154
    readonly property real messageTop: 178
    readonly property real keypadTop: 250
    readonly property real bottomRowCenter: 790
    readonly property real dotSize: 13
    readonly property real dotPitch: 24
    readonly property real bottomInset: 40

    // Key ticks are off unless the user turned keyboard haptics on (no setting UI yet: future key).
    readonly property bool keyHaptics: SettingsStore.revision >= 0 && SettingsStore.value("sound.keyboardHaptics", false) === true
    function _tick() { if (keyHaptics) Haptics.selection() }

    signal completed(string code)
    signal cancelled()
    signal emergencyRequested()

    // Dot-row offset, sprung (shake on a wrong code).
    readonly property real shakeOffset: _shake.value

    implicitWidth: Theme.screenWidth
    implicitHeight: Theme.screenHeight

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
        if (ShellState.reduceMotion) {
            // Reduce Motion: a 2-step 6 pt nudge instead of the springy shake.
            _shake.snapTo(6)
            _nudge.restart()
        } else {
            _shake.snapTo(22)
            _shake.animateTo(0, -2600)
        }
        _clearTimer.restart()
    }
    Timer { id: _nudge; interval: 90; onTriggered: root._nudgeStep() }
    function _nudgeStep() {
        if (_shake.value > 0) {
            _shake.snapTo(-6)
            _nudge.restart()
        } else {
            _shake.snapTo(0)
        }
    }

    SpringValue {
        id: _shake
        preset: ({ response: 0.22, dampingFraction: 0.32 })
        epsilon: 0.05
    }
    Timer { id: _clearTimer; interval: 380; onTriggered: root.clear() }

    ShellText {
        objectName: "passcodeTitle"
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.titleTop
        text: root.title
        font: Qt.font({ family: Theme.title3.family, pixelSize: Theme.title3.pixelSize, weight: Font.Normal })
        color: Theme.onWallpaper
    }
    Row {
        objectName: "passcodeDots"
        Accessible.role: Accessible.Indicator
        Accessible.name: root.variableLength ? qsTr("%1 digits entered").arg(root.entered.length)
                                             : qsTr("%1 of %2 digits entered").arg(root.entered.length).arg(root.digits)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.shakeOffset
        y: root.dotsTop
        spacing: root.dotPitch - root.dotSize
        Repeater {
            model: root.variableLength ? Math.max(root.entered.length, 4) : root.digits
            Rectangle {
                required property int index
                width: root.dotSize
                height: root.dotSize
                radius: root.dotSize / 2
                color: index < root.entered.length ? Theme.onWallpaper : "transparent"
                border.width: 1.5
                border.color: Theme.onWallpaper
            }
        }
    }
    ShellText {
        objectName: "passcodeMessage"
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.messageTop
        text: root.message
        font: Theme.footnote
        color: Theme.onWallpaperSecondary
        opacity: root.message.length > 0 ? 1 : 0
    }

    Grid {
        id: keypad
        objectName: "passcodeKeypad"
        y: root.keypadTop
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
                    Accessible.role: Accessible.Button
                    Accessible.name: cell.index < 9 && cell.letters[cell.index]
                                     ? cell.modelData + ", " + cell.letters[cell.index] : String(cell.modelData)
                    Accessible.onPressAction: root.press(cell.modelData)
                    anchors.fill: parent
                    visible: cell.real
                    radius: width / 2
                    color: Theme.veil.pill
                    border.width: 0.5
                    border.color: Theme.veil.cardEdge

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
                            font.pixelSize: 36
                            font.weight: Font.Normal
                            color: keyTap.pressed ? Theme.label : Theme.onWallpaper
                        }
                        // Letters under 2-9; "1" keeps the same baseline with an empty line.
                        ShellText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: cell.index < 9
                            text: cell.index < 9 ? (cell.letters[cell.index] || " ") : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 2
                            color: keyTap.pressed ? Theme.label : Theme.onWallpaper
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

    // OK for variable-length codes: in the empty bottom-left cell of the keypad.
    ShellText {
        objectName: "passcodeOk"
        visible: root.variableLength
        x: keypad.x + (root.keySize - width) / 2
        y: keypad.y + 3 * (root.keySize + root.rowGap) + (root.keySize - height) / 2
        text: qsTr("OK")
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (okTap.enabled) root.submit()
        font: Theme.body
        color: Theme.onWallpaper
        opacity: root.entered.length === 0 ? 0.3 : (okTap.pressed ? 0.5 : 1)
        TapHandler {
            id: okTap
            margin: 20
            enabled: root.variableLength && root.entered.length > 0 && root.keysEnabled
            onTapped: root.submit()
        }
    }

    // Bottom row: Emergency (left, when available) and Cancel / Delete (right).
    ShellText {
        objectName: "passcodeEmergency"
        visible: root.emergencyAvailable
        x: root.bottomInset
        y: root.bottomRowCenter - height / 2
        text: qsTr("Emergency")
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: root.emergencyRequested()
        font: Theme.body
        color: Theme.onWallpaper
        opacity: emergencyTap.pressed ? 0.5 : 1
        TapHandler {
            id: emergencyTap
            margin: Math.max(0, (44 - parent.height) / 2) + 6
            onTapped: root.emergencyRequested()
        }
    }
    ShellText {
        objectName: "passcodeCancel"
        x: root.width - root.bottomInset - width
        y: root.bottomRowCenter - height / 2
        text: root.entered.length > 0 ? qsTr("Delete") : qsTr("Cancel")
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: root.entered.length > 0 ? root.backspace() : root.cancelled()
        font: Theme.body
        color: Theme.onWallpaper
        opacity: cancelTap.pressed ? 0.5 : 1
        TapHandler {
            id: cancelTap
            // 44 pt hit area (and a little more) around the label.
            margin: Math.max(0, (44 - parent.height) / 2) + 6
            onTapped: {
                if (root.entered.length > 0)
                    root.backspace()
                else
                    root.cancelled()
            }
        }
    }
}
