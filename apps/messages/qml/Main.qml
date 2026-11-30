import QtQuick
import Tessera.Kit
import TesseraApp.Messages

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    id: root
    title: "Messages"

    // Exposed for tests and scripted screenshots.
    property alias service: svc
    property alias nav: nav

    MessagesService {
        id: svc
        objectName: "service"
        appActive: Qt.application.state === Qt.ApplicationActive
    }

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { ConversationListPage { service: svc } }
    }
}
