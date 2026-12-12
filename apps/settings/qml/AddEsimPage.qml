import QtQuick
import Tessera.Kit

// eSIM > Add eSIM: scan the carrier's QR code (the Camera app hands it back as an LPA: link) or type its
// details. The carrier's name is shown before anything is installed.
Page {
    id: page
    objectName: "addEsimPage"
    title: "Add eSIM"

    property string server: ""
    property string code: ""
    property string confirmation: ""
    property string error: ""
    readonly property bool working: EsimService.busy === "download"
    readonly property bool valid: EsimService.validDetails(server, code)

    // A whole activation code (QR text, link, paste) fills every field.
    function fill(text) {
        const c = EsimService.parse(text)
        if (!c.valid)
            return false
        server = c.server
        code = c.matchingId
        error = ""
        return true
    }
    function add() {
        if (!valid || EsimService.busy !== "" || !EsimService.available)
            return
        error = ""
        EsimService.download(server, code, confirmation)
    }

    Component.onCompleted: {
        EsimService.refresh()
        const link = DeepLink.takeActivationCode()
        if (link !== "" && !fill(link))
            error = "This is not a valid eSIM code. Check it with your carrier."
    }
    Component.onDestruction: if (working) EsimService.cancel()

    Connections {
        target: EsimService
        function onPreviewReady(title, plan) {
            previewAlert.carrier = title
            previewAlert.plan = plan
            previewAlert.present()
        }
        function onCodeNeeded() { codeAlert.present() }
        function onFinished(op, ok, error, iccid) {
            if (op !== "download")
                return
            page.error = ok ? "" : error
            if (ok) {
                KitHaptics.notification(KitHaptics.Success)
                doneAlert.iccid = iccid
                doneAlert.present()
            } else if (error !== "") {
                KitHaptics.notification(KitHaptics.Error)
            }
        }
    }

    trailing: NavButton {
        objectName: "addEsimButton"
        text: "Add"
        bold: true
        enabled: page.valid && EsimService.available && EsimService.busy === ""
        onClicked: page.add()
    }

    InsetGroupedList {
        anchors.fill: parent

        Hint {
            objectName: "addEsimUnavailable"
            visible: !EsimService.available
            text: EsimService.status === "none" || EsimService.status === "missing" ? "eSIM is not available on this phone." : "Looking for the eSIM chip…"
        }

        ListSection {
            visible: KitDevice.hasCamera && !page.working
            ButtonRow {
                objectName: "scanEsimRow"
                text: "Scan QR Code"
                onClicked: if (!EsimService.openScanner()) page.error = "The camera could not be opened."
            }
        }
        Hint {
            visible: KitDevice.hasCamera && !page.working
            mode: "footer"
            text: "Opens the camera. Point it at your carrier's QR code and tap Add eSIM."
        }

        Hint { visible: !page.working; mode: "header"; text: "Enter Details" }
        ListSection {
            visible: !page.working
            FieldRow {
                id: serverField
                objectName: "esimServer"
                label: "Address"
                placeholder: "smdp.example.com"
                text: page.server
                onTextEdited: (t) => { if (!page.fill(t)) page.server = t }
            }
            FieldRow {
                objectName: "esimCode"
                label: "Code"
                placeholder: "Activation code"
                text: page.code
                onTextEdited: (t) => { if (!page.fill(t)) page.code = t }
            }
            FieldRow {
                objectName: "esimConfirmation"
                label: "Confirmation"
                placeholder: "If you were given one"
                text: page.confirmation
                onTextEdited: (t) => page.confirmation = t
                onAccepted: page.add()
            }
        }
        Hint {
            visible: !page.working
            mode: "footer"
            text: "Your carrier calls the address SM-DP+. You can also paste a whole code that starts with LPA:1$. Use Wi-Fi if you can."
        }
        Hint { objectName: "addEsimError"; visible: text !== "" && !page.working; text: page.error; color: KitTheme.red }

        Item { width: 1; height: page.working ? KitTheme.spacing.l : 0 }
        Item {
            visible: page.working
            width: parent.width
            height: visible ? bar.implicitHeight + 2 * KitTheme.spacing.m : 0
            ProgressBar {
                id: bar
                objectName: "esimProgress"
                x: KitTheme.margin
                y: KitTheme.spacing.m
                width: parent.width - 2 * x
                progress: EsimService.progress
                label: EsimService.canCancel ? "Asking the carrier" : "Installing"
            }
        }
        Hint {
            visible: page.working
            text: EsimService.canCancel ? "This can take a minute." : "Keep the phone on until this is done."
        }
        ListSection {
            visible: page.working && EsimService.canCancel
            ButtonRow { objectName: "cancelEsimRow"; text: "Cancel"; onClicked: EsimService.cancel() }
        }
    }

    Alert {
        id: previewAlert
        objectName: "esimPreviewAlert"
        property string carrier
        property string plan
        anchors.fill: parent
        title: "Add “" + carrier + "”?"
        message: (plan !== "" ? plan + "\n\n" : "") + "The eSIM is installed on this phone. Most codes work only once."
        actions: [{ text: "Cancel" }, { text: "Add", bold: true }]
        onTriggered: (i) => EsimService.answerPreview(i === 1)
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
        onTriggered: (i) => {
            if (i !== 1)
                return
            page.confirmation = codeAlert.fieldText(0)
            page.add()
        }
    }
    Alert {
        id: doneAlert
        objectName: "esimDoneAlert"
        property string iccid
        anchors.fill: parent
        title: "eSIM Added"
        message: "Use it now? The phone stops using the SIM that is in use."
        actions: [{ text: "Not Now", role: "cancel" }, { text: "Use Now", bold: true }]
        onTriggered: (i) => {
            if (i === 1)
                EsimService.enable(doneAlert.iccid)
            page.stack.pop()
        }
    }
}
