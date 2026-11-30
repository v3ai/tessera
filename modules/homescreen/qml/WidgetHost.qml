// WidgetHost - instantiates a widget of Tessera.Widgets by type name ("ClockWidget", ...)
// at a size ("small" 2x2, "medium" 4x2, "large" 4x4 home cells). The widgets module is built
// separately: a type that cannot be created degrades to an empty material tile instead of
// breaking the home screen.
import QtQuick
import Tessera.Core

Item {
    id: root
    property string widget: "ClockWidget"
    property string size: "small"
    property bool live: true
    readonly property bool failed: loader.status === Loader.Error || (loader.status === Loader.Null && _tried)
    property bool _tried: false

    property Component _component: null

    function _create() {
        _tried = true
        let comp = null
        try {
            comp = Qt.createComponent("Tessera.Widgets", root.widget, Component.PreferSynchronous)
        } catch (e) {
            comp = null
        }
        _component = comp && comp.status === Component.Ready ? comp : null
    }
    onWidgetChanged: _create()
    Component.onCompleted: _create()

    Loader {
        id: loader
        objectName: "widgetLoader"
        anchors.fill: parent
        sourceComponent: root._component
        onLoaded: {
            if (item.size !== undefined)
                item.size = Qt.binding(() => root.size)
            item.width = Qt.binding(() => root.width)
            item.height = Qt.binding(() => root.height)
        }
    }
    // Fallback when the widget type is not available.
    Material {
        anchors.fill: parent
        visible: root._component === null
        kind: "thin"
        live: root.live
        source: Backdrops.wallpaper
        radius: Theme.radius.widget
    }
}
