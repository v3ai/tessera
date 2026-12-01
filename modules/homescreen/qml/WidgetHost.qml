// WidgetHost - instantiates a widget of Tessera.Widgets by catalog id ("clock", ...; legacy "ClockWidget" names still work)
// at a size ("small" 2x2, "medium" 4x2, "large" 4x4 home cells). A type that cannot be created degrades to an empty material tile instead of
// breaking the home screen.
//
// The component is chosen by a declarative binding on (widgetId, size): whatever order the
// properties of a new or reused delegate arrive in, the loaded widget is the one named last.
import QtQuick
import Tessera.Core
import Tessera.Widgets as W

Item {
    id: root
    property string widget: ""
    property string size: "small"
    property bool live: true
    // The created widget (null while none / unknown type).
    readonly property Item item: loader.item
    // The widget's WidgetStack, if it is one (the home screen pages it).
    readonly property Item stack: widgetId === "stack" ? loader.item : null
    readonly property bool failed: widgetId !== "" && loader.status !== Loader.Ready

    // Legacy layouts stored type names ("ClockWidget"); the catalog uses ids ("clock").
    readonly property string widgetId: widget.endsWith("Widget") ? widget.slice(0, -6).toLowerCase() : widget
    readonly property Component _component: widgetId !== "" && W.WidgetCatalog.supports(widgetId, size)
                                             ? W.WidgetCatalog.component(widgetId) : null

    Loader {
        id: loader
        objectName: "widgetLoader"
        anchors.fill: parent
        sourceComponent: root._component
    }
    Binding { target: loader.item; property: "size"; value: root.size; when: loader.item !== null }
    Binding { target: loader.item; property: "width"; value: root.width; when: loader.item !== null }
    Binding { target: loader.item; property: "height"; value: root.height; when: loader.item !== null }
    // The home screen's touch layer owns all input: the widget's own press feedback stays off.
    Binding { target: loader.item; property: "interactive"; value: false; when: loader.item !== null }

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
