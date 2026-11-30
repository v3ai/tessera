import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Presentation"
    property Item gallery: null
    property string lastAction: ""

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Overlays"
            ListRow { objectName: "showSheet"; title: "Sheet (medium and large)"; chevron: true; onClicked: sheet.present("medium") }
            ListRow { objectName: "showActionSheet"; title: "Action sheet"; chevron: true; onClicked: actionSheet.present() }
            ListRow { objectName: "showAlert"; title: "Alert"; chevron: true; onClicked: alert.present() }
            ListRow {
                id: menuRow
                objectName: "menuRow"
                title: "Context menu"
                subtitle: "Press and hold this row"
                onLongPressed: (x, y) => menu.popupFrom(menuRow, x, y)
            }
        }
        ListSection {
            header: "Result"
            ListRow { objectName: "lastAction"; title: "Last choice"; value: page.lastAction !== "" ? page.lastAction : "none" }
        }
    }

    // Overlays are declared right where they are used; inside an AppWindow they lift themselves
    // into the window overlay layer when presented.
    Sheet {
        id: sheet
        objectName: "sheet"
        anchors.fill: parent
        title: "New reminder"
        leading: NavButton { text: "Cancel"; onClicked: sheet.dismiss() }
        trailing: NavButton { text: "Done"; bold: true; onClicked: sheet.dismiss() }
        InsetGroupedList {
            anchors.fill: parent
            ListSection {
                ListRow { title: "Title"; value: "Buy bread" }
                ListRow { title: "Notes"; value: "None" }
            }
            ListSection {
                header: "Repeat"
                ListRow { title: "Never"; checkmark: true }
                ListRow { title: "Daily" }
                ListRow { title: "Weekly" }
            }
        }
    }
    ActionSheet {
        id: actionSheet
        objectName: "actionSheet"
        anchors.fill: parent
        title: "Delete this item?"
        message: "This action cannot be undone."
        actions: [{ text: "Delete", destructive: true }, { text: "Move to archive" }]
        onTriggered: (index) => page.lastAction = "Action sheet: " + actions[index].text
        onCancelled: page.lastAction = "Action sheet: cancelled"
    }
    Alert {
        id: alert
        objectName: "alert"
        anchors.fill: parent
        title: "Empty trash?"
        message: "Items in the trash will be deleted permanently."
        actions: [{ text: "Cancel" }, { text: "Empty", destructive: true, bold: true }]
        onTriggered: (index) => page.lastAction = "Alert: " + actions[index].text
    }
    ContextMenu {
        id: menu
        objectName: "menu"
        anchors.fill: parent
        items: [{ text: "Copy", icon: "copy" }, { text: "Share", icon: "share" }, { text: "Delete", icon: "trash", destructive: true }]
        onTriggered: (index) => page.lastAction = "Menu: " + items[index].text
    }
}
