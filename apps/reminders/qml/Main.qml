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

    ReminderNotifier {
        objectName: "notifier"
        store: Reminders
        running: true
    }
}
