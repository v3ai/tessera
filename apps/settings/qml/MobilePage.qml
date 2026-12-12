import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "mobilePage"
    title: "Mobile Data"

    property string pinMode: "lock"      // "lock" (turn the PIN requirement on/off) or "change"
    property bool wantLock: false
    property int step: 0                  // change flow: 0 current, 1 new, 2 confirm
    property string oldPin: ""
    property string newPin: ""
    property bool lastChanceAck: false    // the "1 attempt left" warning was shown and accepted
    readonly property bool lastChance: MobileService.pinAttemptsLeft === 1
    function attemptsText() {
        const n = MobileService.pinAttemptsLeft
        return n < 0 ? "" : (n === 1 ? " 1 attempt left." : " " + n + " attempts left.")
    }

    function openPin(mode, lock) {
        pinMode = mode
        wantLock = lock
        step = 0
        oldPin = ""
        newPin = ""
        pinField.text = ""
        lastChanceAck = false
        errorLabel.text = ""
        pinSheet.present("medium")
        Qt.callLater(() => pinField.focusField())
    }
    // With one attempt left a wrong PIN blocks the SIM: warn first and send only on a second confirmation.
    function guarded(v) {
        if (lastChance && !lastChanceAck) {
            lastChanceAck = true
            errorLabel.text = "Only 1 attempt left. If this PIN is wrong the SIM is blocked and needs a PUK code from your carrier. Tap Done again to try."
            KitHaptics.notification(KitHaptics.Warning)
            return false
        }
        return true
    }
    function submit() {
        const v = pinField.text
        if (v.length < 4 || MobileService.busy || MobileService.simBlocked)
            return
        if (pinMode === "lock") {
            if (!guarded(v))
                return
            MobileService.setPinLock(v, wantLock)
        } else if (step === 0) {
            oldPin = v; pinField.text = ""; step = 1
        } else if (step === 1) {
            newPin = v; pinField.text = ""; step = 2
        } else if (v !== newPin) {
            errorLabel.text = "The PINs do not match."
            pinField.text = ""; step = 1
        } else {
            if (!guarded(v))
                return
            MobileService.changePin(oldPin, newPin)
        }
    }

    Connections {
        target: MobileService
        function onOperationFinished(op, ok, error) {
            if (ok) {
                KitHaptics.notification(KitHaptics.Success)
                pinSheet.dismiss()
            } else {
                KitHaptics.notification(KitHaptics.Error)
                errorLabel.text = MobileService.simBlocked
                    ? "The SIM is blocked. Ask your carrier for the PUK code."
                    : error + "." + page.attemptsText()
                pinField.text = ""
                page.step = 0
                page.lastChanceAck = false
            }
        }
    }

    // The modem may be found only after the page opened.
    readonly property bool hasModem: MobileService.available
    onHasModemChanged: if (hasModem && EsimService.status === "idle") EsimService.refresh()
    Component.onCompleted: if (hasModem) EsimService.refresh()

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "dataToggle"
                title: "Mobile Data"
                showSwitch: true
                checked: MobileService.dataEnabled
                enabled: MobileService.available && MobileService.simPresent
                onToggled: (on) => { MobileService.dataEnabled = on; KitHaptics.selection() }
            }
        }
        Hint { visible: !MobileService.available; mode: "footer"; text: "No modem was found on this device." }
        Hint {
            visible: MobileService.available
            mode: "footer"
            text: "Turning this off stops mobile internet only. Calls and messages keep working."
        }

        Hint { visible: MobileService.available; mode: "header"; text: "Carrier" }
        ListSection {
            visible: MobileService.available
            ListRow { objectName: "operatorRow"; title: "Network"; value: !MobileService.simPresent ? "No SIM" : (MobileService.simLocked ? "SIM locked" : MobileService.operatorName); selectable: false }
            ListRow {
                title: "Signal"
                selectable: false
                Row {
                    spacing: 3
                    Repeater {
                        model: 4
                        delegate: Rectangle {
                            required property int index
                            width: 5
                            height: 6 + index * 4
                            anchors.bottom: parent.bottom
                            radius: 1.5
                            color: MobileService.signal > index * 25 + 8 ? KitTheme.label : KitTheme.quaternaryLabel
                        }
                    }
                }
            }
            ListRow { title: "Phone Number"; value: MobileService.number; visible: MobileService.number !== ""; selectable: false }
        }

        ListSection {
            visible: MobileService.available
            ListRow {
                objectName: "esimRow"
                title: "eSIM"
                value: {
                    if (EsimService.status === "none" || EsimService.status === "missing")
                        return "Not Available"
                    if (!EsimService.available)
                        return ""
                    if (EsimService.activeTitle !== "")
                        return EsimService.activeTitle
                    return EsimService.profiles.length > 0 ? "Off" : "Add"
                }
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("EsimPage.qml"))
            }
        }

        Hint { visible: MobileService.available && MobileService.simPresent; mode: "header"; text: "SIM" }
        ListSection {
            visible: MobileService.available && MobileService.simPresent
            ListRow {
                objectName: "simPinToggle"
                title: "SIM PIN"
                showSwitch: true
                enabled: !MobileService.simBlocked && !MobileService.busy
                checked: MobileService.pinLockEnabled
                onToggled: (on) => { page.openPin("lock", on); checked = Qt.binding(() => MobileService.pinLockEnabled) }
            }
            ListRow {
                objectName: "changePinRow"
                title: "Change SIM PIN"
                chevron: true
                enabled: MobileService.pinLockEnabled && !MobileService.simBlocked
                onClicked: page.openPin("change", true)
            }
        }
        Hint {
            visible: MobileService.available && MobileService.simPresent
            mode: "footer"
            text: MobileService.simBlocked
                ? "The SIM is blocked after too many wrong PINs. Ask your carrier for the PUK code to unblock it."
                : "When on, the SIM needs its PIN every time the phone starts. After too many wrong PINs the SIM is blocked."
        }
    }

    Sheet {
        id: pinSheet
        objectName: "pinSheet"
        anchors.fill: parent
        title: page.pinMode === "change" ? "Change SIM PIN" : (page.wantLock ? "Turn On SIM PIN" : "Turn Off SIM PIN")
        detents: ["medium"]
        leading: NavButton { text: "Cancel"; onClicked: pinSheet.dismiss() }
        trailing: NavButton {
            objectName: "pinDone"
            text: page.pinMode === "change" && page.step < 2 ? "Next" : "Done"
            bold: true
            enabled: pinField.text.length >= 4 && !MobileService.busy && !MobileService.simBlocked
            onClicked: page.submit()
        }
        InsetGroupedList {
            anchors.fill: parent
            Hint { objectName: "pinStep"; text: page.pinMode === "change" ? (page.step === 0 ? "Current PIN" : (page.step === 1 ? "New PIN" : "Confirm new PIN")) : "Current PIN" }
            ListSection {
                FieldRow {
                    id: pinField
                    objectName: "pinField"
                    placeholder: "4 to 8 digits"
                    password: true
                    digits: true
                    enabled: !MobileService.busy
                    onAccepted: page.submit()
                }
            }
            Hint { id: errorLabel; objectName: "pinError"; color: KitTheme.red }
        }
    }
}
