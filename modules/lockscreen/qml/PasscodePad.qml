// PasscodePad - title, dots and a round translucent keypad laid out on the
// whole screen (spec lockscreen.md 4.3, biometrics.md 4.3): title at 118, dots at 154,
// message at 178, the 3 x 4 keypad from 328 and the bottom row (Emergency / Cancel-Delete)
// centred at 790. Give it the full lock layer size.
//
// It only collects digits; the owner verifies `completed(code)` and answers with
// `reject()` (error haptic, shake, all dots empty together 380 ms later) or `accept()`
// (success haptic, dots stay filled). Keys fire on touch-down.
//
// Digits mode submits itself on the last digit (no OK key); custom mode ("variableLength")
// has OK in the grid cell right of 0. The cell left of 0 holds the face key when
// `faceKeyVisible`. Input typed while a code is being checked is dropped, not queued.
// Custom mode also offers "Use Keyboard": a password field with the on-screen keyboard for
// account passwords with letters.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string title: qsTr("Enter Passcode")
    // Dimmed line under the dots (failed attempts, delay, face reason).
    property string message: ""
    // The message line is the tappable "Passcode Options" (format assumed, 2+ failures).
    property bool optionsAvailable: false
    property int digits: 6
    // Variable-length entry (custom format). No auto-submit; an OK key submits, dots grow with input.
    property bool variableLength: false
    property int maxDigits: 32
    property bool keysEnabled: true
    // The keypad shows it cannot be used (passcode delay): 40 %.
    property bool dimmed: false
    // A code is being checked; dims the keypad only when that takes longer than 150 ms.
    property bool busy: false
    property string entered: ""
    // "Emergency" in the bottom row: only when an emergency dialer exists.
    property bool emergencyAvailable: false
    // Face key (left of 0): visible, pulsing while a scan runs, dimmed when face unlock is unavailable now.
    property bool faceKeyVisible: false
    property bool faceScanning: false
    property bool faceDimmed: false
    // Custom mode: typing on the on-screen keyboard instead of the keypad (account passwords with letters).
    property bool keyboardMode: false
    readonly property bool optionsOpen: optionsSheet.shown
    // What the options sheet blurs (the lock screen passes its wallpaper: the pad is not in the underlay).
    property Item backdropSource: null

    // ---- layout (FP4 points, 4.3)
    // Everything vertical scales with the height (1 on the FP4's 851 pt, down to 0.6 on short
    // screens) so the keypad and the bottom row always fit; the bottom row hangs off the bottom.
    readonly property real layoutScale: Math.max(0.6, Math.min(1, height / 851))
    readonly property real keySize: Math.round(78 * layoutScale)
    readonly property real keyGap: Math.round(24 * layoutScale)
    readonly property real rowGap: Math.round(16 * layoutScale)
    readonly property real titleTop: Math.round(118 * layoutScale)
    readonly property real dotsTop: Math.round(154 * layoutScale)
    readonly property real messageTop: Math.round(178 * layoutScale)
    readonly property real keypadTop: Math.round(328 * layoutScale)   // one key lower than the reference 250: easier to reach with a thumb
    readonly property real bottomRowCenter: height - Math.round(61 * layoutScale)
    readonly property int dotCount: variableLength ? Math.max(entered.length, 4) : digits
    // Long custom codes: the pitch (and the dot) shrinks so the row stays inside the screen.
    readonly property real dotPitch: Math.min(24, (width - 2 * bottomInset) / Math.max(1, dotCount))
    readonly property real dotSize: Math.min(13, Math.max(4, dotPitch - 6))
    readonly property real bottomInset: 40
    readonly property real hitMin: 44

    // Key ticks follow the Settings > Keyboard > Haptics switch (`keyboard.haptics`, default off).
    // The older `sound.keyboardHaptics` is read only when `keyboard.haptics` was never set.
    readonly property bool keyHaptics: {
        if (SettingsStore.revision < 0) return false
        if (SettingsStore.contains("keyboard.haptics")) return SettingsStore.value("keyboard.haptics", false) === true
        return SettingsStore.value("sound.keyboardHaptics", false) === true
    }
    function _tick(): void { if (keyHaptics) Haptics.selection() }

    signal completed(string code)
    signal cancelled()
    signal emergencyRequested()
    signal faceRequested()
    // "Passcode Options" choice: ("digits", 4 | 6) or ("custom", 0).
    signal formatChosen(string kind, int length)

    // Dot-row offset, sprung (shake on a wrong code).
    readonly property real shakeOffset: _shake.value
    // Input is taken right now (not while checking, shaking or delayed).
    readonly property bool accepting: keysEnabled && !busy && !_submitting && !_rejecting && !optionsOpen

    property bool _submitting: false
    property bool _rejecting: false

    implicitWidth: Theme.screenWidth
    implicitHeight: Theme.screenHeight

    function press(digit: var): void {
        if (!accepting || keyboardMode || entered.length >= (variableLength ? maxDigits : digits))
            return
        _tick()
        entered += digit
        if (!variableLength && entered.length === digits) {
            // Paint the filled dot first, verify on the next turn of the event loop (4.4).
            _submitting = true
            Qt.callLater(root._submit)
        }
    }
    // The code handed to the owner last (cleared with the entry); the owner may learn its length.
    property string lastSubmitted: ""
    function _submit(): void {
        if (!_submitting)
            return
        lastSubmitted = keyboardMode ? field.text : entered
        completed(lastSubmitted)
        // An owner that answers without a busy phase (or ignored the code) must not wedge the pad.
        if (!busy && !_rejecting)
            _submitting = false
    }
    function submit(): void {
        if (!accepting || !variableLength)
            return
        const code = keyboardMode ? field.text : entered
        if (code.length === 0)
            return
        _tick()
        _submitting = true
        Qt.callLater(root._submit)
    }
    function backspace(): void {
        if (entered.length === 0 || !accepting)
            return
        _tick()
        entered = entered.slice(0, -1)
    }
    function clear(): void {
        _clearTimer.stop()
        entered = ""
        lastSubmitted = ""
        field.text = ""
        _submitting = false
        _rejecting = false
    }
    // Back to the keypad and closed sheet (the pad went away).
    function resetMode(): void {
        clear()
        keyboardMode = false
        optionsSheet.hide()
    }
    // Wrong code: error haptic, dots shake, all dots empty together 380 ms after the shake starts.
    function reject(): void {
        _submitting = false
        _rejecting = true
        Haptics.notification(Haptics.Error)
        if (ShellState.reduceMotion) {
            // Reduce Motion: two 6 pt nudges instead of the springy shake.
            _shake.snapTo(6)
            _nudge.restart()
        } else {
            _shake.snapTo(22)
            _shake.animateTo(0, -2600)
        }
        _clearTimer.restart()
    }
    // Correct code: success haptic, the dots stay filled while the layer leaves.
    function accept(): void {
        _submitting = false
        Haptics.notification(Haptics.Success)
    }
    Timer { id: _nudge; interval: 90; onTriggered: root._nudgeStep() }
    function _nudgeStep(): void {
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
    Timer {
        id: _clearTimer
        interval: 380
        onTriggered: {
            root.entered = ""
            root.lastSubmitted = ""
            field.text = ""
            root._rejecting = false
        }
    }

    // Busy longer than 150 ms: the keypad fades to 0.4 (never for quick answers: no flicker).
    property bool _slow: false
    onBusyChanged: {
        if (busy) {
            _slowTimer.restart()
        } else {
            _slowTimer.stop()
            _slow = false
        }
        if (!busy && _submitting)
            _submitting = false
    }
    Timer { id: _slowTimer; interval: 150; onTriggered: root._slow = root.busy }

    // Dots re-layout on a format change (Passcode Options) on Motion.snappy.
    property bool _relayout: false
    onDigitsChanged: _relayoutNow()
    onVariableLengthChanged: {
        _relayoutNow()
        if (!variableLength)
            keyboardMode = false
    }
    function _relayoutNow(): void {
        _relayout = true
        _relayoutTimer.restart()
    }
    Timer { id: _relayoutTimer; interval: 600; onTriggered: root._relayout = false }

    onKeyboardModeChanged: {
        clear()
        if (keyboardMode)
            field.forceActiveFocus()
        else
            field.focus = false
    }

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
        visible: !root.keyboardMode
        spacing: root.dotPitch - root.dotSize
        Repeater {
            model: root.dotCount
            Rectangle {
                required property int index
                width: root.dotSize
                height: root.dotSize
                radius: root.dotSize / 2
                color: index < root.entered.length ? Theme.onWallpaper : "transparent"
                border.width: 1.5
                border.color: Theme.onWallpaper
                Behavior on x {
                    enabled: root._relayout
                    SpringBehavior { preset: Motion.snappy }
                }
            }
        }
    }

    // Keyboard mode: a password field where the dots were.
    Rectangle {
        id: fieldBox
        objectName: "passcodeFieldBox"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.shakeOffset
        y: root.dotsTop - 12
        width: 260
        height: 36
        radius: 10
        visible: root.keyboardMode
        color: Theme.veil.pill
        border.width: 0.5
        border.color: Theme.veil.cardEdge
        TextInput {
            id: field
            objectName: "passcodeField"
            anchors.fill: parent
            anchors.leftMargin: Theme.spacing.m
            anchors.rightMargin: Theme.spacing.m
            verticalAlignment: TextInput.AlignVCenter
            echoMode: TextInput.Password
            passwordCharacter: "•"
            color: Theme.onWallpaper
            selectionColor: Theme.accent
            font: Theme.body
            maximumLength: 64
            readOnly: !root.accepting
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhHiddenText
            Accessible.name: qsTr("Password")
            onAccepted: root.submit()
        }
    }

    // Message line: delay / failures / face reason, or the "Passcode Options" link.
    ShellText {
        objectName: "passcodeMessage"
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.messageTop
        width: Math.min(implicitWidth, root.width - 2 * root.bottomInset)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        visible: !root.optionsAvailable
        text: root.message
        font: Theme.footnote
        color: Theme.onWallpaperSecondary
        opacity: root.message.length > 0 ? 1 : 0
    }
    ShellText {
        id: optionsLink
        objectName: "passcodeOptions"
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.messageTop
        visible: root.optionsAvailable
        text: qsTr("Passcode Options")
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: optionsSheet.show()
        font: Theme.footnote
        color: Theme.onWallpaper   // on the wallpaper the accent blue reads poorly
        opacity: optionsTap.pressed ? 0.5 : 1
        TapHandler {
            id: optionsTap
            margin: Math.max(0, (root.hitMin - optionsLink.height) / 2)
            enabled: root.optionsAvailable && !root.optionsOpen
            onTapped: optionsSheet.show()
        }
    }

    Grid {
        id: keypad
        objectName: "passcodeKeypad"
        y: root.keypadTop
        anchors.horizontalCenter: parent.horizontalCenter
        columns: 3
        columnSpacing: root.keyGap
        rowSpacing: root.rowGap
        visible: !root.keyboardMode
        opacity: root.dimmed || root._slow ? 0.4 : 1
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }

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
                        enabled: root.keysEnabled && !root.keyboardMode
                        onPressedChanged: if (pressed) root.press(cell.modelData)
                    }
                }
            }
        }
    }

    // Face key: the grid cell left of 0 (biometrics 7.6).
    Item {
        id: faceKey
        objectName: "passcodeFaceKey"
        x: keypad.x
        y: keypad.y + 3 * (root.keySize + root.rowGap)
        width: root.keySize
        height: root.keySize
        visible: root.faceKeyVisible && !root.keyboardMode
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Try face unlock again")
        Accessible.onPressAction: root.faceRequested()
        FaceGlyph {
            id: faceGlyph
            anchors.centerIn: parent
            width: 30
            height: 30
            opacity: root.faceDimmed ? 0.4 : (faceTap.pressed ? 0.5 : 1)
            // Pulses while a scan runs (0.8 s period); Reduce Motion: static 0.6.
            SequentialAnimation on opacity {
                running: root.faceScanning && !ShellState.reduceMotion && faceKey.visible
                loops: Animation.Infinite
                onRunningChanged: if (!running) faceGlyph.opacity = Qt.binding(function() {
                    return root.faceDimmed ? 0.4 : (root.faceScanning && ShellState.reduceMotion ? 0.6 : (faceTap.pressed ? 0.5 : 1))
                })
                NumberAnimation { to: 0.45; duration: 400 }
                NumberAnimation { to: 1.0; duration: 400 }
            }
        }
        TapHandler {
            id: faceTap
            enabled: faceKey.visible && root.keysEnabled
            onTapped: root.faceRequested()
        }
    }

    // OK for variable-length codes: the grid cell right of 0 (no circle).
    ShellText {
        objectName: "passcodeOk"
        visible: root.variableLength && !root.keyboardMode
        x: keypad.x + 2 * (root.keySize + root.keyGap) + (root.keySize - width) / 2
        y: keypad.y + 3 * (root.keySize + root.rowGap) + (root.keySize - height) / 2
        text: qsTr("OK")
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (okTap.enabled) root.submit()
        font: Qt.font({ family: Theme.title3.family, pixelSize: Theme.title3.pixelSize, weight: Font.Normal })
        color: Theme.onWallpaper
        opacity: root.entered.length === 0 ? 0.3 : (okTap.pressed ? 0.5 : 1)
        TapHandler {
            id: okTap
            margin: (root.keySize - 24) / 2
            enabled: root.variableLength && root.entered.length > 0 && root.keysEnabled
            onTapped: root.submit()
        }
    }

    // Custom mode: "Use Keyboard" / "Use Keypad" (account passwords with letters, task LS-4).
    ShellText {
        id: modeLink
        objectName: "passcodeUseKeyboard"
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.keyboardMode ? fieldBox.y + fieldBox.height + 56
                             : keypad.y + keypad.height + (root.bottomRowCenter - keypad.y - keypad.height) / 2 - height / 2
        visible: root.variableLength && root.keysEnabled
        text: root.keyboardMode ? qsTr("Use Keypad") : qsTr("Use Keyboard")
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: root.keyboardMode = !root.keyboardMode
        font: Theme.subheadline
        color: Theme.onWallpaper
        opacity: modeTap.pressed ? 0.5 : 1
        TapHandler {
            id: modeTap
            margin: Math.max(0, (root.hitMin - modeLink.height) / 2)
            onTapped: root.keyboardMode = !root.keyboardMode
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
            margin: Math.max(0, (root.hitMin - parent.height) / 2) + 6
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
            margin: Math.max(0, (root.hitMin - parent.height) / 2) + 6
            onTapped: {
                if (root.entered.length > 0)
                    root.backspace()
                else
                    root.cancelled()
            }
        }
    }

    // ---- "Passcode Options" action sheet (4.1)
    Item {
        id: optionsSheet
        objectName: "passcodeOptionsSheet"
        anchors.fill: parent
        property bool shown: false
        visible: sheetIn.value > 0.002
        function show(): void { shown = true; sheetIn.animateTo(1) }
        function hide(): void { shown = false; sheetIn.animateTo(0) }
        function choose(kind: var, length: var): void {
            hide()
            Haptics.selection()
            root.clear()
            root.formatChosen(kind, length)
        }
        SpringValue { id: sheetIn; preset: Motion.snappy }

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.35 * sheetIn.value)
            TapHandler { onTapped: optionsSheet.hide() }
        }
        Column {
            id: sheetColumn
            x: Theme.spacing.s
            width: parent.width - 2 * Theme.spacing.s
            y: parent.height - Theme.safeArea.bottom - height + (1 - sheetIn.value) * (height + Theme.safeArea.bottom + Theme.spacing.l)
            spacing: Theme.spacing.s

            component SheetRow: Item {
                id: sheetRow
                property string label
                property bool bold: false
                property bool first: false
                property bool last: false
                signal chosen()
                width: parent ? parent.width : 0
                height: 57
                Accessible.role: Accessible.Button
                Accessible.name: label
                Accessible.onPressAction: chosen()
                Rectangle {
                    anchors.fill: parent
                    color: Theme.label
                    opacity: rowTap.pressed ? 0.12 : 0
                }
                ShellText {
                    anchors.centerIn: parent
                    text: sheetRow.label
                    font: sheetRow.bold ? Qt.font({ family: Theme.body.family, pixelSize: Theme.body.pixelSize + 3, weight: Font.DemiBold })
                                        : Qt.font({ family: Theme.body.family, pixelSize: Theme.body.pixelSize + 3, weight: Font.Normal })
                    color: Theme.accent
                }
                Rectangle {
                    visible: !sheetRow.last
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 0.5
                    color: Theme.separator
                }
                TapHandler { id: rowTap; onTapped: sheetRow.chosen() }
            }

            Item {
                width: parent.width
                height: choices.height
                Material { anchors.fill: parent; kind: "thick"; radius: Theme.radius.large; source: root.backdropSource ? root.backdropSource : Backdrops.underlay }
                Column {
                    id: choices
                    width: parent.width
                    SheetRow {
                        objectName: "passcodeOption4"
                        label: qsTr("4-Digit Numeric Code")
                        onChosen: optionsSheet.choose("digits", 4)
                    }
                    SheetRow {
                        objectName: "passcodeOption6"
                        label: qsTr("6-Digit Numeric Code")
                        onChosen: optionsSheet.choose("digits", 6)
                    }
                    SheetRow {
                        objectName: "passcodeOptionCustom"
                        label: qsTr("Custom Numeric Code")
                        last: true
                        onChosen: optionsSheet.choose("custom", 0)
                    }
                }
            }
            Item {
                width: parent.width
                height: 57
                Material { anchors.fill: parent; kind: "thick"; radius: Theme.radius.large; source: root.backdropSource ? root.backdropSource : Backdrops.underlay }
                SheetRow {
                    objectName: "passcodeOptionsCancel"
                    anchors.fill: parent
                    label: qsTr("Cancel")
                    bold: true
                    last: true
                    onChosen: optionsSheet.hide()
                }
            }
        }
    }
}
