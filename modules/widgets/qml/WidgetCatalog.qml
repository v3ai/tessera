// WidgetCatalog — what widgets exist, which sizes they come in, and how to
// make one. Used by the home screen (edit mode "add widget", placing and
// restoring widgets) and by WidgetGallery.
//
//   WidgetCatalog.list()            -> [{id, name, description, sizes, glyph}]
//   WidgetCatalog.entry("weather")  -> one entry or null
//   WidgetCatalog.sizes("clock")    -> ["small","medium","large"]
//   WidgetCatalog.cells("medium")   -> {cols: 4, rows: 2}
//   WidgetCatalog.create("clock", "small", parentItem, {props}) -> the widget item
//   WidgetCatalog.component("clock") -> Component (for Loader)
// To show a stored placement use WidgetHost { widgetId; size }.
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    id: catalog

    readonly property var all: [
        { id: "clock", name: qsTr("Clock"), description: qsTr("Analog and digital time"),
          sizes: ["small", "medium", "large"], glyph: "preferences-system-time-symbolic" },
        { id: "weather", name: qsTr("Weather"), description: qsTr("Current conditions and forecast"),
          sizes: ["small", "medium", "large"], glyph: "weather-clear-symbolic" },
        { id: "calendar", name: qsTr("Calendar"), description: qsTr("Today and your next events"),
          sizes: ["small", "medium", "large"], glyph: "x-office-calendar-symbolic" },
        { id: "battery", name: qsTr("Batteries"), description: qsTr("Phone and accessory charge levels"),
          sizes: ["small", "medium", "large"], glyph: "battery-symbolic" },
        { id: "stack", name: qsTr("Smart Stack"), description: qsTr("Swipe through several widgets"),
          sizes: ["small", "medium", "large"], glyph: "view-list-symbolic" }
    ]
    readonly property var sizeNames: ["small", "medium", "large"]

    function list() { return all.slice() }
    function entry(id) {
        for (var i = 0; i < all.length; ++i)
            if (all[i].id === id)
                return all[i]
        return null
    }
    function sizes(id) {
        var e = entry(id)
        return e ? e.sizes.slice() : []
    }
    function supports(id, size) { return sizes(id).indexOf(size) >= 0 }
    // Footprint on the home grid (columns x rows of icon cells).
    function cells(size) {
        switch (size) {
        case "small": return { cols: 2, rows: 2 }
        case "medium": return { cols: 4, rows: 2 }
        case "large": return { cols: 4, rows: 4 }
        default: return { cols: 0, rows: 0 }
        }
    }
    function sizeLabel(size) {
        return size === "small" ? qsTr("Small") : size === "medium" ? qsTr("Medium") : size === "large" ? qsTr("Large") : size
    }

    readonly property Component clockC: Component { ClockWidget {} }
    readonly property Component batteryC: Component { BatteryWidget {} }
    readonly property Component weatherC: Component { WeatherWidget {} }
    readonly property Component calendarC: Component { CalendarWidget {} }
    readonly property Component stackC: Component { WidgetStack {} }

    function component(id) {
        switch (id) {
        case "clock": return clockC
        case "battery": return batteryC
        case "weather": return weatherC
        case "calendar": return calendarC
        case "stack": return stackC
        default: return null
        }
    }
    // Instantiate `id` at `size` under `parent`; null for an unknown id or size.
    function create(id, size, parent, props) {
        var c = component(id)
        if (!c || !supports(id, size))
            return null
        var p = props || {}
        p.size = size
        return c.createObject(parent, p)
    }
}
