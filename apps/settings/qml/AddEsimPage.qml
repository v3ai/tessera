import QtQuick
import Tessera.Kit

// eSIM > Add eSIM: scan the carrier's QR code (the Camera app hands it back as an LPA: link) or type its
// details. The carrier's name is shown before anything is installed. Logic: EsimForm (C++).
Page {
    id: page
    objectName: "addEsimPage"
    title: "Add eSIM"
    readonly property EsimForm form: esimForm

    EsimForm {
        id: esimForm
        service: EsimService
        link: DeepLink.takeActivationCode()
        onQuestion: questionAlert.present()
        onConfirmationNeeded: codeAlert.present()
        onAdded: doneAlert.present()
        onClosed: page.stack.pop()
    }
    Component.onCompleted: EsimService.refresh()

    trailing: NavButton {
        objectName: "addEsimButton"
        text: "Add"
        bold: true
        enabled: esimForm.canAdd
        onClicked: esimForm.add()
    }

    InsetGroupedList {
        anchors.fill: parent

        Hint {
            objectName: "addEsimUnavailable"
            visible: !EsimService.available
            text: EsimService.status === "none" || EsimService.status === "missing" ? "eSIM is not available on this phone." : "Looking for the eSIM chip…"
        }

        ListSection {
            visible: KitDevice.hasCamera && !esimForm.working
            ButtonRow { objectName: "scanEsimRow"; text: "Scan QR Code"; onClicked: esimForm.scan() }
        }
        Hint {
            visible: KitDevice.hasCamera && !esimForm.working
            mode: "footer"
            text: "Opens the camera. Point it at your carrier's QR code and tap Add eSIM."
        }

        Hint { visible: !esimForm.working; mode: "header"; text: "Enter Details" }
        ListSection {
            visible: !esimForm.working
            // The form writes back (a pasted whole code is taken apart), so no plain `text:` bindings:
            // typing would end them.
            FieldRow {
                id: serverField
                objectName: "esimServer"
                label: "Address"
                placeholder: "smdp.example.com"
                onTextEdited: (t) => esimForm.server = t
                Binding { target: serverField; property: "text"; value: esimForm.server }
            }
            FieldRow {
                id: codeField
                objectName: "esimCode"
                label: "Code"
                placeholder: "Activation code"
                onTextEdited: (t) => esimForm.code = t
                Binding { target: codeField; property: "text"; value: esimForm.code }
            }
            FieldRow {
                id: confirmationField
                objectName: "esimConfirmation"
                label: "Confirmation"
                placeholder: "If you were given one"
                onTextEdited: (t) => esimForm.confirmation = t
                Binding { target: confirmationField; property: "text"; value: esimForm.confirmation }
                onAccepted: esimForm.add()
            }
        }
        Hint {
            visible: !esimForm.working
            mode: "footer"
            text: "Your carrier calls the address SM-DP+. You can also paste a whole code that starts with LPA:1$. Use Wi-Fi if you can."
        }
        Hint { objectName: "addEsimError"; text: esimForm.working ? "" : esimForm.error; color: KitTheme.red }

        Item {
            visible: esimForm.working
            width: parent.width
            height: bar.implicitHeight + 2 * KitTheme.spacing.l
            ProgressBar {
                id: bar
                objectName: "esimProgress"
                x: KitTheme.margin
                y: KitTheme.spacing.l
                width: parent.width - 2 * x
                progress: EsimService.progress
                label: EsimService.canCancel ? "Asking the carrier" : "Installing"
            }
        }
        Hint {
            visible: esimForm.working
            text: EsimService.canCancel ? "This can take a minute." : "Keep the phone on until this is done."
        }
        ListSection {
            visible: esimForm.working && EsimService.canCancel
            ButtonRow { objectName: "cancelEsimRow"; text: "Cancel"; onClicked: EsimService.cancel() }
        }
    }

    Alert {
        id: questionAlert
        objectName: "esimPreviewAlert"
        anchors.fill: parent
        title: "Add “" + esimForm.carrier + "”?"
        message: (esimForm.plan !== "" ? esimForm.plan + "\n\n" : "") + "Most codes work only once. If you cancel now, your carrier may have to give you a new one."
        actions: [{ text: "Cancel" }, { text: "Add", bold: true }]
        onTriggered: (i) => esimForm.answer(i === 1)
    }
    Alert {
        id: codeAlert
        objectName: "esimCodeAlert"
        anchors.fill: parent
        title: "Confirmation Code"
        message: "Your carrier gave you this code together with the eSIM."
        textFields: [{ placeholder: "Code" }]
        requiresText: true
        actions: [{ text: "Cancel" }, { text: "Continue", bold: true }]
        onTriggered: (i) => i === 1 && esimForm.addWithConfirmation(codeAlert.fieldText(0))
    }
    Alert {
        id: doneAlert
        objectName: "esimDoneAlert"
        anchors.fill: parent
        haptic: "success"
        title: "eSIM Added"
        message: "Use it now? The phone stops using the SIM that is in use."
        actions: [{ text: "Not Now", role: "cancel" }, { text: "Use Now", bold: true }]
        onTriggered: (i) => esimForm.finish(i === 1)
    }
}
