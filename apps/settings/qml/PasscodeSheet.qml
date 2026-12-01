import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// Passcode entry flows on a numeric keypad: turn on, change, turn off.
//   sheet.begin("set" | "change" | "off")
// Writes through PasscodeStore (the shell's record format); finished(ok) when the flow completes.
Sheet {
    id: sheet
    objectName: "passcodeSheet"
    detents: ["large"]
    dismissOnDimTap: false

    property string mode: "set"
    property string stage: "enter"        // "old" | "enter" | "confirm"
    property string entry: ""
    property string firstEntry: ""
    property string error: ""
    property int length: 6
    property bool busy: false
    signal finished(bool ok)

    title: mode === "off" ? "Turn Passcode Off" : (mode === "change" ? "Change Passcode" : "Turn Passcode On")
    leading: NavButton { objectName: "passcodeCancel"; text: "Cancel"; onClicked: sheet.dismiss() }

    readonly property string prompt: stage === "old" ? "Enter your passcode"
                                     : (stage === "enter" ? "Enter a new passcode" : "Enter it once more")

    function begin(m) {
        mode = m
        stage = m === "set" ? "enter" : "old"
        length = PasscodeStore.isSet ? PasscodeStore.length : 6
        entry = ""
        firstEntry = ""
        error = ""
        busy = false
        present("large")
    }

    function press(d) {
        if (busy || entry.length >= length || PasscodeStore.retryAfter > 0 && stage === "old")
            return
        KitHaptics.selection()
        entry += d
        error = ""
        if (entry.length === length)
            Qt.callLater(complete)
    }
    function erase() {
        if (entry.length > 0) {
            entry = entry.slice(0, -1)
            KitHaptics.selection()
        }
    }
    function fail(msg) {
        KitHaptics.notification(KitHaptics.Error)
        if (!KitMotion.reduced)
            shake.restart()
        error = msg
        entry = ""
        busy = false
    }
    function complete() {
        if (stage === "old") {
            busy = true
            PasscodeStore.verify(entry)
        } else if (stage === "enter") {
            firstEntry = entry
            entry = ""
            stage = "confirm"
        } else if (entry !== firstEntry) {
            firstEntry = ""
            stage = "enter"
            fail("Passcodes did not match. Try again.")
        } else {
            busy = true                      // the key derivation runs off the UI thread
            PasscodeStore.setAsync(entry)
        }
    }

    Connections {
        target: PasscodeStore
        function onSetFinished(ok) {
            if (!sheet.presented || !sheet.busy)
                return
            sheet.busy = false
            if (ok) {
                KitHaptics.notification(KitHaptics.Success)
                sheet.finished(true)
                sheet.dismiss()
            } else {
                sheet.fail("The passcode could not be saved.")
            }
        }
        function onVerified(ok) {
            if (!sheet.presented || sheet.stage !== "old")
                return
            sheet.busy = false
            if (!ok) {
                const wait = PasscodeStore.retryAfter
                sheet.fail(wait > 0 ? "Too many attempts. Try again in " + wait + " s." : "Incorrect passcode. Try again.")
                return
            }
            if (sheet.mode === "off") {
                PasscodeStore.clear()
                KitHaptics.notification(KitHaptics.Success)
                sheet.finished(true)
                sheet.dismiss()
            } else {
                sheet.entry = ""
                sheet.stage = "enter"
            }
        }
    }

    Column {
        anchors.fill: parent
        anchors.topMargin: KitTheme.spacing.xxxl
        spacing: KitTheme.spacing.xl

        KitText {
            objectName: "passcodePrompt"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            font: KitTheme.title3
            text: sheet.prompt
        }
        Row {
            objectName: "passcodeDots"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14
            transform: Translate { id: dotsShift }
            // A wrong code shakes the dots sideways, like the lock screen.
            SequentialAnimation {
                id: shake
                NumberAnimation { target: dotsShift; property: "x"; to: -14; duration: 50 }
                NumberAnimation { target: dotsShift; property: "x"; to: 12; duration: 70 }
                NumberAnimation { target: dotsShift; property: "x"; to: -9; duration: 70 }
                NumberAnimation { target: dotsShift; property: "x"; to: 5; duration: 60 }
                NumberAnimation { target: dotsShift; property: "x"; to: 0; duration: 60 }
            }
            Repeater {
                model: sheet.length
                delegate: Rectangle {
                    required property int index
                    width: 14
                    height: 14
                    radius: 7
                    color: index < sheet.entry.length ? KitTheme.label : "transparent"
                    border.width: 1.5
                    border.color: index < sheet.entry.length ? KitTheme.label : KitTheme.tertiaryLabel
                }
            }
        }
        KitText {
            objectName: "passcodeError"
            width: parent.width
            height: 20
            horizontalAlignment: Text.AlignHCenter
            font: KitTheme.footnote
            color: KitTheme.red
            text: sheet.error
        }

        Grid {
            anchors.horizontalCenter: parent.horizontalCenter
            columns: 3
            columnSpacing: 22
            rowSpacing: 14
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<"]
                delegate: Item {
                    id: key
                    required property string modelData
                    objectName: "key-" + (modelData === "<" ? "back" : modelData)
                    width: 74
                    height: 74
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        visible: key.modelData !== "<" && key.modelData !== ""
                        color: area.pressed ? KitTheme.fill : KitTheme.tertiaryFill
                    }
                    KitText {
                        visible: key.modelData !== "<" && key.modelData !== ""
                        anchors.centerIn: parent
                        text: key.modelData
                        font.pixelSize: KitTheme.title1.pixelSize
                        font.weight: Font.Normal
                    }
                    KitIcon {
                        visible: key.modelData === "<"
                        anchors.centerIn: parent
                        path: Glyphs.path("backspace")
                        size: 28
                        color: area.pressed ? KitTheme.secondaryLabel : KitTheme.label
                    }
                    // Bottom-left key: switch between 4 and 6 digits while choosing a new passcode.
                    KitText {
                        visible: key.modelData === "" && sheet.stage === "enter"
                        anchors.centerIn: parent
                        text: sheet.length === 6 ? "4 digits" : "6 digits"
                        font: KitTheme.footnote
                        color: KitTheme.accent
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        enabled: key.modelData !== "" || sheet.stage === "enter"
                        onClicked: {
                            if (key.modelData === "<") sheet.erase()
                            else if (key.modelData === "") { if (sheet.entry.length === 0) sheet.length = sheet.length === 6 ? 4 : 6 }
                            else sheet.press(key.modelData)
                        }
                    }
                }
            }
        }
    }
}
