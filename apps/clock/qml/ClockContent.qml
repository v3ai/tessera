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

    // Only the tab on screen is built before the first frame. The others follow one by one
    // right after it (a tab that is opened earlier is built at that moment), so their state is
    // there without delaying the start: the timers page restores running countdowns.
    property int _built: 0
    Timer {
        interval: 120
        repeat: true
        running: KitSettings.startupDone && win._built < 3
        onTriggered: win._built += 1
    }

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
        Loader {
            anchors.fill: parent
            visible: tabs.currentIndex === 1
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || win._built >= 1
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "alarmStack"
                initialItem: Component { AlarmsPage { } }
            }
        }
        Loader {
            anchors.fill: parent
            visible: tabs.currentIndex === 2
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || win._built >= 2
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "stopwatchStack"
                initialItem: Component { StopwatchPage { } }
            }
        }
        Loader {
            anchors.fill: parent
            visible: tabs.currentIndex === 3
            // Built when first shown or when its turn comes, and kept from then on.
            readonly property bool due: visible || win._built >= 3
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "timerStack"
                initialItem: Component { TimersPage { } }
            }
        }
    }

    ClockTabBar {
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

    // `--alarm=<id>` / `--timer=<id>` is how a systemd user timer starts the app for an alarm or
    // countdown that went off while it was closed. When a Clock is already open, the second
    // process hands the event over (D-Bus) and exits, so only one instance ever rings or writes.
    Component.onCompleted: {
        for (const a of Qt.application.arguments) {
            const isAlarm = a.indexOf("--alarm=") === 0
            const isTimer = a.indexOf("--timer=") === 0
            if (!isAlarm && !isTimer)
                continue
            const kind = isAlarm ? "alarm" : "timer"
            const id = a.substring(8)
            if (!AlarmManager.primary && AlarmManager.handOff(kind, id)) {
                Qt.callLater(Qt.quit)
                return
            }
            if (isAlarm) {
                currentTab = 1
                AlarmManager.fireAlarm(id)
            } else {
                currentTab = 3
                AlarmManager.fireTimer(id)
            }
        }
    }
}
