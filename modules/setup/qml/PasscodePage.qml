// PasscodePage — the passcode is the account password (docs/specs/biometrics.md 4, task SU-1):
// create a passcode, confirm it, then `passcodeAuth.changeCode(old, new, kind)` changes the
// account password (also used to log in, for sudo and SSH). The old password is the install
// default (`installPassword`, the mock backend's code in mock mode), so nobody has to type it;
// only when that is refused ("wrongOld": the image was installed with another password) does the
// page ask for the install password once and then sets the code already chosen.
// "Passcode Options" under the keypad picks the format (biometrics 4.1): 4 digits (the default)
// or 6 (submitted on the last digit), or a custom numeric code of 4..32 digits (Next).
// Phases: "create" -> "confirm" -> "saving" -> "set" (+ "old" when the password is asked).
// "Set Up Later" skips it. Nothing is written to settings.json (the legacy pbkdf2 record is gone).
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_passcode"
    readonly property var store: assistant.store
    readonly property var auth: store ? store.passcodeAuth : null

    property string phase: "create"   // old | create | confirm | saving | set
    property string entry: ""
    property string first: ""
    property string oldCode: ""
    property string message
    // The account password was changed in this run: the next change starts from it.
    property bool codeSet: false
    // Old password typed on the keyboard (letters) instead of the keypad.
    property bool keyboardMode: false
    property string lastError: ""
    // The account password a fresh install has (docs/INSTALL-FP4.md); the mock backend's own code.
    readonly property string installPassword: "147147"
    readonly property string defaultOld: auth && auth.backend === "mock" && auth.mockCode ? auth.mockCode
                                                                                          : installPassword
    // The install default was refused: the password has to be typed (kept for this run).
    property bool askOld: false
    // A confirmed new code waiting for the install password ("" = none) and its format.
    property string pendingCode: ""
    property string pendingKind: "digits"
    // Format of the new code: "digits" (4 or 6, auto-submit) or "custom" (4..32 digits, Next).
    property string newKind: "digits"
    property int newLength: 4
    readonly property bool custom: newKind === "custom"
    // Digits of a fixed-length code; 0 for custom.
    readonly property int length: custom ? 0 : newLength
    readonly property int maxOld: 32
    readonly property int minCustom: 4
    // Length of the code just set (dots of the "set" phase).
    property int setLength: 4
    readonly property int dotCount: !custom ? newLength
                                  : Math.max(minCustom, phase === "set" ? setLength : entry.length)
    readonly property bool optionsOpen: options.shown
    readonly property string createSubtitle: qsTr("A passcode keeps your data safe when the screen is locked. It also becomes the password of this phone's account.")
    // The longest keypad-phase subtitle reserves its height: the keypad does not move between
    // "Create" (3 lines) and "Confirm" (1 line).
    subtitleReserve: measure.height
    // Keypad scale: 1 when the content fits the area (FP4), smaller on short screens.
    readonly property real fullContentHeight: 14 + 2 * Theme.spacing.xxxl + 4 * 74 + 3 * Theme.spacing.m + 20
    readonly property real fit: Math.max(0.55, Math.min(1, contentArea.height / fullContentHeight))
    // Dots of long custom codes shrink to stay on screen.
    readonly property real dotPitch: Math.min(14 + Theme.spacing.l, (page.width - 2 * Theme.margin) / Math.max(1, dotCount))
    readonly property real dotSize: Math.min(14, Math.max(4, dotPitch - 6))

    title: phase === "old" ? (codeSet ? qsTr("Enter Your Passcode") : qsTr("Enter Password"))
         : phase === "create" ? qsTr("Create a Passcode")
         : phase === "confirm" || phase === "saving" ? qsTr("Confirm Your Passcode")
         : qsTr("Passcode Set")
    subtitle: phase === "set" ? qsTr("Your passcode protects this device when it is locked. It is also the password of this phone's account, for logging in, sudo and SSH.")
            : message.length > 0 ? message
            : phase === "old" ? (codeSet ? qsTr("Enter your current passcode to change it.")
                                 : pendingCode.length > 0 ? qsTr("Enter the password you chose when installing to finish setting your passcode.")
                                 : qsTr("Enter the password you chose when installing."))
            : phase === "create" ? createSubtitle
            : custom ? qsTr("Enter the same passcode again.")
            : newLength === 4 ? qsTr("Enter the same four digits again.")
            : qsTr("Enter the same six digits again.")
    primaryText: phase === "set" ? qsTr("Continue")
               : phase === "old" || (custom && (phase === "create" || phase === "confirm")) ? qsTr("Next") : ""
    primaryEnabled: phase === "old" ? entry.length > 0
                  : phase === "create" || phase === "confirm" ? (!custom || entry.length >= minCustom) && !locked
                  : true
    secondaryText: phase === "set" ? qsTr("Change Passcode") : codeSet ? qsTr("Cancel") : qsTr("Set Up Later")
    // Nothing under the options sheet reacts while it is up or leaving (a tap on a row must not
    // also press the key or button below it).
    interactive: !options.visible && phase !== "saving"

    // Key ticks follow Settings > Keyboard > Keyboard Haptics (`keyboard.haptics`, default off),
    // like the lock screen's passcode pad and the on-screen keyboard.
    readonly property bool keyHaptics: SettingsStore.revision >= 0 && SettingsStore.value("keyboard.haptics", false) === true
    function _keyTick(): void { if (keyHaptics) Haptics.selection() }

    function press(digit: var): void {
        const max = phase === "old" || custom ? maxOld : length
        if (phase === "set" || entry.length >= max || locked || optionsOpen)
            return
        _keyTick()
        entry += digit
        message = ""
        if (phase !== "old" && !custom && entry.length === length)
            evaluate.restart()
    }
    // Custom format: Next submits the new code (4..32 digits).
    function submitCustom(): void {
        if (!custom || (phase !== "create" && phase !== "confirm") || entry.length < minCustom || locked)
            return
        Haptics.selection()
        evaluate.restart()
    }
    // "Passcode Options": the format of the new code. Starts the entry over.
    function chooseFormat(kind: var, len: var): void {
        newKind = kind === "custom" ? "custom" : "digits"
        newLength = kind === "custom" ? 0 : (len === 4 ? 4 : 6)
        entry = ""
        first = ""
        message = ""
        if (phase === "confirm")
            phase = "create"
    }
    function erase(): void {
        if (entry.length === 0 || locked)
            return
        _keyTick()
        entry = entry.slice(0, -1)
    }
    // Old password entered (Next / Return).
    function submitOld(): void {
        if (phase !== "old" || entry.length === 0 || locked)
            return
        Haptics.selection()
        oldCode = entry
        entry = ""
        message = ""
        setKeyboardMode(false)
        if (pendingCode.length > 0 && !codeSet) {
            // the new code was chosen already: set it with the password just typed
            if (!auth) { fail(qsTr("The passcode could not be changed."), "create"); return }
            phase = "saving"
            lastError = ""
            auth.changeCode(oldCode, pendingCode, pendingKind)
            return
        }
        phase = "create"
    }
    function setKeyboardMode(on: var): void {
        keyboardMode = on
        if (on)
            oldField.forceActiveFocus()
        else
            oldField.focus = false
    }
    function reset(): void {
        phase = codeSet ? "set" : (askOld ? "old" : "create")
        entry = ""
        first = ""
        oldCode = codeSet || askOld ? "" : defaultOld
        pendingCode = ""
        message = ""
        if (!codeSet) {
            newKind = "digits"
            newLength = 4
        }
        options.hide()
        setKeyboardMode(false)
    }
    function fail(text: var, toPhase: var): void {
        Haptics.notification(Haptics.Error)
        shake.snapTo(16)
        shake.animateTo(0)
        entry = ""
        first = ""
        if (toPhase === "old")
            oldCode = ""
        else if (!codeSet && !askOld)
            oldCode = defaultOld
        if (toPhase !== "old")
            pendingCode = ""
        phase = toPhase
        message = text
    }
    property bool locked: evaluate.running || phase === "saving"
    readonly property alias keypad: pad

    // Leaving is blocked while the password is being changed (touch, Back, edge swipe), and the
    // result is recorded even if the page is not current any more, so it can never be lost.
    Binding { target: page.assistant; property: "leaveBlocked"; value: page.phase === "saving"; when: page.assistant !== null }
    onCurrentChanged: if (!current && phase !== "saving") reset()
    Component.onCompleted: reset()
    onPrimaryClicked: phase === "old" ? submitOld() : phase === "set" ? assistant.next() : submitCustom()
    onSecondaryClicked: {
        if (phase === "set") {
            // Change it again: the passcode just set is the old password now.
            phase = "old"
            message = ""
        } else if (codeSet) {
            // Cancel the change: the passcode that was set stays.
            reset()
        } else {
            first = ""
            entry = ""
            oldCode = ""
            pendingCode = ""
            setKeyboardMode(false)
            assistant.next()
        }
    }

    Timer {
        id: evaluate
        interval: 160 // let the last dot fill before the page reacts
        onTriggered: {
            if (page.phase === "create") {
                page.first = page.entry
                page.entry = ""
                page.phase = "confirm"
            } else if (page.entry !== page.first) {
                page.fail(qsTr("The passcodes did not match. Try again."), "create")
            } else if (!page.auth) {
                page.fail(qsTr("The passcode could not be changed."), "create")
            } else {
                page.phase = "saving"
                page.lastError = ""
                page.auth.changeCode(page.oldCode, page.entry, page.newKind)
            }
        }
    }
    Connections {
        target: page.auth
        ignoreUnknownSignals: true
        function onChangeFinished(ok, error) {
            if (page.phase !== "saving")
                return
            page.lastError = ok ? "" : String(error)
            if (ok) {
                Haptics.notification(Haptics.Success)
                page.setLength = page.pendingCode.length > 0 ? page.pendingCode.length : page.entry.length
                page.entry = ""
                page.first = ""
                page.oldCode = ""
                page.pendingCode = ""
                page.codeSet = true
                page.phase = "set"
            } else if (error === "wrongOld" && !page.codeSet && !page.askOld) {
                // The install default was not this device's password: ask for it once and keep
                // the code just confirmed (no error shake, nothing was typed wrong).
                page.askOld = true
                page.pendingCode = page.entry
                page.pendingKind = page.newKind
                page.entry = ""
                page.first = ""
                page.oldCode = ""
                page.message = ""
                page.phase = "old"
            } else if (error === "wrongOld") {
                page.fail(page.codeSet ? qsTr("That passcode is not correct. Try again.")
                                       : qsTr("That password is not correct. Try again."), "old")
            } else if (error === "delayed") {
                page.fail(qsTr("Too many attempts. Try again later."), "old")
            } else if (error === "invalidNew" || error === "rejected") {
                page.fail(qsTr("This passcode cannot be used. Try another one."), "create")
            } else {
                page.fail(qsTr("The passcode could not be changed. Try again."),
                          page.codeSet || page.askOld ? "old" : "create")
            }
        }
    }
    SpringValue { id: shake; preset: Motion.bouncy }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        spacing: Math.round(Theme.spacing.xxxl * page.fit)

        ShellText {
            id: measure
            visible: false
            width: page.width - 2 * (Theme.margin + Theme.spacing.s)
            text: page.createSubtitle
            font: Theme.callout
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
        Row {
            id: dots
            objectName: "dots"
            visible: page.phase !== "old"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: page.dotPitch - page.dotSize
            transform: Translate { x: shake.value }
            Repeater {
                model: page.dotCount
                Rectangle {
                    required property int index
                    readonly property bool filled: page.phase === "set" || page.phase === "saving"
                                                   || index < page.entry.length
                    width: page.dotSize
                    height: page.dotSize
                    radius: page.dotSize / 2
                    color: filled ? (page.phase === "set" ? Theme.green : Theme.label) : "transparent"
                    border.width: 1.5
                    border.color: filled ? (page.phase === "set" ? Theme.green : Theme.label) : Theme.tertiaryLabel
                    scale: filled ? 1 : 0.9
                    Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
                }
            }
        }

        // Old password: any length; keypad digits or (letters) the keyboard.
        Column {
            id: oldEntry
            visible: page.phase === "old"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacing.s
            transform: Translate { x: shake.value }
            Rectangle {
                id: oldBox
                objectName: "oldFieldBox"
                anchors.horizontalCenter: parent.horizontalCenter
                width: 260
                height: 44
                radius: Theme.radius.medium
                color: Theme.fill
                border.width: oldField.activeFocus ? 1.5 : 0
                border.color: Theme.accent
                TextInput {
                    id: oldField
                    objectName: "oldField"
                    anchors.fill: parent
                    anchors.leftMargin: Theme.spacing.m
                    anchors.rightMargin: Theme.spacing.m
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: TextInput.AlignHCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    font: Theme.title3
                    color: Theme.label
                    maximumLength: page.maxOld
                    readOnly: !page.keyboardMode || page.locked
                    activeFocusOnPress: page.keyboardMode
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    text: page.entry
                    onTextEdited: page.entry = text
                    onAccepted: page.submitOld()
                }
            }
            ShellText {
                id: keyboardLink
                objectName: "useKeyboard"
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.keyboardMode ? qsTr("Use Keypad") : qsTr("Use Keyboard")
                font: Theme.subheadline
                color: Theme.accent
                opacity: keyboardTap.pressed ? 0.4 : 1
                Accessible.role: Accessible.Button
                Accessible.name: text
                TapHandler {
                    id: keyboardTap
                    margin: 10
                    onTapped: {
                        Haptics.selection()
                        page.setKeyboardMode(!page.keyboardMode)
                    }
                }
            }
        }

        Grid {
            id: pad
            objectName: "keypad"
            visible: page.phase !== "set" && !page.keyboardMode
            opacity: page.phase === "saving" ? 0.4 : 1
            columns: 3
            rowSpacing: Math.round(Theme.spacing.m * page.fit)
            columnSpacing: Math.round(Theme.spacing.xl * page.fit)
            anchors.horizontalCenter: parent.horizontalCenter
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<"]
                Item {
                    id: key
                    required property string modelData
                    objectName: modelData === "<" ? "keyDelete" : (modelData === "" ? "keyBlank" : "key" + modelData)
                    width: Math.round(74 * page.fit)
                    height: width
                    Accessible.role: modelData === "" ? Accessible.NoRole : Accessible.Button
                    Accessible.name: modelData === "<" ? qsTr("Delete") : modelData
                    Accessible.ignored: modelData === ""
                    Accessible.onPressAction: modelData === "<" ? page.erase() : page.press(modelData)
                    opacity: modelData === "" ? 0 : 1
                    enabled: modelData !== ""
                    scale: tap.pressed ? 0.94 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: key.modelData === "<" ? "transparent" : Theme.fill
                        opacity: key.modelData === "<" ? 1 : (tap.pressed ? 1 : 0.55)
                        Behavior on opacity { SpringBehavior { preset: Motion.snappy } }
                    }
                    ShellText {
                        visible: key.modelData !== "<"
                        anchors.centerIn: parent
                        text: key.modelData
                        font.family: Theme.displayFontFamily
                        font.pixelSize: Math.round(30 * page.fit)
                        font.weight: Font.Normal
                    }
                    Chevron {
                        visible: key.modelData === "<"
                        anchors.centerIn: parent
                        color: Theme.label
                        opacity: page.entry.length > 0 ? 1 : 0.3
                    }
                    TapHandler {
                        id: tap
                        onTapped: key.modelData === "<" ? page.erase() : page.press(key.modelData)
                    }
                }
            }
        }

        // The format of the new code (biometrics 4.1), under the keypad before the first digit.
        ShellText {
            id: optionsLink
            objectName: "passcodeOptions"
            anchors.horizontalCenter: parent.horizontalCenter
            // Kept in the layout while the new code is typed so the keypad does not move.
            visible: page.phase === "create" || page.phase === "confirm" || page.phase === "saving"
            opacity: page.phase === "create" && page.entry.length === 0 && !page.locked
                     ? (optionsTap.pressed ? 0.4 : 1) : 0
            text: qsTr("Passcode Options")
            font: Theme.subheadline
            color: Theme.accent
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: options.show()
            TapHandler {
                id: optionsTap
                enabled: optionsLink.opacity > 0
                margin: 12
                onTapped: {
                    Haptics.selection()
                    options.show()
                }
            }
        }

        // Face unlock is offered later, from Settings (biometrics spec, SU-1).
        Column {
            id: faceLater
            objectName: "faceLater"
            visible: page.phase === "set"
            anchors.horizontalCenter: parent.horizontalCenter
            width: page.width - 2 * (Theme.margin + Theme.spacing.s)
            spacing: Theme.spacing.xs
            ShellText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Set Up Face Unlock Later")
                font: Theme.headline
                color: Theme.label
            }
            ShellText {
                width: parent.width
                text: qsTr("Unlock by looking at your phone. You can add your face any time in Settings.")
                font: Theme.footnote
                color: Theme.secondaryLabel
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
        }
    }

    // ---- "Passcode Options" action sheet: over the whole page, including its buttons.
    Item {
        id: options
        objectName: "passcodeOptionsSheet"
        parent: page
        anchors.fill: parent
        z: 10
        property bool shown: false
        visible: sheetIn.value > 0.002
        function show(): void { shown = true; sheetIn.animateTo(1) }
        function hide(): void { shown = false; sheetIn.animateTo(0) }
        function choose(kind: var, len: var): void {
            hide()
            Haptics.selection()
            page.chooseFormat(kind, len)
        }
        SpringValue { id: sheetIn; preset: Motion.snappy }

        Rectangle {
            anchors.fill: parent
            color: Theme.dim.modal
            opacity: sheetIn.value
        }
        // A tap outside the rows closes the sheet.
        MouseArea {
            anchors.fill: parent
            onClicked: options.hide()
        }
        Column {
            x: Theme.spacing.s
            width: parent.width - 2 * Theme.spacing.s
            y: parent.height - Theme.safeArea.bottom - height
               + (1 - sheetIn.value) * (height + Theme.safeArea.bottom + Theme.spacing.l)
            spacing: Theme.spacing.s

            component SheetRow: Item {
                id: sheetRow
                property string label
                property bool bold: false
                property bool last: false
                property bool current: false
                signal chosen()
                width: parent ? parent.width : 0
                height: 57
                Accessible.role: Accessible.Button
                Accessible.name: label
                Accessible.checked: current
                Accessible.onPressAction: chosen()
                Rectangle {
                    anchors.fill: parent
                    color: Theme.label
                    opacity: rowTap.pressed ? 0.12 : 0
                }
                Checkmark {
                    visible: sheetRow.current
                    objectName: "currentFormat"
                    x: Theme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.accent
                }
                ShellText {
                    anchors.centerIn: parent
                    text: sheetRow.label
                    font: Qt.font({ family: Theme.body.family, pixelSize: Theme.body.pixelSize + 3,
                                    weight: sheetRow.bold ? Font.DemiBold : Font.Normal })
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

            Rectangle {
                width: parent.width
                height: choices.height
                radius: Theme.radius.large
                color: Theme.elevated.secondaryBackground
                Column {
                    id: choices
                    width: parent.width
                    ShellText {
                        objectName: "passcodeOptionsMessage"
                        x: Theme.margin
                        width: parent.width - 2 * Theme.margin
                        topPadding: Theme.spacing.m
                        bottomPadding: Theme.spacing.m
                        text: qsTr("A 4-digit code is much easier to guess. Your passcode is also the password for logging in, sudo and SSH.")
                        font: Theme.footnote
                        color: Theme.secondaryLabel
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        elide: Text.ElideNone
                    }
                    Rectangle { width: parent.width; height: 0.5; color: Theme.separator }
                    SheetRow {
                        objectName: "passcodeOption4"
                        label: qsTr("4-Digit Numeric Code")
                        current: !page.custom && page.newLength === 4
                        onChosen: options.choose("digits", 4)
                    }
                    SheetRow {
                        objectName: "passcodeOption6"
                        label: qsTr("6-Digit Numeric Code")
                        current: !page.custom && page.newLength === 6
                        onChosen: options.choose("digits", 6)
                    }
                    SheetRow {
                        objectName: "passcodeOptionCustom"
                        label: qsTr("Custom Numeric Code")
                        current: page.custom
                        last: true
                        onChosen: options.choose("custom", 0)
                    }
                }
            }
            Rectangle {
                width: parent.width
                height: 57
                radius: Theme.radius.large
                color: Theme.elevated.secondaryBackground
                SheetRow {
                    objectName: "passcodeOptionsCancel"
                    anchors.fill: parent
                    label: qsTr("Cancel")
                    bold: true
                    last: true
                    onChosen: options.hide()
                }
            }
        }
    }
}
