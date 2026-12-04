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

    // `appId`: the app a tap on the widget opens (Tessera app id); `apps`: every id that app may be
    // installed under (Tessera app, mock app), tried in order by appFor().
    readonly property var all: [
        { id: "clock", name: qsTr("Clock"), description: qsTr("Analog and digital time"),
          sizes: ["small", "medium", "large"], glyph: "preferences-system-time-symbolic",
          appId: "org.tessera.Clock", apps: ["org.tessera.Clock", "org.tessera.mock.clock"] },
        { id: "weather", name: qsTr("Weather"), description: qsTr("Current conditions and forecast"),
          sizes: ["small", "medium", "large"], glyph: "weather-clear-symbolic",
          appId: "org.tessera.Weather", apps: ["org.tessera.Weather", "org.tessera.mock.weather"] },
        { id: "calendar", name: qsTr("Calendar"), description: qsTr("Today and your next events"),
          sizes: ["small", "medium", "large"], glyph: "x-office-calendar-symbolic",
          appId: "org.tessera.Calendar", apps: ["org.tessera.Calendar", "org.tessera.mock.calendar"] },
        { id: "battery", name: qsTr("Batteries"), description: qsTr("Phone and accessory charge levels"),
          sizes: ["small", "medium", "large"], glyph: "battery-symbolic",
          appId: "org.tessera.Settings", apps: ["org.tessera.Settings", "org.tessera.mock.settings"] },
        { id: "stack", name: qsTr("Stack"), description: qsTr("Swipe through several widgets"),
          sizes: ["small", "medium", "large"], glyph: "view-list-symbolic",
          appId: "", apps: [] }
    ]
    readonly property var sizeNames: ["small", "medium", "large"]

    function list(): var { return all.slice() }
    function entry(id: var): var {
        for (var i = 0; i < all.length; ++i)
            if (all[i].id === id)
                return all[i]
        return null
    }
    function sizes(id: var): var {
        var e = entry(id)
        return e ? e.sizes.slice() : []
    }
    function supports(id: var, size: var): bool { return sizes(id).indexOf(size) >= 0 }
    // Footprint on the home grid (columns x rows of icon cells).
    function cells(size: var): var {
        switch (size) {
        case "small": return { cols: 2, rows: 2 }
        case "medium": return { cols: 4, rows: 2 }
        case "large": return { cols: 4, rows: 4 }
        default: return { cols: 0, rows: 0 }
        }
    }
    // App a tap on widget `id` launches: the first of the entry's `apps` that is installed, else
    // "". For a stack, pass the WidgetStack item: its current widget decides.
    function appFor(id: var, widgetItem: var): var {
        if (id === "stack") {
            var ids = widgetItem && widgetItem.widgetIds ? widgetItem.widgetIds : []
            var i = widgetItem && widgetItem.currentIndex !== undefined ? widgetItem.currentIndex : 0
            return ids.length > 0 ? appFor(ids[Math.max(0, Math.min(ids.length - 1, i))]) : ""
        }
        var e = entry(id)
        if (!e)
            return ""
        for (var k = 0; k < e.apps.length; ++k)
            if (AppModel.indexOf(e.apps[k]) >= 0)
                return e.apps[k]
        return ""
    }
    // Home grid metrics (local until core has Theme.grid.columnPitch/rowPitch/widgetSize: see
    // docs/core-requests/widgets.md). Widgets span whole cells and line up with the icon edges:
    // a widget is 2 x overhang wider than the icons it covers and as tall as icon top to icon bottom.
    readonly property real iconSize: 60
    readonly property real columnPitch: 90
    readonly property real rowPitch: 98
    readonly property real overhang: 4
    // Frame size of a widget size on the home grid: small 158 x 158, medium 338 x 158, large 338 x 354.
    function frameSize(size: var): var {
        var c = cells(size)
        if (c.cols === 0)
            c = cells("small")
        return Qt.size((c.cols - 1) * columnPitch + iconSize + 2 * overhang, (c.rows - 1) * rowPitch + iconSize)
    }
    function sizeLabel(size: var): var {
        return size === "small" ? qsTr("Small") : size === "medium" ? qsTr("Medium") : size === "large" ? qsTr("Large") : size
    }

    readonly property Component clockC: Component { ClockWidget {} }
    readonly property Component batteryC: Component { BatteryWidget {} }
    readonly property Component weatherC: Component { WeatherWidget {} }
    readonly property Component calendarC: Component { CalendarWidget {} }
    readonly property Component stackC: Component { WidgetStack {} }

    function component(id: var): var {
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
    function create(id: var, size: var, parent: var, props: var): var {
        var c = component(id)
        if (!c || !supports(id, size))
            return null
        var p = props || {}
        p.size = size
        return c.createObject(parent, p)
    }
}
