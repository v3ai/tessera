import QtQuick
import Tessera.Kit

// The app's content: four tabs, each its own NavigationStack, and the full-screen ring alert
// above everything. Main.qml puts it into the AppWindow (tests use it on its own).
Item {
    id: win

    property alias currentTab: tabs.currentIndex
    objectName: "clockContent"

    // Scriptable entry points (screenshots, tests).
    function ringAlarm(id) { AlarmManager.ringAlarm(id) }
    function ringTimer(title) { AlarmManager.ringTimer(title) }

    Item {
        id: pages
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: tabs.top

        NavigationStack {
            objectName: "worldStack"
            anchors.fill: parent
            visible: tabs.currentIndex === 0
            initialItem: Component { WorldClockPage { } }
        }
        NavigationStack {
            objectName: "alarmStack"
            anchors.fill: parent
            visible: tabs.currentIndex === 1
            initialItem: Component { AlarmsPage { } }
        }
        NavigationStack {
            objectName: "stopwatchStack"
            anchors.fill: parent
            visible: tabs.currentIndex === 2
            initialItem: Component { StopwatchPage { } }
        }
        NavigationStack {
            objectName: "timerStack"
            anchors.fill: parent
            visible: tabs.currentIndex === 3
            initialItem: Component { TimersPage { } }
        }
    }

    TabBar {
        id: tabs
        objectName: "tabs"
        anchors.bottom: parent.bottom
        width: parent.width
        model: [{ title: "World Clock", icon: "globe" },
                { title: "Alarms", icon: "bell" },
                { title: "Stopwatch", icon: "clock" },
                { title: "Timers", icon: "refresh" }]
        onSelected: (i) => currentIndex = i
    }

    RingOverlay {
        anchors.fill: parent
    }

    // `--alarm=<id>` is how the systemd user timer starts the app for an alarm that went off while it was closed.
    Component.onCompleted: {
        for (const a of Qt.application.arguments) {
            if (a.indexOf("--alarm=") === 0) {
                currentTab = 1
                AlarmManager.ringAlarm(a.substring(8))
            }
        }
    }
}
