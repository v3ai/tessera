import QtQuick
import Tessera.Kit

// eSIM > one eSIM: turn it on or off, name it, delete it (with confirmation).
Page {
    id: page
    objectName: "esimProfilePage"
    property string iccid
    title: profile.title || "eSIM"

    // Kept while the eSIM is being deleted, so the page does not empty before it goes.
    property var profile: ({})
    readonly property bool inUse: profile.enabled === true && !EsimService.physicalActive
    property string error: ""

    function reload() {
        const p = EsimService.profile(iccid)
        if (p.iccid !== undefined)
            profile = p
    }
    Component.onCompleted: reload()
    function rename() {
        const name = nameField.text.trim()
        if (name !== (profile.nickname || ""))
            EsimService.rename(iccid, name)
    }

    Connections {
        target: EsimService
        function onChanged() { page.reload() }
        function onFinished(op, ok, error, iccid) {
            if (iccid !== page.iccid)
                return
            page.error = ok ? "" : error
            KitHaptics.notification(ok ? KitHaptics.Success : KitHaptics.Error)
            if (ok && op === "remove" && page.stack && page.stack.currentPage === page)
                page.stack.pop()
        }
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "useEsimToggle"
                title: "Use This eSIM"
                showSwitch: true
                checked: page.inUse
                enabled: EsimService.busy === ""
                onToggled: (on) => {
                    page.error = ""
                    KitHaptics.selection()
                    if (on)
                        EsimService.enable(page.iccid)
                    else
                        EsimService.disable(page.iccid)
                    checked = Qt.binding(() => page.inUse)      // follows the chip, not the finger
                }
            }
        }
        Hint {
            objectName: "esimStatus"
            mode: "footer"
            text: EsimService.busy === "enable" ? "Turning on…"
                : EsimService.busy === "disable" ? "Turning off…"
                : EsimService.busy === "remove" ? "Deleting…"
                : page.inUse ? "It can take a minute until the network shows up. If it does not, restart the phone."
                : "Turning this on stops the SIM that is in use now."
        }
        Hint { objectName: "esimError"; text: page.error; color: KitTheme.red }

        Hint { mode: "header"; text: "Label" }
        ListSection {
            FieldRow {
                id: nameField
                objectName: "esimName"
                placeholder: page.profile.provider || "Name"
                text: page.profile.nickname || ""
                enabled: EsimService.busy === ""
                onAccepted: page.rename()
            }
        }

        Hint { mode: "header"; text: "Details" }
        ListSection {
            ListRow { title: "Carrier"; value: page.profile.provider || "Unknown"; selectable: false }
            ListRow { visible: (page.profile.plan || "") !== ""; title: "Plan"; value: page.profile.plan || ""; selectable: false }
            ListRow { title: "ICCID"; value: page.iccid; selectable: false }
        }

        ListSection {
            ButtonRow {
                objectName: "deleteEsimRow"
                text: "Delete eSIM"
                destructive: true
                enabled: EsimService.busy === ""
                onClicked: { KitHaptics.notification(KitHaptics.Warning); confirm.present() }
            }
        }
    }

    Alert {
        id: confirm
        objectName: "deleteEsimConfirm"
        anchors.fill: parent
        title: "Delete “" + page.title + "”?"
        message: "The eSIM is erased from this phone. Your plan stays active with the carrier, but to use it again you may need a new code from them."
        actions: [{ text: "Cancel" }, { text: "Delete", destructive: true }]
        onTriggered: (i) => {
            if (i === 1) {
                page.error = ""
                EsimService.remove(page.iccid)
            }
        }
    }
}
