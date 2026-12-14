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
//     30  appswitcher         Tessera.AppSwitcher    AppSwitcher (cards + home gesture);
//                                                    101 while the keyboard is up over an app, so the
//                                                    home indicator and bottom-edge swipe stay on top

//     40  lockscreen          Tessera.LockScreen     LockScreen
//     45  voice               Tessera.Voice          VoiceOverlay (Vera: above apps and the lock screen, below the
//                                                    call UI, banners, Control Center and the power menu)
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
//    115  perf                Tessera.Osd            PerfOverlay (developer.perfOverlay; loaded only while on)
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
import Tessera.Voice

Item {
    id: shell
    objectName: "shell"
    width: Theme.screenWidth
    height: Theme.screenHeight

    // Instantiate the service singletons eagerly so their side effects
    // (hardware key wiring, registry entries, D-Bus watchers) exist from the start.
    readonly property var services: [Battery, Network, Bluetooth, Audio, Display, Rotation, Media, Telephony, Flashlight]

    // ------------------------------------------------ boot order
    // With deferSlots (the compositor; tests and tessera-shot keep it off), Main creates only
    // what the first frame shows: wallpaper, status bar, home indicator, app windows, and the
    // lock screen, home screen or setup assistant, whichever the boot starts in. Every other
    // slot is a LazySlot that waits for that first frame: its module type is then compiled on
    // Qt's loader thread and created asynchronously (incubated between frames), one slot after
    // the other in `bootOrder`. The panels nobody can see yet (Control Center, keyboard,
    // search, ...) no longer hold up the first frame. `bootComplete` turns true once every
    // slot is up; tessera logs both moments ("tessera: startup: ...").
    // The keyboard comes right after the home screen (which only waits when booted locked):
    // the first app or the setup assistant may focus a text field within a second of boot.
    property bool deferSlots: Session.compositor
    readonly property bool bootComplete: !deferSlots || (_bootStarted && _bootQueue.length === 0)
    readonly property var bootOrder: [homeSlot, keyboardSlot, lockSlot, powerSlot, voiceSlot, ccSlot, ncSlot, bannersSlot,
                                      callSlot, osdSlot, searchSlot, setupSlot]
    // Test knob: slot name -> ms to hold that slot back once it is its turn (the slots behind it
    // wait too), as on a slow boot. tessera sets it from TESSERA_TEST_SLOT_DELAY
    // ("keyboard:3000,..."); keyboard.e2e_late uses it to type into a client that asked for
    // the keyboard before the keyboard slot existed.
    property var bootDelays: ({})
    property bool _bootStarted: false
    property var _bootQueue: []
    signal bootSlotsLoaded()

    // A slot whose QML file (uri/typeName, compiled into its module) is loaded when the slot
    // loads instead of being compiled with Main. Main loads it synchronously while it is created
    // (deferSlots off, or bootCritical), exactly like a plain ShellSlot; otherwise the boot
    // sequence does, later. By URL, not Qt.createComponent(uri, type): an asynchronous
    // module-type component crashes the incubator (Qt 6.10, QQmlComponentPrivate::beginCreate).
    // Keep every slot's module imported above: the import is what registers its compiled files.
    component LazySlot: ShellSlot {
        id: lazy
        required property string uri
        required property string typeName
        readonly property url url: "qrc:/qt/qml/" + uri.replace(/\./g, "/") + "/" + typeName + ".qml"
        property bool bootCritical: false
        // Deferred slots: set by the boot sequence, in bootOrder.
        property bool released: false
        property Component _pending: null
        property bool _failed: false
        readonly property bool settled: !active || status === Loader.Ready || status === Loader.Error
            || (_pending !== null && _pending.status === Component.Error)

        sourceComponent: null
        function loadNow(): void {
            const c = Qt.createComponent(url)
            if (c.status === Component.Error)
                console.error("ShellSlot", name, c.errorString())
            sourceComponent = c
        }
        // Compiles the file off the GUI thread; the item is created (incubated) once released.
        function prepare(): void {
            if (sourceComponent !== null || _pending !== null)
                return
            asynchronous = true
            _pending = Qt.createComponent(url, Component.Asynchronous, lazy)
            _pending.statusChanged.connect(_apply)
            _apply()
        }
        function _apply(): void {
            if (_pending === null)
                return
            if (_pending.status === Component.Error) {
                if (!_failed)
                    console.error("ShellSlot", name, _pending.errorString())
                _failed = true
            } else if (released && _pending.status === Component.Ready && sourceComponent === null)
                sourceComponent = _pending
        }
        onReleasedChanged: _apply()
    }
    // Document order: the order in which Main creates them when nothing is deferred.
    readonly property var lazySlots: [homeSlot, searchSlot, lockSlot, voiceSlot, ncSlot, callSlot, bannersSlot, ccSlot,
                                      osdSlot, powerSlot, setupSlot, keyboardSlot]

    function _startDeferredSlots(): void {
        if (_bootStarted)
            return
        const queue = []
        for (const s of bootOrder) {
            if (s.sourceComponent !== null || !Session.slotEnabled(s.name))
                continue
            s.settledChanged.connect(_bootNext)
            s.prepare()
            queue.push(s)
        }
        _bootQueue = queue
        _bootStarted = true
        _bootNext()
    }
    property bool _bootBusy: false
    function _bootNext(): void {
        if (!_bootStarted || _bootBusy)
            return
        _bootBusy = true
        let q = _bootQueue
        // Release the head; a slot that is already settled (failed to compile, or created at
        // once) gives way to the next one right here.
        while (q.length > 0) {
            const hold = bootDelays[q[0].name]
            if (hold > 0 && !q[0].released) {
                if (!bootDelayTimer.running) {
                    bootDelayTimer.interval = hold
                    bootDelayTimer.slotName = q[0].name
                    bootDelayTimer.start()
                }
                break
            }
            q[0].released = true
            if (!q[0].settled)
                break
            q = q.slice(1)
        }
        _bootBusy = false
        if (q.length !== _bootQueue.length) {
            _bootQueue = q
            if (q.length === 0)
                bootSlotsLoaded()
        }
    }
    Timer {
        id: bootDelayTimer
        property string slotName: ""
        onTriggered: {
            const d = Object.assign({}, shell.bootDelays)
            delete d[slotName]
            shell.bootDelays = d
            shell._bootNext()
        }
    }
    // The first frame is on screen: load the rest. Without a frame (no window), after 2 s.
    Connections {
        target: shell.deferSlots && !shell._bootStarted ? shell.Window.window : null
        function onFrameSwapped() { shell._startDeferredSlots() }
    }
    Timer {
        interval: 2000
        running: shell.deferSlots && !shell._bootStarted
        onTriggered: shell._startDeferredSlots()
    }

    Item {
        id: underlay
        objectName: "underlay"
        anchors.fill: parent

        // Under the resting lock screen (its own wallpaper is opaque) nobody sees the home
        // wallpaper, yet it was a full-screen blended quad in every frame the lock screen drew.
        // It is clipped to one point then, not hidden: hiding drops its cached layers, and the
        // first frame of the unlock swipe would render the art and every blur of it again.
        // Glass that blurs the underlay (Control Center over the lock screen, the volume HUD)
        // brings it back for as long as it looks.
        Item {
            id: wallpaperClip
            objectName: "wallpaperClip"
            z: 0
            clip: shell.wallpaperCovered
            width: shell.wallpaperCovered ? 1 : underlay.width
            height: shell.wallpaperCovered ? 1 : underlay.height
            ShellSlot {
                id: wallpaperSlot
                name: "wallpaper"
                anchors.fill: undefined
                width: underlay.width
                height: underlay.height
                sourceComponent: Component { Wallpaper { variant: "home" } }
            }
        }
        LazySlot { id: homeSlot; name: "homescreen"; z: 10; uri: "Tessera.HomeScreen"; typeName: "HomeScreen"
                   bootCritical: !ShellState.locked }
        ShellSlot { id: appSlot; name: "appwindows"; z: 20; sourceComponent: Component { AppWindowLayer {} } }
    }

    LazySlot { id: searchSlot; name: "search"; z: 25; uri: "Tessera.Search"; typeName: "SearchOverlay" }
    // The keyboard (z 100) covers the bottom edge. While it is up and nothing that sits
    // between the two layers is open, the switcher - idle it draws only the home indicator
    // and the bottom-edge strip, the rest passes touches through - moves above it, so the
    // indicator stays visible and a swipe from the bottom still goes home (keyboard spec 4, K7).
    readonly property bool switcherOverKeyboard: ShellState.keyboardVisible && ShellState.setupComplete
        && !ShellState.locked && !ShellState.ncOpen && !ShellState.ccOpen && !ShellState.powerMenuOpen
    ShellSlot {
        id: switcherSlot
        name: "appswitcher"
        z: shell.switcherOverKeyboard ? 101 : 30
        sourceComponent: Component { AppSwitcher {} }
    }
    LazySlot { id: lockSlot; name: "lockscreen"; z: 40; uri: "Tessera.LockScreen"; typeName: "LockScreen"
               bootCritical: ShellState.locked || ShellState.ncShown > 0 }
    // Vera listens from boot (the power button and "Hey Vera" start her), so she loads early.
    LazySlot { id: voiceSlot; name: "voice"; z: 45; uri: "Tessera.Voice"; typeName: "VoiceOverlay" }
    // "Hey Vera": only while the assistant is turned on (voice.enabled), the screen is on, setup is done, no call, and (locked) voice.whenLocked.
    Binding {
        target: VoiceEngine
        property: "wakeWordEnabled"
        value: LiveSettings.voiceEnabled && LiveSettings.voiceWakeWord && ShellState.screenOn && ShellState.setupComplete && !ShellState.callActive
               && (!ShellState.locked || LiveSettings.voiceWhenLocked)
    }
    LazySlot { id: ncSlot; name: "notificationcenter"; z: 50; uri: "Tessera.Notifications"; typeName: "NotificationCenter" }
    // While power shows its compact banner for an unlocked incoming call, the full-screen call view stays hidden.
    readonly property bool callBannerUp: {
        Registry.names
        const p = Registry.object("slot.power")
        return p ? !!p.useBanner : false
    }
    LazySlot { id: callSlot; name: "call"; z: 55; visible: !shell.callBannerUp; uri: "Tessera.Services"; typeName: "CallOverlay"
               bootCritical: Telephony.callState !== "idle" }
    ShellSlot {
        name: "statusbar"
        z: 60
        sourceComponent: Component {
            StatusBar {
                // What is behind the bar (spec 3.4): dark content over a light strip, with hysteresis.
                backdropLuminance: barSampler.luminance
                // Delayed: the bar's colour Behavior starts an animation, and Qt then brings every
                // running animation up to date at once, so a switcher spring could tick inside
                // barLight's own update and change switcher state barLight reads (a binding loop
                // that dropped the update; seen under load in appswitcher.gesture_quick-stack).
                // One event loop turn later the colour change animates all the same.
                Binding on lightBackdrop {
                    value: shell.barLight
                    delayed: true
                }
                onTapped: shell.scrollToTop()
            }
        }
    }
    LazySlot { id: bannersSlot; name: "banners"; z: 65; uri: "Tessera.Notifications"; typeName: "NotificationBanners" }
    LazySlot { id: ccSlot; name: "controlcenter"; z: 70; uri: "Tessera.ControlCenter"; typeName: "ControlCenter" }
    LazySlot { id: osdSlot; name: "osd"; z: 80; uri: "Tessera.Osd"; typeName: "Osd" }
    LazySlot { id: powerSlot; name: "power"; z: 90; uri: "Tessera.Power"; typeName: "PowerLayer" }
    LazySlot { id: setupSlot; name: "setup"; z: 95; uri: "Tessera.Setup"; typeName: "SetupAssistant"
               bootCritical: !ShellState.setupComplete }
    // Idle frames go with a Qt race: when every running animation is in a pause phase
    // (a Kit press highlight's PauseAnimation, a caret blink) QUnifiedTimer stops the
    // animation driver itself, and stopping that last animation then warns
    // "QUnifiedTimer::stopAnimationDriver: driver is not running". The always-on setup
    // greeting used to hide it. A pause that never ends keeps the timer list non-empty;
    // being a pause it neither runs the driver nor renders frames (shell.tst_idleframes).
    PauseAnimation {
        duration: 86400000 // a day: the pause timer wakes once a day
        loops: Animation.Infinite
        running: true
    }
    // Idle frames (device bug W6): the greeting cycles words (and drifts its glows) whenever
    // the hello step is current, which it is again after setup finished - hidden, but
    // the animations keep the scene graph rendering at full rate forever. Hold it while
    // the assistant is not on screen (requested from setup in docs/core-requests/shell.md).
    readonly property var setupGreeting: setupSlot.item ? findNamed(setupSlot.item, "greeting") : null
    Binding {
        target: shell.setupGreeting
        property: "running"
        value: false
        when: shell.setupGreeting !== null && !setupSlot.item.visible
        restoreMode: Binding.RestoreBindingOrValue
    }
    // Same bug class: the analog clock widget springs its seconds hand on every Clock tick,
    // ~25 frames a second, also while an app or the lock screen covers the home screen.
    // Hidden clocks jump instead (one frame per tick): while an app, the lock screen or a
    // blank display covers the home screen, and on the Today page (left of page 0) while it
    // is scrolled off. The widget module is asked to do this itself (core-requests/shell.md).
    readonly property bool wallpaperCovered: Backdrops.underlayUsers === 0 && lockSlot.item !== null
        && lockSlot.status === Loader.Ready && lockSlot.item.visible
        && ShellState.locked && ShellState.lockProgress <= 0 && !ShellState.appVisible
    readonly property bool homeCovered: (ShellState.appVisible && !ShellState.switcherOpen)
        || (ShellState.locked && ShellState.lockProgress <= 0) || !ShellState.screenOn
    readonly property bool todayShown: homeSlot.item !== null && homeSlot.item.pagePosition !== undefined
        && homeSlot.item.pagePosition < -0.001
    // Runs on every app launch and close: the tree walk is C++ (ItemSearch), the home
    // screen has ~2500 items (1.7 ms per walk in JavaScript on the desktop).
    function holdHiddenClocks(): void {
        const home = homeSlot.item
        if (!home)
            return
        const clocks = ItemSearch.findAll(home, "widgetAnalog")
        for (let i = 0; i < clocks.length; ++i) {
            const item = clocks[i]
            if (item._ready === undefined)
                continue
            const today = ItemSearch.insideNamed(item, "todayPage", home)
            item._ready = !homeCovered && item.visible && (!today || todayShown)
        }
    }
    onHomeCoveredChanged: Qt.callLater(holdHiddenClocks)
    onTodayShownChanged: Qt.callLater(holdHiddenClocks)
    Connections {
        target: homeSlot
        function onLoaded() { Qt.callLater(shell.holdHiddenClocks) }
    }
    // Widgets come and go in edit mode (widget picker previews, added or removed clocks).
    Connections {
        target: ShellState
        function onEditModeChanged() { Qt.callLater(shell.holdHiddenClocks) }
    }
    LazySlot { id: keyboardSlot; name: "keyboard"; z: 100; uri: "Tessera.Keyboard"; typeName: "Keyboard" }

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

    // ------------------------------------------- appearance cross-fade (foundations 4.10)
    // Switching light/dark fades the old frame out over the new one. The old frame
    // has to exist before the switch, and a property change gives no warning, so a
    // snapshot of the whole shell (client surfaces included) is refreshed on every
    // press while a switch is likely: Control Center open, the Settings app in front,
    // setup running. The flip then happens on that tap's release. A snapshot serves
    // one switch; switches without a fresh one (schedule, scripts) are instant.
    // Fades are kept under Reduce Motion, only shorter.
    readonly property int appearanceFadeMs: ShellState.reduceMotion ? 150 : 300  // spec 4.10 (est.)
    // A tap lasts a frame or two. Slow test hosts (TESSERA_TEST_TIMEOUT_SCALE) take
    // longer than this to render one frame of the whole shell.
    readonly property int appearanceSnapshotMaxAge: 1500 * Session.timeoutScale
    readonly property bool appearanceMayFlip: ShellState.ccOpen || !ShellState.setupComplete
        || ShellState.foregroundAppId === "org.tessera.Settings"
    PressWatcher {
        id: presses
        objectName: "appearancePresses"
        item: shell
        onPressed: if (shell.appearanceMayFlip) { appearanceSnap.scheduleUpdate(); shell.snapshotAt = presses.pressCount }
    }
    property int snapshotAt: -1
    function crossFadeAppearance(): bool {
        // The snapshot is rendered in the first frame after the press; a flip before
        // that frame (press and release in one event batch) has no old frame to show.
        if (snapshotAt !== presses.pressCount || presses.sinceLastPress > appearanceSnapshotMaxAge
                || !presses.syncedSincePress())
            return false
        snapshotAt = -1
        appearanceFade.fading = true
        appearanceFadeAnim.begin()
        return true
    }
    Connections {
        target: ShellState
        function onDarkModeChanged() { shell.crossFadeAppearance() }
    }
    // Idle it is clipped to nothing (no cost) but stays in the scene, so the snapshot
    // texture is rendered whenever scheduleUpdate() asks for it.
    Item {
        id: appearanceFade
        objectName: "appearanceFade"
        property bool fading: false
        z: 108
        width: fading ? shell.width : 0
        height: fading ? shell.height : 0
        clip: true
        enabled: false
        ShaderEffectSource {
            id: appearanceSnap
            objectName: "appearanceSnapshot"
            width: shell.width
            height: shell.height
            sourceItem: shell
            recursive: true   // the snapshot is part of what it captures (clipped away while idle)
            live: false
        }
        // The fade advances per drawn frame, by at most two 60 Hz frames' worth. The first
        // frame after a flip redraws the whole shell in the new look; on a slow device (or a
        // test host under emulation) that one frame can take longer than the whole fade, and
        // a fade timed by the clock was over before a single faded frame reached the screen
        // (shell.tst_shell under QEMU). On the phone frames are shorter than the cap, so the
        // fade keeps its duration. Eased like Motion.easeOut (out cubic).
        FrameAnimation {
            id: appearanceFadeAnim
            objectName: "appearanceFadeAnim"
            readonly property real maxStepMs: 1000 / 30
            property real progressMs: 0
            function begin(): void {
                progressMs = 0
                appearanceSnap.opacity = 1
                restart()
            }
            onTriggered: {
                progressMs += Math.min(frameTime * 1000, maxStepMs)
                const t = Math.min(1, progressMs / shell.appearanceFadeMs)
                appearanceSnap.opacity = Math.pow(1 - t, 3)
                if (t >= 1) {
                    stop()
                    appearanceFade.fading = false
                }
            }
        }
    }

    ShellSlot { name: "touches"; z: 110; sourceComponent: Component { TouchVisualizer {} } }
    ShellSlot { name: "perf"; z: 115; active: LiveSettings.perfOverlay; sourceComponent: Component { PerfOverlay {} } }

    // ------------------------------------------------ status bar backdrop (3.4)
    // Mean luminance of everything drawn under the status bar band, composited
    // bottom to top: on the home and lock screens the top of the wallpaper (with the
    // lock screen's scrim and any dim), over panels their material.
    BackdropSampler {
        id: barSampler
        objectName: "barSampler"
        region: Qt.rect(0, 0, shell.width, Theme.statusBarHeight)
        sources: [underlay, searchSlot.item, switcherSlot.item, lockSlot.item, ncSlot.item,
                  callSlot.visible ? callSlot.item : null]
        settleDelay: Motion.verySlow + Motion.normal
        // What is under the bar for this combination of states; a state seen before is not
        // read back from the GPU again (see BackdropSampler.stateKey). Wallpaper and
        // appearance changes forget the memory (below).
        // Components: lock, app in front (and which window), Notification/Control Center,
        // Search, switcher, folder, App Library, edit mode, home page index (-1 Today with its
        // widgets), appearance, screen on, call. Memory is also short-lived (memoryMs) and
        // wallpaper/appearance changes invalidate it.
        stateKey: String(ShellState.homePage) + ":" + (ShellState.appVisible ? AppWindowModel.activeWindowId : -1) + ":"
                  + [ShellState.locked, ShellState.appVisible, ShellState.ncOpen, ShellState.ccOpen,
                   ShellState.searchOpen, ShellState.switcherOpen, ShellState.folderOpen,
                   ShellState.appLibraryOpen, ShellState.editMode, ShellState.darkMode, ShellState.screenOn,
                   ShellState.callActive].map(b => b ? "1" : "0").join("")
    }
    // Dark content above 0.62, light again below 0.48 (spec 3.4): a wallpaper
    // whose top sits near the threshold never flickers between the two.
    readonly property real barLightAbove: 0.62
    readonly property real barDarkBelow: 0.48
    property bool sampledLight: false
    function updateBarLight(): void {
        const l = barSampler.luminance
        if (l > barLightAbove)
            sampledLight = true
        else if (l < barDarkBelow)
            sampledLight = false
    }
    // An app window at rest is the only thing under the bar: apps draw under it (edge to edge)
    // or behind it (the strip in their top colour), and their content changes without any shell
    // event, so the bar takes the window's style (AppWindowModel.activeBarStyle: what a Kit app
    // reports, else its appearance; the sampled top colour of other clients) instead of a sample.
    readonly property bool appUnderBar: appSlot.item !== null && appSlot.item.appAtRest === true
        && AppWindowModel.activeBarStyle !== "" && !ShellState.locked && !ShellState.ncOpen
        && !ShellState.ccOpen && !ShellState.searchOpen && !ShellState.switcherOpen
        && !(callSlot.visible && callSlot.item !== null && callSlot.item.visible)
    readonly property bool barLight: appUnderBar ? AppWindowModel.activeBarStyle === "dark" : sampledLight
    Connections {
        target: barSampler
        function onLuminanceChanged() { shell.updateBarLight() }
    }
    // Resample when what sits behind the bar may have changed. Bursts coalesce;
    // a second sample lands after the transition springs settle.
    Connections {
        target: ShellState
        function onLockedChanged() { barSampler.request() }
        function onAppVisibleChanged() { barSampler.request() }
        function onNcOpenChanged() { barSampler.request() }
        function onSearchOpenChanged() { barSampler.request() }
        function onSwitcherOpenChanged() { barSampler.request() }
        function onDarkModeChanged() { barSampler.invalidate(); barSampler.request() }
        function onFolderOpenChanged() { barSampler.request() }
        function onAppLibraryOpenChanged() { barSampler.request() }
        function onScreenOnChanged() { if (ShellState.screenOn) barSampler.request() }
        function onCallActiveChanged() { barSampler.request() }
        function onHomePageChanged() { barSampler.request() }
        function onEditModeChanged() { barSampler.request() }
        function onCcOpenChanged() { barSampler.request() }
    }
    Connections {
        target: AppWindowModel
        function onActiveChanged() { barSampler.request() }
    }
    Connections {
        target: WallpaperStore
        function onHomeIdChanged() { barSampler.invalidate(); barSampler.request() }
        function onLockIdChanged() { barSampler.invalidate(); barSampler.request() }
    }

    // ------------------------------------------------ status bar tap (3.8)
    // "Scroll to top" for the topmost shell surface with a list: Notification
    // Center, then search results. Apps get nothing (no Wayland protocol for it).
    function scrollTarget(): var {
        if (ShellState.ccOpen)
            return null
        if (ShellState.ncOpen)
            return findList(ncSlot.item, "notificationList")
        if (ShellState.searchOpen)
            return findList(searchSlot.item, "searchResults")
        return null
    }
    function findList(item: var, name: var): var {
        if (!item)
            return null
        if (item.objectName === name && item.contentY !== undefined)
            return item
        const kids = item.children
        for (let i = 0; i < kids.length; ++i) {
            const hit = findList(kids[i], name)
            if (hit)
                return hit
        }
        return null
    }
    // First visual descendant of `item` (or item itself) with that objectName.
    function findNamed(item: var, name: var): var {
        return item ? ItemSearch.findFirst(item, name) : null
    }
    property var scrollingList: null
    // Returns the list it scrolls (null when nothing on top offers it).
    function scrollToTop(): var {
        const list = scrollTarget()
        if (!list)
            return null
        const top = list.originY - list.topMargin
        if (Math.abs(list.contentY - top) < 0.5)
            return list
        list.cancelFlick()
        scrollingList = list
        scrollSpring.snapTo(list.contentY)
        scrollSpring.animateTo(top)
        return list
    }
    SpringValue {
        id: scrollSpring
        preset: Motion.smooth
        onValueChanged: if (shell.scrollingList) shell.scrollingList.contentY = value
        onRunningChanged: if (!running) shell.scrollingList = null
    }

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
    function syncIdleInhibits(): void {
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
    // Texts that arrive while Messages is not running still notify; a tap opens the thread.
    SmsNotifier {
        id: smsNotifier
        objectName: "smsNotifier"
    }
    // Apps ask the shell to start/raise another app, optionally with a URI or file
    // (org.tessera.Shell /org/tessera/Launcher on the session bus, compositor only).
    ShellLauncher {
        id: launcher
        objectName: "shellLauncher"
        exported: Session.compositor
    }
    // Kit apps ask for their safe-area insets and report their status bar style
    // (org.tessera.Shell /org/tessera/Shell1, compositor only).
    AppBus {
        id: appBus
        objectName: "appBus"
        exported: Session.compositor
    }
    // Alarms, reminders and calendar alerts apps schedule for while they are closed
    // (org.tessera.Alerts on the session bus, compositor only; in memory in mock mode).
    AlertScheduler {
        id: alertScheduler
        objectName: "alertScheduler"
        exported: Session.compositor
    }
    // Incoming call lights the screen too.
    Connections {
        target: Telephony
        function onIncomingCall() { ShellState.requestWake("call") }
    }

    Binding { target: Backdrops; property: "underlay"; value: underlay }
    Binding { target: Backdrops; property: "wallpaper"; value: wallpaperSlot.item }
    Component.onCompleted: {
        for (const s of lazySlots) {
            if (!deferSlots || s.bootCritical)
                s.loadNow()
        }
        Registry.registerObject("shell", shell)
        Registry.registerObject("wallpaperClip", wallpaperClip)
        // org.tessera.Auth1 (biometrics 3.3) for Settings; a no-op in mock mode or outside the compositor.
        AuthService.start()
        syncIdleInhibits()
        Qt.callLater(holdHiddenClocks)
    }
}
