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
//     55  call                Tessera.Services       CallOverlay (above the lock screen and every panel, below the status bar)
//     60  statusbar           Tessera.StatusBar      StatusBar
//     65  banners             Tessera.Notifications  NotificationBanners
//     70  controlcenter       Tessera.ControlCenter  ControlCenter (reachable on the lock screen)
//     80  osd                 Tessera.Osd            Osd
//     90  power               Tessera.Power          PowerLayer
//     95  setup               Tessera.Setup          SetupAssistant
//    100  keyboard            Tessera.Keyboard       Keyboard (above setup: setup needs text entry)
//    105  nightshift (plain overlay, not a slot) warm tint while Display.nightShift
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
    // While power shows its compact banner for an unlocked incoming call, the full-screen call view stays hidden.
    readonly property bool callBannerUp: {
        Registry.names
        const p = Registry.object("slot.power")
        return p ? !!p.useBanner : false
    }
    ShellSlot { name: "call"; z: 55; visible: !shell.callBannerUp; sourceComponent: Component { CallOverlay {} } }
    ShellSlot { name: "statusbar"; z: 60; sourceComponent: Component { StatusBar {} } }
    ShellSlot { name: "banners"; z: 65; sourceComponent: Component { NotificationBanners {} } }
    ShellSlot { name: "controlcenter"; z: 70; sourceComponent: Component { ControlCenter {} } }
    ShellSlot { name: "osd"; z: 80; sourceComponent: Component { Osd {} } }
    ShellSlot { name: "power"; z: 90; sourceComponent: Component { PowerLayer {} } }
    ShellSlot { name: "setup"; z: 95; sourceComponent: Component { SetupAssistant {} } }
    ShellSlot { name: "keyboard"; z: 100; sourceComponent: Component { Keyboard {} } }

    // Night shift: a warm wash over the whole UI (the panel has no gamma control through logind).
    Rectangle {
        objectName: "nightShift"
        anchors.fill: parent
        z: 105
        color: Theme.nightShiftTint
        visible: opacity > 0.001
        opacity: Display.nightShift ? 1 : 0
        enabled: false
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }
    }

    ShellSlot { name: "touches"; z: 110; sourceComponent: Component { TouchVisualizer {} } }

    // Dev/hardware home key.
    Connections {
        target: HardwareKeys
        function onHomePressed() {
            if (ShellState.screenOn && !ShellState.locked)
                ShellState.goHome()
        }
    }

    // A call exists: the shell keeps the screen on and the lock screen skips its own animations.
    Binding { target: ShellState; property: "callActive"; value: Telephony.callState !== "idle" }

    // Anything may ask for the display to light up (ShellState.requestWake(reason)); power obeys.
    Connections {
        target: ShellState
        function onWakeRequested(reason) { PowerController.wakeForEvent() }
    }
    // Clients on screen holding a Wayland idle inhibitor (video players) keep the phone awake:
    // mirror AppWindowModel.idleInhibitors into PowerController's counted inhibit.
    property int appIdleInhibits: 0
    function syncIdleInhibits() {
        const n = AppWindowModel.idleInhibitors
        while (appIdleInhibits < n) { PowerController.inhibitIdle(); appIdleInhibits++ }
        while (appIdleInhibits > n) { PowerController.uninhibitIdle(); appIdleInhibits-- }
    }
    Connections {
        target: AppWindowModel
        function onIdleInhibitorsChanged() { shell.syncIdleInhibits() }
    }
    Component.onDestruction: { while (appIdleInhibits > 0) { PowerController.uninhibitIdle(); appIdleInhibits-- } }
    // A notification allowed to alert (DND/mute already applied by the store) lights a blanked or locked phone.
    property var notificationStore: Registry.object("NotificationStore")
    Connections {
        target: Registry
        function onObjectRegistered(name, object) { if (name === "NotificationStore") shell.notificationStore = object }
    }
    Connections {
        target: shell.notificationStore
        ignoreUnknownSignals: true
        function onBanner(id) {
            if (ShellState.locked || !ShellState.screenOn)
                ShellState.requestWake("notification")
        }
    }
    // Incoming call lights the screen too.
    Connections {
        target: Telephony
        function onIncomingCall() { ShellState.requestWake("call") }
    }

    Binding { target: Backdrops; property: "underlay"; value: underlay }
    Binding { target: Backdrops; property: "wallpaper"; value: wallpaperSlot.item }
    Component.onCompleted: { Registry.registerObject("shell", shell); syncIdleInhibits() }
}
