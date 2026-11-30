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

    function openPin(mode, lock) {
        pinMode = mode
        wantLock = lock
        step = 0
        oldPin = ""
        newPin = ""
        pinField.text = ""
        errorLabel.text = ""
        pinSheet.present("medium")
        Qt.callLater(() => pinField.focusField())
    }
    function submit() {
        const v = pinField.text
        if (v.length < 4)
            return
        if (pinMode === "lock") {
            MobileService.setPinLock(v, wantLock)
        } else if (step === 0) {
            oldPin = v; pinField.text = ""; step = 1
        } else if (step === 1) {
            newPin = v; pinField.text = ""; step = 2
        } else if (v !== newPin) {
            errorLabel.text = "The PINs do not match."
            pinField.text = ""; step = 1
        } else {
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
                errorLabel.text = error + ". " + MobileService.pinAttemptsLeft + " attempts left."
                pinField.text = ""
                page.step = 0
            }
        }
    }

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

        Hint { visible: MobileService.available; mode: "header"; text: "Carrier" }
        ListSection {
            visible: MobileService.available
            ListRow { objectName: "operatorRow"; title: "Network"; value: MobileService.simPresent ? MobileService.operatorName : "No SIM"; selectable: false }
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

        Hint { visible: MobileService.available && MobileService.simPresent; mode: "header"; text: "SIM" }
        ListSection {
            visible: MobileService.available && MobileService.simPresent
            ListRow {
                objectName: "simPinToggle"
                title: "SIM PIN"
                showSwitch: true
                checked: MobileService.pinLockEnabled
                onToggled: (on) => { page.openPin("lock", on); checked = Qt.binding(() => MobileService.pinLockEnabled) }
            }
            ListRow {
                objectName: "changePinRow"
                title: "Change SIM PIN"
                chevron: true
                enabled: MobileService.pinLockEnabled
                onClicked: page.openPin("change", true)
            }
        }
        Hint {
            visible: MobileService.available && MobileService.simPresent
            mode: "footer"
            text: "When on, the SIM needs its PIN every time the phone starts. After too many wrong PINs the SIM is blocked."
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
            enabled: pinField.text.length >= 4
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
                    onAccepted: page.submit()
                }
            }
            Hint { id: errorLabel; objectName: "pinError"; color: KitTheme.red }
        }
    }
}
