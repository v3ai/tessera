import QtQuick
import Tessera.Kit

// Mobile Data > eSIM: the eSIMs on this phone's chip, the physical SIM when the phone has both, Add eSIM
// and the EID carriers ask for. One SIM is in use at a time. Logic: EsimService (C++).
Page {
    id: page
    objectName: "esimPage"
    title: "eSIM"

    readonly property bool ready: EsimService.available
    readonly property bool hasSims: ready && (EsimService.count > 0 || EsimService.physicalPresent)

    Component.onCompleted: EsimService.refresh()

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
            height: 300
            iconName: "info"
            title: "eSIM Not Available"
            message: EsimService.status === "missing"
                ? "The eSIM software (lpac) is not installed on this phone."
                : "No eSIM chip answered. This phone may not have one, or its modem is off."
            actionText: "Try Again"
            onAction: EsimService.refresh()
        }

        Hint { visible: page.hasSims; mode: "header"; text: "SIMs" }
        ListSection {
            visible: page.hasSims
            ListRow {
                objectName: "physicalSimRow"
                visible: EsimService.physicalPresent
                title: "Physical SIM"
                value: EsimService.physicalActive ? "In Use" : "Use"
                enabled: EsimService.busy === ""
                selectable: !EsimService.physicalActive
                onClicked: EsimService.usePhysicalSim()
            }
            Repeater {
                model: EsimService.lines
                delegate: ListRow {
                    required property string iccid
                    required property string plan
                    required property bool active
                    required title
                    objectName: "esim-" + iccid
                    subtitle: plan
                    value: !active ? "Off" : (EsimService.physicalActive ? "On" : "In Use")
                    chevron: true
                    onClicked: page.stack.push(Qt.resolvedUrl("EsimProfilePage.qml"), { iccid: iccid })
                }
            }
        }
        Hint {
            visible: page.ready && EsimService.count > 0
            mode: "footer"
            text: "One SIM is used at a time. Calls, messages and data go through the one in use."
        }
        Hint { visible: EsimService.busy === "enable"; text: "Turning on…" }
        Hint { objectName: "esimListError"; text: EsimService.switchError; color: KitTheme.red }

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
                value: EsimService.eidCopied ? "Copied" : "Copy"
                onClicked: EsimService.copyEid()
            }
        }
        Hint { visible: page.ready; mode: "footer"; text: "Your carrier may ask for the EID and the IMEI (in About) to move your number to this phone." }
    }
}
