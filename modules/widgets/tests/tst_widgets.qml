import QtQuick
import QtTest
import Tessera.Core
import Tessera.Widgets

Item {
    width: 393
    height: 851

    Column {
        ClockWidget { id: clock }
        BatteryWidget { id: battery }
        WeatherWidget { id: weather }
        CalendarWidget { id: calendar }
        WidgetFrame { id: medium; size: "medium" }
        WidgetFrame { id: large; size: "large" }
    }

    TestCase {
        name: "Widgets"
        when: windowShown

        function test_sizes() {
            compare(clock.width, clock.height)
            fuzzyCompare(medium.width, 2 * clock.width + Theme.spacing.l, 0.5)
            compare(medium.height, clock.height)
            compare(large.height, large.width)
        }
        function test_clock() {
            compare(findChild(clock, "widgetTime").text, Clock.time)
        }
    }
}
