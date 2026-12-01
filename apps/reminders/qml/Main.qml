import QtQuick
import Tessera.Kit
import TesseraApp.Reminders

// Root of the app. The notifier announces due reminders while the app runs.
AppWindow {
    title: "Reminders"

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { HomePage { } }
    }

    // Undo pill after a delete.
    Rectangle {
        id: undoBar
        objectName: "undoBar"
        property string what: ""
        readonly property bool shown: undoTimer.running
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24 + KitTheme.safeBottom
        width: Math.min(parent.width - 2 * KitTheme.margin, 360)
        height: 48
        radius: height / 2
        color: KitTheme.tertiaryBackground
        border.width: 0.5
        border.color: KitTheme.separator
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
        KitText {
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.right: undoButton.left
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Deleted \u201C%1\u201D").arg(undoBar.what)
            font: KitTheme.subheadline
            elide: Text.ElideRight
        }
        MouseArea {
            id: undoButton
            objectName: "undoButton"
            anchors.right: parent.right
            width: 80
            height: parent.height
            onClicked: { KitHaptics.impact(KitHaptics.Light); Reminders.restoreRemoved(); undoTimer.stop() }
            KitText {
                anchors.centerIn: parent
                text: qsTr("Undo")
                font: KitTheme.headline
                color: KitTheme.accent
            }
        }
        Timer { id: undoTimer; interval: 5000 }
    }
    Connections {
        target: Reminders
        function onReminderRemoved(title) { undoBar.what = title; undoTimer.restart() }
    }

    ReminderNotifier {
        objectName: "notifier"
        store: Reminders
        running: true
    }
}
