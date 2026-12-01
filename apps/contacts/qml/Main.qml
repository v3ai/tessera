import QtQuick
import Tessera.Kit

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Contacts"

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component {
            ListPage {
                Component.onCompleted: {
                    const arg = ContactStore.launchArgument()
                    if (arg !== "")
                        Qt.callLater(openUri, arg)
                }
            }
        }
    }

    // A call / message / mail tile on a device where no app handles tel:, sms: or mailto:.
    Alert {
        id: noHandler
        objectName: "noHandlerAlert"
        anchors.fill: parent
        title: "No app available"
        message: "Nothing on this phone can open that yet."
    }
    Connections {
        target: ContactStore
        function onOpenFailed(uri) {
            noHandler.present()       // Alert plays the warning haptic
        }
    }
}
