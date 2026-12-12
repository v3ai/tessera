import QtQuick
import Tessera.Kit

// Mobile Data > eSIM: the eSIMs on this phone's chip, the physical SIM when the phone has both, Add eSIM
// and the EID carriers ask for. One SIM is in use at a time.
Page {
    id: page
    objectName: "esimPage"
    title: "eSIM"

    readonly property bool ready: EsimService.available
    property bool copied: false

    property string error: ""

    Component.onCompleted: EsimService.refresh()
    // "Use Now" after adding one returns here at once; say so when it does not work out.
    Connections {
        target: EsimService
        function onFinished(op, ok, error, iccid) { if (op === "enable") page.error = ok ? "" : error }
    }

    InsetGroupedList {
        anchors.fill: parent

        Hint {
            objectName: "esimSearching"
            visible: EsimService.status === "searching"
            text: "Looking for the eSIM chip…"
        }
        EmptyState {
            objectName: "esimUnavailable"
            visible: EsimService.status === "none" || EsimService.status === "missing"
            width: parent.width
            height: visible ? 300 : 0
            iconName: "info"
            title: "eSIM Not Available"
            message: EsimService.status === "missing"
                ? "The eSIM software (lpac) is not installed on this phone."
                : "No eSIM chip answered. This phone may not have one, or its modem is off."
            actionText: "Try Again"
            onAction: EsimService.refresh()
        }

        Hint { visible: page.ready && (EsimService.profiles.length > 0 || EsimService.physicalPresent); mode: "header"; text: "SIMs" }
        ListSection {
            visible: page.ready && (EsimService.profiles.length > 0 || EsimService.physicalPresent)
            ListRow {
                objectName: "physicalSimRow"
                visible: EsimService.physicalPresent
                title: "Physical SIM"
                value: EsimService.physicalActive ? "In Use" : "Use"
                enabled: EsimService.busy === ""
                selectable: !EsimService.physicalActive
                onClicked: { KitHaptics.selection(); EsimService.usePhysicalSim() }
            }
            Repeater {
                model: EsimService.profiles
                delegate: ListRow {
                    required property var modelData
                    objectName: "esim-" + modelData.iccid
                    title: modelData.title
                    subtitle: modelData.plan !== modelData.title ? modelData.plan : ""
                    value: modelData.enabled ? (EsimService.physicalActive ? "On" : "In Use") : "Off"
                    chevron: true
                    onClicked: page.stack.push(Qt.resolvedUrl("EsimProfilePage.qml"), { iccid: modelData.iccid })
                }
            }
        }
        Hint {
            visible: page.ready && EsimService.profiles.length > 0
            mode: "footer"
            text: "One SIM is used at a time. Calls, messages and data go through the one in use."
        }

        Hint { visible: EsimService.busy === "enable"; text: "Turning on…" }
        Hint { objectName: "esimListError"; text: page.error; color: KitTheme.red }

        ListSection {
            visible: page.ready
            ButtonRow {
                objectName: "addEsimRow"
                text: "Add eSIM"
                onClicked: page.stack.push(Qt.resolvedUrl("AddEsimPage.qml"))
            }
        }

        Hint { visible: page.ready; mode: "header"; text: "This Phone" }
        ListSection {
            visible: page.ready
            ListRow {
                objectName: "eidRow"
                title: "EID"
                subtitle: EsimService.eid
                value: page.copied ? "Copied" : "Copy"
                onClicked: {
                    clip.text = EsimService.eid
                    clip.selectAll()
                    clip.copy()
                    KitHaptics.impact(KitHaptics.Light)
                    page.copied = true
                    copiedTimer.restart()
                }
            }
        }
        Hint { visible: page.ready; mode: "footer"; text: "Your carrier may ask for the EID and the IMEI (in About) to move your number to this phone." }
    }

    // Clipboard without QtQuick.Controls: an invisible text field copies its selection.
    TextEdit { id: clip; visible: false }
    Timer { id: copiedTimer; interval: 1500; onTriggered: page.copied = false }
}
