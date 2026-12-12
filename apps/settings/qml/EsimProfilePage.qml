import QtQuick
import Tessera.Kit

// eSIM > one eSIM: turn it on or off, name it, delete it (with confirmation). Logic: EsimLine (C++).
Page {
    id: page
    objectName: "esimProfilePage"
    property string iccid
    title: line.title

    EsimLine {
        id: line
        service: EsimService
        iccid: page.iccid
        onRemoved: page.stack.pop()
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                id: useToggle
                objectName: "useEsimToggle"
                title: "Use This eSIM"
                showSwitch: true
                enabled: !line.busy
                onToggled: (on) => line.setInUse(on)
                // Not a plain binding: the row writes `checked` when it is tapped.
                Binding { target: useToggle; property: "checked"; value: line.inUse }
            }
        }
        Hint { objectName: "esimStatus"; mode: "footer"; text: line.status }
        Hint { objectName: "esimError"; text: line.error; color: KitTheme.red }

        Hint { mode: "header"; text: "Label" }
        ListSection {
            FieldRow {
                id: nameField
                objectName: "esimName"
                placeholder: line.provider !== "" ? line.provider : "Name"
                enabled: !line.busy
                onAccepted: line.rename(nameField.text)
                Binding { target: nameField; property: "text"; value: line.nickname }
            }
        }

        Hint { mode: "header"; text: "Details" }
        ListSection {
            ListRow { title: "Carrier"; value: line.provider !== "" ? line.provider : "Unknown"; selectable: false }
            ListRow { visible: line.plan !== ""; title: "Plan"; value: line.plan; selectable: false }
            ListRow { title: "ICCID"; value: page.iccid; selectable: false }
        }

        ListSection {
            ButtonRow {
                objectName: "deleteEsimRow"
                text: "Delete eSIM"
                destructive: true
                enabled: !line.busy
                onClicked: confirm.present()
            }
        }
    }

    Alert {
        id: confirm
        objectName: "deleteEsimConfirm"
        anchors.fill: parent
        haptic: "warning"
        title: "Delete “" + line.title + "”?"
        message: "The eSIM is erased from this phone. Your plan stays active with the carrier, but to use it again you may need a new code from them."
        actions: [{ text: "Cancel" }, { text: "Delete", destructive: true }]
        onTriggered: (i) => i === 1 && line.remove()
    }
}
