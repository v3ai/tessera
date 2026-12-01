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
    property Item listPage: null

    // sms: URIs and --conversation=<key> (spec 2.6, 5.1): open that thread over the list.
    function openUri(uri) {
        if (listPage)
            return listPage.openUri(uri)
        return null
    }

    MessagesService {
        id: svc
        objectName: "service"
        appActive: Qt.application.state === Qt.ApplicationActive
    }

    // A tap on a message notification: open that thread and bring the window forward.
    Connections {
        target: svc
        function onOpenRequested(key) {
            root.raise()
            root.requestActivate()
            root.openUri("--conversation=" + key)
        }
    }

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component {
            ConversationListPage {
                service: svc
                Component.onCompleted: {
                    root.listPage = this
                    const arg = svc.launchArgument()
                    if (arg !== "")
                        Qt.callLater(root.openUri, arg)
                }
            }
        }
    }
}
