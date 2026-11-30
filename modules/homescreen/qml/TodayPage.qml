// TodayPage - the widget page left of the first home page (swipe right on page 1).
// One column grid shared with the home pages: every widget edge lines up with the grid's widgets.
import QtQuick
import Tessera.Core

Item {
    id: root
    property var home

    readonly property real x0: home.gridX0 + home.widgetGap / 2

    ShellText {
        x: root.x0
        y: Theme.safeArea.top + Theme.spacing.xs
        width: parent.width - 2 * root.x0
        text: Clock.longDate
        font: Theme.title3
        color: Theme.onWallpaper
    }
    WidgetHost {
        objectName: "todayWidget"
        x: root.x0; y: home.gridY0
        width: home.widgetWidth(2); height: home.widgetHeight(2)
        widget: "ClockWidget"; size: "small"; enabled: false
    }
    WidgetHost {
        objectName: "todayWidget"
        x: root.x0 + 2 * home.cellW; y: home.gridY0
        width: home.widgetWidth(2); height: home.widgetHeight(2)
        widget: "BatteryWidget"; size: "small"; enabled: false
    }
    WidgetHost {
        objectName: "todayWidget"
        x: root.x0; y: home.gridY0 + 2 * home.rowH
        width: home.widgetWidth(4); height: home.widgetHeight(2)
        widget: "WeatherWidget"; size: "medium"; enabled: false
    }
    WidgetHost {
        objectName: "todayWidget"
        x: root.x0; y: home.gridY0 + 4 * home.rowH
        width: home.widgetWidth(4); height: home.widgetHeight(2)
        widget: "CalendarWidget"; size: "medium"; enabled: false
    }
}
