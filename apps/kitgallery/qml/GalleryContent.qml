import QtQuick
import Tessera.Kit

// The whole gallery as an Item so tests can instantiate it without a Window.
// Overlays are declared by the pages that use them (see PresentationPage).
Item {
    id: root
    objectName: "gallery"

    property alias stack: nav

    readonly property var routes: ({
        "navigation": "NavigationPage.qml",
        "lists": "ListsPage.qml",
        "controls": "ControlsPage.qml",
        "presentation": "PresentationPage.qml",
        "content": "ContentPage.qml",
        "tabs": "TabsPage.qml",
        "motion": "MotionPage.qml",
        "biglist": "BigListPage.qml"
    })

    // Used by screenshot scripts and tests: go("controls")
    function go(name) {
        if (nav.depth > 1)
            nav.popToRoot()
        nav.push(Qt.resolvedUrl(routes[name]), { "gallery": root })
    }

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { HomePage { gallery: root } }
    }
}
