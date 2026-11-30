// Main — the shell composition. OWNED BY CORE.
//
// Fixed z-order (low -> high). Each layer is a ShellSlot filled by exactly one
// module component; modules never add layers here — they fill their own.
//
//   underlay (blurred by Materials above it):
//      0  wallpaper           Tessera.Wallpaper      Wallpaper
//     10  homescreen          Tessera.HomeScreen     HomeScreen  (embeds AppLibrary, widgets)
//     20  appwindows          Tessera.AppSwitcher    AppWindowLayer
//   overlays:
//     25  search              Tessera.Search         SearchOverlay
//     30  appswitcher         Tessera.AppSwitcher    AppSwitcher (cards + home gesture)
//     40  lockscreen          Tessera.LockScreen     LockScreen
//     50  notificationcenter  Tessera.Notifications  NotificationCenter
//     60  statusbar           Tessera.StatusBar      StatusBar
//     65  banners             Tessera.Notifications  NotificationBanners
//     70  controlcenter       Tessera.ControlCenter  ControlCenter (reachable on the lock screen)
//     80  osd                 Tessera.Osd            Osd
//     90  power               Tessera.Power          PowerLayer
//     95  setup               Tessera.Setup          SetupAssistant
//    100  keyboard            Tessera.Keyboard       Keyboard (above setup: setup needs text entry)
//    110  touches             Tessera.Core           TouchVisualizer (dev)
import QtQuick
import Tessera.Core
import Tessera.Wallpaper
import Tessera.HomeScreen
import Tessera.AppSwitcher
import Tessera.Search
import Tessera.LockScreen
import Tessera.Notifications
import Tessera.StatusBar
import Tessera.ControlCenter
import Tessera.Osd
import Tessera.Power
import Tessera.Setup
import Tessera.Keyboard
import Tessera.Services

Item {
    id: shell
    objectName: "shell"
    width: Theme.screenWidth
    height: Theme.screenHeight

    // Instantiate the service singletons eagerly so their side effects
    // (hardware key wiring, registry entries, D-Bus watchers) exist from the start.
    readonly property var services: [Battery, Network, Bluetooth, Audio, Display, Rotation, Media, Telephony, Flashlight]

    Item {
        id: underlay
        objectName: "underlay"
        anchors.fill: parent

        ShellSlot {
            id: wallpaperSlot
            name: "wallpaper"
            z: 0
            sourceComponent: Component { Wallpaper { variant: "home" } }
        }
        ShellSlot { name: "homescreen"; z: 10; sourceComponent: Component { HomeScreen {} } }
        ShellSlot { name: "appwindows"; z: 20; sourceComponent: Component { AppWindowLayer {} } }
    }

    ShellSlot { name: "search"; z: 25; sourceComponent: Component { SearchOverlay {} } }
    ShellSlot { name: "appswitcher"; z: 30; sourceComponent: Component { AppSwitcher {} } }
    ShellSlot { name: "lockscreen"; z: 40; sourceComponent: Component { LockScreen {} } }
    ShellSlot { name: "notificationcenter"; z: 50; sourceComponent: Component { NotificationCenter {} } }
    ShellSlot { name: "statusbar"; z: 60; sourceComponent: Component { StatusBar {} } }
    ShellSlot { name: "banners"; z: 65; sourceComponent: Component { NotificationBanners {} } }
    ShellSlot { name: "controlcenter"; z: 70; sourceComponent: Component { ControlCenter {} } }
    ShellSlot { name: "osd"; z: 80; sourceComponent: Component { Osd {} } }
    ShellSlot { name: "power"; z: 90; sourceComponent: Component { PowerLayer {} } }
    ShellSlot { name: "setup"; z: 95; sourceComponent: Component { SetupAssistant {} } }
    ShellSlot { name: "keyboard"; z: 100; sourceComponent: Component { Keyboard {} } }
    ShellSlot { name: "touches"; z: 110; sourceComponent: Component { TouchVisualizer {} } }

    // Dev/hardware home key.
    Connections {
        target: HardwareKeys
        function onHomePressed() {
            if (!ShellState.locked)
                ShellState.goHome()
        }
    }

    Binding { target: Backdrops; property: "underlay"; value: underlay }
    Binding { target: Backdrops; property: "wallpaper"; value: wallpaperSlot.item }
    Component.onCompleted: Registry.registerObject("shell", shell)
}
