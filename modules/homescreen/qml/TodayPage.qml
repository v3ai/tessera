// TodayPage - the widget page left of the first home page (swipe right on page 1).
import QtQuick
import Tessera.Core

Item {
    id: root
    property var home

    readonly property real gap: 12

    ShellText {
        x: home.gridX0
        y: Theme.safeArea.top + 6
        width: parent.width - 2 * home.gridX0
        text: Clock.longDate
        font: Theme.title3
        color: Theme.onWallpaper
    }
    WidgetHost {
        x: home.gridX0 - 2; y: home.gridY0 + 6
        width: 2 * home.cellW - root.gap; height: 2 * home.rowH - root.gap
        widget: "ClockWidget"; size: "small"; enabled: false
    }
    WidgetHost {
        x: home.gridX0 - 2 + 2 * home.cellW + root.gap / 2; y: home.gridY0 + 6
        width: 2 * home.cellW - root.gap; height: 2 * home.rowH - root.gap
        widget: "BatteryWidget"; size: "small"; enabled: false
    }
    WidgetHost {
        x: home.gridX0 - 2; y: home.gridY0 + 6 + 2 * home.rowH
        width: 4 * home.cellW - root.gap; height: 2 * home.rowH - root.gap
        widget: "WeatherWidget"; size: "medium"; enabled: false
    }
    WidgetHost {
        x: home.gridX0 - 2; y: home.gridY0 + 6 + 4 * home.rowH
        width: 4 * home.cellW - root.gap; height: 2 * home.rowH - root.gap
        widget: "CalendarWidget"; size: "medium"; enabled: false
    }
}
