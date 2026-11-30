// WidgetHost — shows the widget `widgetId` at `size`, sized to the widget.
// Use it to render a stored home-screen placement or a gallery preview.
//
//   WidgetHost { widgetId: "weather"; size: "medium"; interactive: !ShellState.editMode }
import QtQuick
import Tessera.Core

Item {
    id: root
    property string widgetId
    property string size: "small"
    property bool interactive: true
    property Item backdrop: Backdrops.wallpaper
    // The created widget (null for an unknown id)
    readonly property Item widget: loader.item
    signal tapped()

    implicitWidth: loader.item ? loader.item.implicitWidth : 0
    implicitHeight: loader.item ? loader.item.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight

    Loader {
        id: loader
        anchors.fill: parent
        sourceComponent: WidgetCatalog.supports(root.widgetId, root.size) ? WidgetCatalog.component(root.widgetId) : null
    }
    Binding { target: loader.item; property: "size"; value: root.size; when: loader.item }
    Binding { target: loader.item; property: "interactive"; value: root.interactive; when: loader.item }
    Binding { target: loader.item; property: "backdrop"; value: root.backdrop; when: loader.item }
    Connections {
        target: loader.item
        ignoreUnknownSignals: true
        function onTapped() { root.tapped() }
    }
}
