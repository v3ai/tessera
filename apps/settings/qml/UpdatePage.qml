import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "updatePage"
    title: "Software Update"
    largeTitle: false

    property bool checking: false
    property bool checked: false

    Timer {
        id: fake
        interval: 1600
        onTriggered: { page.checking = false; page.checked = true; KitHaptics.notification(KitHaptics.Success) }
    }

    Item {
        anchors.fill: parent
        anchors.topMargin: page.headerHeight

        Column {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -40
            width: parent.width - 2 * KitTheme.margin * 2
            spacing: KitTheme.spacing.l

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 84
                height: 84
                radius: 22
                color: KitTheme.green
                KitIcon { anchors.centerIn: parent; name: "check"; size: 44; strokeWidth: 2.6; color: "#FFFFFF" }
            }
            KitText {
                objectName: "updateStatus"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font: KitTheme.title2
                text: page.checking ? "Checking…" : "Your software is up to date"
            }
            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: KitTheme.secondaryLabel
                wrapMode: Text.WordWrap
                text: SystemInfo.osName + " " + SystemInfo.osVersion + (page.checked ? "\nLast checked just now" : "")
            }
            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: KitTheme.tertiaryLabel
                font: KitTheme.footnote
                wrapMode: Text.WordWrap
                text: "System updates are installed with the package manager for now. This screen will manage them once the update service exists."
            }
            KitButton {
                objectName: "checkButton"
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Check for Updates"
                style: "tinted"
                enabled: !page.checking
                onClicked: { page.checking = true; fake.restart() }
            }
        }
    }
}
