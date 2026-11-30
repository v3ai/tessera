// WidgetHost - instantiates a widget of Tessera.Widgets by catalog id ("clock", ...; legacy "ClockWidget" names still work)
// at a size ("small" 2x2, "medium" 4x2, "large" 4x4 home cells). A type that cannot be created degrades to an empty material tile instead of
// breaking the home screen.
import QtQuick
import Tessera.Core
import Tessera.Widgets as W

Item {
    id: root
    property string widget: "clock"
    property string size: "small"
    property bool live: true
    readonly property bool failed: loader.status === Loader.Error || (loader.status === Loader.Null && _tried)
    property bool _tried: false

    property Component _component: null

    // Legacy layouts stored type names ("ClockWidget"); the catalog uses ids ("clock").
    readonly property string widgetId: root.widget.endsWith("Widget") ? root.widget.slice(0, -6).toLowerCase() : root.widget

    function _create() {
        _tried = true
        _component = W.WidgetCatalog.supports(root.widgetId, root.size) ? W.WidgetCatalog.component(root.widgetId) : null
    }
    onSizeChanged: _create()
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
