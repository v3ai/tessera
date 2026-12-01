// AppSwitcher - home indicator and the signature gestures:
//
//   swipe up from the bottom edge   the foreground app becomes a card that
//                                   follows the finger (scale + translate +
//                                   corner radius); a flick sends it into its
//                                   home screen icon, a pause turns the screen
//                                   into the card switcher
//   swipe sideways along the edge   quick switch to the previous/next app
//   switcher                        scroll cards, flick one up to close it,
//                                   tap one to zoom it open
//   launch / external home          the same card zooms from/to the icon
//
// Everything that moves is a SpringValue: grabbing the card (or the row)
// mid-flight just snaps the spring to where it is and goes on following the
// finger. While anything but "idle" happens, AppSwitcher owns the app pixels
// (SwitcherState.overlay) and AppWindowLayer stays out of the way.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "appSwitcher"

    // idle | drag | quick | switcher | opening | closing | resuming
    property string mode: "idle"
    readonly property bool busy: mode !== "idle"
    // The window currently drawn by the hero springs (-1 none).
    property int heroId: -1
    // Quick switch: +1 = dragging right (previous app comes in from the left).
    property int quickDir: 0
    property int quickNeighborId: -1
    // Frozen quick-switch stack (window ids, MRU order at the first quick
    // switch) and the position of the foreground app in it.
    property var quickStack: []
    property int quickIndex: 0
    // The finger rested long enough: cards are shown (switcher while dragging).
    property bool paused: false
    readonly property bool cardsShown: mode === "switcher" || paused || aCards.value > 0.01
    readonly property alias cards: cardModel
    readonly property int cardCount: cardModel.count
    property var slots: []
    property int liveCount: 0

    // ---- layout of the switcher row -----------------------------------------
    readonly property real cardScale: 0.62
    readonly property real cardGap: 20
    readonly property real restW: Theme.appArea.width
    // Cards overlap: older apps sit to the left (behind), newer ones to the right.
    readonly property real step: restW * cardScale * 0.78
    readonly property real cardCenterY: Theme.screenHeight * 0.5 + 6
    readonly property real scrollPos: scroll.value
    function layoutX(t) {
        const a = Math.abs(t)
        let off = a <= 1 ? a * step : step + (a - 1) * step * 0.55
        if (t < 0)
            off *= 1.3          // parallax: cards right of centre travel faster
        return width / 2 + (t < 0 ? off : -off)
    }
    function layoutY(t) { return cardCenterY + 6 * Math.min(Math.abs(t), 2) }
    function layoutS(t) { return cardScale * (1 - 0.04 * Math.min(Math.abs(t), 2)) }

    // ---- hero (the card under the finger / zooming) --------------------------
    readonly property real heroCx: sCx.value
    readonly property real heroCy: sCy.value
    readonly property real heroS: sS.value
    readonly property real heroR: sR.value
    // Visible fraction: grows with scale away from the icon so the app "emerges".
    property real iconS0: 0.1
    readonly property real heroAlpha: sA.value * Motion.clamp((sS.value - iconS0) / 0.17, 0, 1)
    readonly property real neighborCx: sCx.value - quickDir * (restW + cardGap)
    readonly property real neighborS: 1.9 - sS.value
    readonly property real neighborR: sR.value
    readonly property real cardsAlpha: aCards.value
    // Icon shown over the card while it is close to icon size.
    property string heroIconId: ""
    property real heroIconSize: 0
    readonly property real heroIconAlpha: heroIconSize > 0 ? 1 - Motion.clamp((sS.value - iconS0) / 0.2, 0, 1) : 0

    // Test hooks
    readonly property real veilValue: veil.value
    readonly property bool heroMoving: sCx.running || sCy.running || sS.running || sR.running || sA.running || sSplash.running

    SpringValue { id: sCx; preset: Motion.appLaunch; epsilon: 0.05; onSettled: root.checkSettled() }
    SpringValue { id: sCy; preset: Motion.appLaunch; epsilon: 0.05; onSettled: root.checkSettled() }
    SpringValue { id: sS; preset: Motion.appLaunch; epsilon: 0.0004; onSettled: root.checkSettled() }
    SpringValue { id: sR; preset: Motion.appLaunch; epsilon: 0.05; onSettled: root.checkSettled() }
    SpringValue { id: sA; preset: Motion.smooth; epsilon: 0.002; value: 1; onSettled: root.checkSettled() }
    SpringValue { id: sSplash; preset: Motion.smooth; epsilon: 0.002; value: 1; onSettled: root.checkSettled() }
    SpringValue { id: veil; preset: Motion.smooth; epsilon: 0.002 }
    SpringValue { id: aCards; preset: Motion.snappy; epsilon: 0.002 }
    SpringValue { id: scroll; preset: Motion.snappy; epsilon: 0.05 }

    // What to do once every hero spring came to rest.
    property string settleAction: ""      // "" | "idle" | "switcher" | "quick"
    property bool quickCommit: false

    // ------------------------------------------------------------------ cards
    ListModel { id: cardModel }

    function rootIds() {
        const ids = []
        for (let i = 0; i < AppWindowModel.count; ++i) {
            const w = AppWindowModel.get(i)
            if (w.parentWindowId < 0)
                ids.push(w.windowId)
        }
        return ids
    }
    function indexOfCard(id) {
        for (let i = 0; i < cardModel.count; ++i)
            if (cardModel.get(i).windowId === id)
                return i
        return -1
    }
    // Keep the card list equal to the app windows. While something is animating
    // the order is frozen (only additions at the end / removals) so cards do not
    // jump under a finger.
    function syncCards() {
        let ids = rootIds()
        if (quickStack.length > 0)
            ids = quickStack.filter(id => ids.indexOf(id) >= 0).concat(ids.filter(id => quickStack.indexOf(id) < 0))
        for (let i = cardModel.count - 1; i >= 0; --i)
            if (ids.indexOf(cardModel.get(i).windowId) < 0)
                cardModel.remove(i)
        for (let i = 0; i < ids.length; ++i) {
            const j = indexOfCard(ids[i])
            if (j < 0)
                cardModel.insert(busy ? cardModel.count : Math.min(i, cardModel.count), { windowId: ids[i], dismissed: false })
            else if (!busy && j !== i)
                cardModel.move(j, i, 1)
        }
        relayout()
        if (heroId >= 0 && indexOfCard(heroId) < 0)
            abortToIdle()
        // Every window went away without a card flick (crash, OOM kill,
        // closeAll): nothing left to show, so leave the switcher.
        if (mode === "switcher" && liveCount === 0 && cardModel.count === 0)
            Qt.callLater(function () { if (root.mode === "switcher" && root.liveCount === 0) root.zoomHome(-1, true) })
    }
    function relayout() {
        const s = []
        let n = 0
        for (let i = 0; i < cardModel.count; ++i) {
            s.push(n)
            if (!cardModel.get(i).dismissed)
                ++n
        }
        slots = s
        liveCount = n
        const max = scrollMax()
        if (scroll.value > max + 0.5 && !panning)
            animate(scroll, max, scroll.velocity)
    }
    function scrollMax() { return Math.max(0, (liveCount - 1) * step) }

    Connections {
        target: AppWindowModel
        function onCountChanged() { Qt.callLater(root.syncCards) }
        function onActiveChanged() { root.onActiveWindowChanged() }
        function onWindowRemoved() { Qt.callLater(root.syncCards) }
    }

    // ------------------------------------------------------------ quick stack
    function dropStack() {
        stackTimer.stop()
        if (quickStack.length > 0) {
            quickStack = []
            quickIndex = 0
            if (!busy)
                Qt.callLater(syncCards)
        }
    }
    // Build (or keep) the stack so that it matches the open apps and the
    // foreground app sits at quickIndex.
    function ensureStack() {
        const act = AppWindowModel.activeWindowId
        const ids = rootIds()
        const ok = quickStack.length === ids.length && quickStack.every(id => ids.indexOf(id) >= 0)
                   && quickStack[quickIndex] === act
        if (ok)
            return
        const order = []
        for (let i = 0; i < cardModel.count; ++i)
            if (ids.indexOf(cardModel.get(i).windowId) >= 0)
                order.push(cardModel.get(i).windowId)
        quickStack = order
        quickIndex = Math.max(0, order.indexOf(act))
    }
    Timer { id: stackTimer; interval: 3000; onTriggered: root.dropStack() }

    // ----------------------------------------------------------- geometry utils
    function restOf(id) {
        const w = AppWindowModel.window(id)
        const fs = !!w.fullscreen
        const W = fs ? Theme.screenWidth : Theme.appArea.width
        const H = fs ? Theme.screenHeight : Theme.appArea.height
        return { cx: (fs ? 0 : Theme.appArea.x) + W / 2, cy: (fs ? 0 : Theme.appArea.y) + H / 2, w: W, h: H, appId: w.appId || "" }
    }
    function iconRectFor(appId) {
        const home = Registry.object("homescreen")
        if (!home || !home.iconRect || !appId)
            return Qt.rect(0, 0, 0, 0)
        const r = home.iconRect(appId)
        if (!r || r.width <= 0)
            return Qt.rect(0, 0, 0, 0)
        const p = root.mapFromItem(null, r.x, r.y)
        return Qt.rect(p.x, p.y, r.width, r.height)
    }
    // Where the app card lives at "icon size": {cx, cy, s, r, icon}.
    function iconTarget(id) {
        const rest = restOf(id)
        const ir = iconRectFor(rest.appId)
        if (ir.width > 0)
            return { cx: ir.x + ir.width / 2, cy: ir.y + ir.height / 2, s: ir.width / rest.w,
                     r: Theme.radius.icon(ir.width), icon: ir.width, appId: rest.appId }
        return { cx: rest.cx, cy: rest.cy, s: 0.3, r: Theme.radius.card, icon: 0, appId: "" }
    }
    function slotOfHero() {
        return { cx: layoutX(0), cy: layoutY(0), s: layoutS(0), r: Theme.radius.card }
    }
    function heroNow() { return { cx: sCx.value, cy: sCy.value, s: sS.value, r: sR.value } }
    function snapHero(h) {
        sCx.snapTo(h.cx); sCy.snapTo(h.cy); sS.snapTo(h.s); sR.snapTo(h.r)
    }
    function stopHero() {
        for (const sv of [sCx, sCy, sS, sR, sA])
            sv.snapTo(sv.value)
    }
    function setHeroPreset(p) {
        for (const sv of [sCx, sCy, sS, sR])
            sv.preset = p
    }
    function animate(sv, target, vel) {
        if (Motion.reduced)
            sv.snapTo(target)
        else
            sv.animateTo(target, vel === undefined ? 0 : vel)
    }
    function flyHero(t, preset, v) {
        const vel = v || {}
        setHeroPreset(preset)
        animate(sCx, t.cx, vel.cx || 0)
        animate(sCy, t.cy, vel.cy || 0)
        animate(sS, t.s, vel.s || 0)
        animate(sR, t.r, vel.r || 0)
        Qt.callLater(checkSettled)
    }
    function checkSettled() {
        if (heroMoving || settleAction === "")
            return
        const a = settleAction
        settleAction = ""
        if (a === "idle")
            finishIdle()
        else if (a === "quick")
            finishQuick()
        else if (a === "switcher" && mode === "switcher") {
            // Hand the card over to the row (same place, so no jump).
            heroId = -1
        }
    }

    // ---------------------------------------------------------- mode switching
    property bool _selfWrite: false
    function setSwitcherOpen(v) {
        _selfWrite = true
        ShellState.switcherOpen = v
        _selfWrite = false
    }
    function begin(id) {
        heroId = id
        heroIconId = ""
        heroIconSize = 0
        iconS0 = 0.1
        sA.snapTo(1)
    }
    function finishIdle() {
        stopHero()
        heroId = -1
        mode = "idle"
        paused = false
        splashAppId = ""
        sSplash.snapTo(1)
        quickNeighborId = -1
        quickDir = 0
        settleAction = ""
        gKind = ""
        heroIconSize = 0
        veil.snapTo(0)
        aCards.snapTo(0)
        scroll.snapTo(0)
        sA.snapTo(1)
        if (ShellState.switcherOpen)
            setSwitcherOpen(false)
        ShellState.switcherProgress = 0
        for (let i = 0; i < cardModel.count; ++i)
            cardModel.setProperty(i, "dismissed", false)
        for (let i = 0; i < repeater.count; ++i) {
            const c = repeater.itemAt(i)
            if (c) { c.closing = false; c.dy.snapTo(0) }
        }
        relayout()
        Qt.callLater(syncCards)
    }
    function abortToIdle() { finishIdle() }

    // Lock / screen events: drop everything at once.
    Connections {
        target: ShellState
        function onLockedChanged() { if (ShellState.locked && root.busy) root.finishIdle() }
        function onSwitcherOpenChanged() {
            if (root._selfWrite)
                return
            if (ShellState.switcherOpen && root.mode === "idle")
                root.openNow()
            else if (!ShellState.switcherOpen && root.mode === "switcher")
                root.leaveExternal()
        }
        function onReduceMotionChanged() { if (ShellState.reduceMotion) root.settleInstantly() }
    }
    function settleInstantly() {
        for (const sv of [sCx, sCy, sS, sR, sA, veil, aCards, scroll]) {
            sv.snapTo(sv.target)
        }
        checkSettled()
    }

    // Switcher requested from outside (ShellState.switcherOpen = true).
    function openNow() {
        syncCards()
        if (liveCount === 0 || ShellState.locked) {
            setSwitcherOpen(false)
            return
        }
        dropStack()
        const act = AppWindowModel.activeWindowId
        if (act >= 0 && indexOfCard(act) >= 0 && !Motion.reduced) {
            // An app is in front: its window becomes the first card.
            begin(act)
            const rest = restOf(act)
            snapHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 })
            toSwitcher({})
            return
        }
        heroId = -1
        scroll.snapTo(0)
        veil.snapTo(1)
        aCards.snapTo(1)
        mode = "switcher"
    }
    // Switcher closed from outside: goHome()/dismissOverlays() ran already.
    function leaveExternal() {
        if (AppWindowModel.activeWindowId >= 0) {
            // Still an app: just fall back into it.
            const id = AppWindowModel.activeWindowId
            zoomOpen(id)
        } else {
            zoomHome(cardModel.count > 0 ? cardModel.get(0).windowId : -1, false)
        }
    }

    // Layout geometry of a card in the row, as hero values.
    function rowGeometry(id) {
        const i = indexOfCard(id)
        const vis = i >= 0 && slots[i] !== undefined ? slots[i] : 0
        const t = vis - scroll.value / step
        return { cx: layoutX(t), cy: layoutY(t), s: layoutS(t), r: Theme.radius.card }
    }

    // Zoom card `id` (from its place in the row) to full screen and activate it.
    function zoomOpen(id) {
        if (id < 0 || indexOfCard(id) < 0) {
            finishIdle()
            return
        }
        const start = heroId === id ? heroNow() : rowGeometry(id)
        begin(id)
        iconS0 = -1
        mode = "opening"
        paused = false
        snapHero(start)
        if (ShellState.switcherOpen)
            setSwitcherOpen(false)
        if (AppWindowModel.activeWindowId !== id)
            AppWindowModel.activate(id)
        const rest = restOf(id)
        flyHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 }, Motion.appLaunch)
        animate(veil, 0)
        animate(aCards, 0)
        settleAction = "idle"
        Qt.callLater(checkSettled)
    }
    // Shrink card `id` into its icon (or a centred fade) and go home.
    function zoomHome(id, callGoHome, vel) {
        if (callGoHome !== false) {
            _selfWrite = true
            ShellState.goHome()
            _selfWrite = false
        }
        if (id < 0 || indexOfCard(id) < 0) {
            mode = "closing"
            heroId = -1
            animate(veil, 0)
            animate(aCards, 0)
            settleAction = "idle"
            Qt.callLater(checkSettled)
            return
        }
        const start = heroId === id ? heroNow() : rowGeometry(id)
        const tgt = iconTarget(id)
        const prevPaused = paused
        begin(id)
        heroIconId = tgt.appId
        heroIconSize = tgt.icon
        iconS0 = tgt.icon > 0 ? tgt.s : tgt.s - 0.02
        snapHero(start)
        mode = "closing"
        paused = prevPaused
        flyHero(tgt, Motion.appClose, vel)
        animate(veil, 0)
        animate(aCards, 0)
        settleAction = "idle"
        Qt.callLater(checkSettled)
    }
    // Back into the current app (cancelled drag).
    function resume(id, vel) {
        begin(id)
        mode = "resuming"
        paused = false
        const rest = restOf(id)
        flyHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 }, Motion.snappy, vel)
        animate(veil, 0)
        animate(aCards, 0)
        settleAction = "idle"
        ShellState.switcherProgress = 0
        Qt.callLater(checkSettled)
    }
    // Card row settles (finger lifted while paused, or a flick that is too slow for home).
    function toSwitcher(vel) {
        dropStack()
        mode = "switcher"
        paused = true
        scroll.snapTo(0)
        flyHero(Object.assign({}, slotOfHero()), Motion.snappy, vel)
        animate(veil, 1)
        animate(aCards, 1)
        settleAction = "switcher"
        setSwitcherOpen(true)
        ShellState.switcherProgress = 0
        Qt.callLater(checkSettled)
    }

    // --------------------------------------------------- launch / external home
    property int lastActiveId: -1
    function onActiveWindowChanged() {
        const prev = lastActiveId
        const cur = AppWindowModel.activeWindowId
        lastActiveId = cur
        if (ShellState.locked || Motion.reduced)
            return
        // A splash waiting for its window: attach the window that arrived.
        if (mode === "opening" && heroId === -2 && cur >= 0 && AppWindowModel.window(cur).appId === splashAppId) {
            syncCards()
            heroId = cur
            ShellState.launchingAppId = "" // launch resolved
            return
        }
        // Another app was activated while the previous zoom is still flying
        // (go home, tap an icon at once): drop the old zoom and launch.
        if ((mode === "closing" || mode === "opening" || mode === "resuming") && cur >= 0 && cur !== heroId)
            finishIdle()
        // Something above the open switcher (banner tap, a client raising
        // itself) activated another window: leave the switcher into it. A
        // change caused by closing the previous window is not external.
        if (mode === "switcher" && cur >= 0 && cur !== prev && AppWindowModel.rowOf(prev) >= 0) {
            syncCards()
            zoomOpen(cur)
            return
        }
        if (mode !== "idle")
            return
        dropStack()
        syncCards()
        if (cur >= 0 && prev < 0)
            startLaunch(cur)
        else if (cur < 0 && prev >= 0 && indexOfCard(prev) >= 0)
            zoomHome(prev, false)
        else if (cur >= 0 && prev >= 0 && cur !== prev)
            startCrossfade(cur)
    }
    function startLaunch(id) {
        const rest = restOf(id)
        const win = AppWindowModel.window(id)
        const o = ShellState.launchOrigin
        begin(id)
        mode = "opening"
        const fromLauncher = ShellState.launchingAppId === win.appId && o.width > 0
        if (ShellState.launchingAppId === win.appId)
            ShellState.launchingAppId = "" // consumed: later activations must not zoom from this icon
        if (fromLauncher) {
            const p = root.mapFromItem(null, o.x, o.y)
            const s0 = o.width / rest.w
            heroIconId = win.appId
            heroIconSize = o.width
            iconS0 = s0
            snapHero({ cx: p.x + o.width / 2, cy: p.y + o.height / 2, s: s0, r: Theme.radius.icon(o.width) })
        } else {
            iconS0 = 0.28
            snapHero({ cx: rest.cx, cy: rest.cy, s: 0.3, r: Theme.radius.card })
        }
        flyHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 }, Motion.appLaunch)
        settleAction = "idle"
        Qt.callLater(checkSettled)
    }
    function startCrossfade(id) {
        const rest = restOf(id)
        begin(id)
        mode = "opening"
        iconS0 = -1
        snapHero({ cx: rest.cx, cy: rest.cy, s: 0.94, r: Theme.radius.card })
        sA.snapTo(0)
        animate(sA, 1)
        flyHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 }, Motion.appLaunch)
        settleAction = "idle"
        Qt.callLater(checkSettled)
    }

    // --------------------------------------------------------------- splash
    // The icon was tapped but the app has no window yet: zoom a splash (window
    // colour + icon) right away; the window attaches to it when it appears.
    property string splashAppId: ""
    Connections {
        target: ShellState
        // launchSerial bumps on every launch request, even an identical one
        // (same icon again), which the value-change signals would miss.
        function onLaunchSerialChanged() { Qt.callLater(root.maybeSplash) }
    }
    function maybeSplash() {
        const appId = ShellState.launchingAppId
        const o = ShellState.launchOrigin
        if (appId === "" || !(o.width > 0) || ShellState.locked || Motion.reduced)
            return
        if (mode !== "idle" && mode !== "closing")
            return
        if (mode === "idle" && AppWindowModel.window(AppWindowModel.activeWindowId).appId === appId)
            return
        if (mode === "closing")
            finishIdle()
        // The window may have appeared in between (mock apps map at once).
        if (AppWindowModel.activeWindowId >= 0 && AppWindowModel.window(AppWindowModel.activeWindowId).appId === appId)
            return
        startSplash(appId, o)
    }
    function startSplash(appId, o) {
        const rest = { cx: Theme.appArea.x + Theme.appArea.width / 2, cy: Theme.appArea.y + Theme.appArea.height / 2, w: Theme.appArea.width }
        const p = root.mapFromItem(null, o.x, o.y)
        const s0 = o.width / rest.w
        begin(-2)
        splashAppId = appId
        sSplash.snapTo(1)
        mode = "opening"
        heroIconId = appId
        heroIconSize = o.width
        iconS0 = s0
        splashIcon = { cx: p.x + o.width / 2, cy: p.y + o.height / 2, s: s0, r: Theme.radius.icon(o.width) }
        snapHero(splashIcon)
        flyHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 }, Motion.appLaunch)
        settleAction = ""
        splashTimeout.restart()
    }
    property var splashIcon: ({ cx: 0, cy: 0, s: 0.2, r: 12 })
    // The window is mapped: fade the splash out (mock windows are ready at once).
    Timer {
        id: splashReady
        interval: 40
        repeat: true
        running: root.splashAppId !== "" && root.heroId >= 0 && root.settleAction === ""
        onTriggered: {
            const c = root.cardOfWindow(root.heroId)
            if (!c || !c.ready)
                return
            splashTimeout.stop()
            root.animate(sSplash, 0)
            root.settleAction = "idle"
            Qt.callLater(root.checkSettled)
        }
    }
    property int splashTimeoutMs: 5000
    property bool neverMapForTest: false   // tests: treat every window as unmapped
    // An app that never maps: shrink back into its icon.
    Timer {
        id: splashTimeout
        interval: root.splashTimeoutMs
        onTriggered: root.cancelSplash()
    }
    // Shrink the splash back into its icon: timeout, failed launch or a home
    // swipe while no window came (heroId -2), and on timeout also a window that
    // attached but never put a buffer on screen (sent home, same outcome).
    function cancelSplash() {
        if (splashAppId === "" || mode !== "opening")
            return false
        if (heroId >= 0) {
            const c = cardOfWindow(heroId)
            if (!c || c.ready)
                return false
            AppWindowModel.minimize(heroId)
        } else if (heroId !== -2) {
            return false
        }
        splashTimeout.stop()
        if (ShellState.launchingAppId === splashAppId)
            ShellState.launchingAppId = "" // launch resolved: failed, timed out or cancelled
        setHeroPreset(Motion.appClose)
        flyHero(splashIcon, Motion.appClose)
        animate(sSplash, 1)
        settleAction = "idle"
        Qt.callLater(checkSettled)
        return true
    }
    Connections {
        target: AppModel
        function onLaunchFailed(appId, reason) {
            if (root.splashAppId === appId)
                root.cancelSplash()
        }
    }
    function cardOfWindow(id) {
        const i = indexOfCard(id)
        return i >= 0 ? repeater.itemAt(i) : null
    }

    // ------------------------------------------------------------ the stage
    Item {
        id: stage
        objectName: "switcherStage"
        anchors.fill: parent
        visible: SwitcherState.overlay

        Material {
            objectName: "switcherVeil"
            anchors.fill: parent
            kind: "overlay"
            strength: veil.value
            visible: veil.value > 0.01
        }

        // ---- row interaction (scroll, flick to close, tap) ----
        property point trPos: Qt.point(0, 0)
        property real trT: 0
        property real trVx: 0
        property real trVy: 0
        function trackReset(p) { trPos = p; trT = Date.now(); trVx = 0; trVy = 0 }
        function trackAdd(p) {
            const now = Date.now()
            const dt = (now - trT) / 1000
            if (dt < 0.002)
                return
            const keep = dt > 0.1 ? 0 : 0.4
            trVx = (1 - keep) * (p.x - trPos.x) / dt + keep * trVx
            trVy = (1 - keep) * (p.y - trPos.y) / dt + keep * trVy
            trPos = p
            trT = now
        }
        function trackRelease() {
            if (Date.now() - trT > 80) { trVx = 0; trVy = 0 }
        }

        DragHandler {
            id: pan
            objectName: "switcherPan"
            target: null
            enabled: root.mode === "switcher"
            dragThreshold: 5
            // The row pan is exclusive: without this, handlers/items of the
            // home screen under the stage (different type) steal the grab
            // right after activation and the drag dies mid-gesture.
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property string axis: ""
            property var grabbed: null
            property real scroll0: 0
            property real dy0: 0
            function delta() {
                const s = centroid.scenePosition
                const p = centroid.scenePressPosition
                return Qt.point(s.x - p.x, s.y - p.y)
            }
            onActiveChanged: {
                if (active) {
                    const d = delta()
                    stage.trackReset(root.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y))
                    root.panning = true
                    if (Math.abs(d.x) >= Math.abs(d.y)) {
                        axis = "x"
                        scroll0 = scroll.value
                        scroll.snapTo(scroll0)
                    } else {
                        const pp = root.mapFromItem(null, centroid.scenePressPosition.x, centroid.scenePressPosition.y)
                        grabbed = root.cardAt(pp)
                        axis = grabbed ? "y" : ""
                        if (grabbed) {
                            dy0 = grabbed.dy.value
                            grabbed.dy.snapTo(dy0)
                            grabbed.closing = false
                        }
                    }
                } else {
                    stage.trackRelease()
                    if (axis === "x")
                        root.panEnd(stage.trVx)
                    else if (axis === "y" && grabbed)
                        root.cardDragEnd(grabbed, stage.trVy)
                    axis = ""
                    grabbed = null
                    root.panning = false
                }
            }
            onCentroidChanged: {
                if (!active)
                    return
                const d = delta()
                stage.trackAdd(root.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y))
                if (axis === "x")
                    root.panMove(scroll0 + d.x)
                else if (axis === "y" && grabbed)
                    root.cardDragMove(grabbed, dy0 + d.y)
            }
        }

        // Swallows touches so nothing underneath (home screen icons, pages)
        // reacts while the switcher is up; also does the tap.
        MouseArea {
            id: tap
            objectName: "switcherTap"
            anchors.fill: parent
            enabled: root.mode === "switcher"
            property bool swallowTap: false
            // A touch that lands on a moving row only stops it.
            onPressed: {
                swallowTap = root.stopMotion()
            }
            onCanceled: swallowTap = false
            onClicked: (mouse) => {
                if (swallowTap) {
                    swallowTap = false
                    return
                }
                const c = root.cardAt(Qt.point(mouse.x, mouse.y))
                if (c)
                    root.zoomOpen(c.windowId)
                else
                    root.zoomHome(root.frontCardId(), true)
            }
        }

        Item {
            id: cardLayer
            anchors.fill: parent
            Repeater {
                id: repeater
                model: cardModel
                delegate: SwitcherCard { sw: root }
            }
        }

        // Splash card (window colour + icon) while the app has no pixels yet.
        Item {
            id: splash
            objectName: "splash"
            readonly property real localRadius: root.heroR / Math.max(root.heroS, 0.05)
            visible: root.splashAppId !== "" && root.mode !== "idle" && opacity > 0.01
            opacity: root.heroAlpha * sSplash.value
            width: Theme.appArea.width
            height: Theme.appArea.height
            x: root.heroCx - width / 2
            y: root.heroCy - height / 2
            scale: root.heroS
            z: 45
            Rectangle {
                anchors.fill: parent
                radius: splash.localRadius
                color: Theme.background
            }
            AppIcon {
                anchors.centerIn: parent
                appId: root.splashAppId
                size: 88
            }
        }

        // The icon the card grows out of / shrinks into.
        AppIcon {
            id: heroIcon
            objectName: "heroIcon"
            visible: opacity > 0.01 && root.heroId !== -1
            opacity: root.heroIconAlpha
            appId: root.heroIconId
            size: root.heroIconSize > 0 ? root.heroIconSize : Theme.iconSize.app
            x: root.heroCx - width / 2
            y: root.heroCy - height / 2
            z: 60
        }
    }

    property bool panning: false
    // Freeze the row and any card in flight where they are; true if something moved.
    function stopMotion() {
        let moving = false
        if (scroll.running) {
            scroll.snapTo(scroll.value)
            moving = true
        }
        for (let i = 0; i < repeater.count; ++i) {
            const c = repeater.itemAt(i)
            if (c && c.dy.running) {
                c.dy.snapTo(c.dy.value)
                moving = true
            }
        }
        return moving
    }
    // Test hook: the delegate of card `i` (model order = MRU order at open).
    function cardItem(i) { return repeater.itemAt(i) }
    function frontCardId() {
        // The card nearest the middle of the row.
        let best = -1, bd = 1e9
        for (let i = 0; i < cardModel.count; ++i) {
            if (cardModel.get(i).dismissed)
                continue
            const d = Math.abs((slots[i] !== undefined ? slots[i] : i) - scroll.value / step)
            if (d < bd) { bd = d; best = cardModel.get(i).windowId }
        }
        return best
    }
    function cardAt(p) {
        let best = null, bd = 1e9
        for (let i = 0; i < repeater.count; ++i) {
            const c = repeater.itemAt(i)
            if (!c || !c.visible || c.dismissed)
                continue
            if (Math.abs(p.x - c.cx) <= c.cardW * c.s / 2 && Math.abs(p.y - c.cy) <= c.cardH * c.s / 2 && c.absT < bd) {
                bd = c.absT
                best = c
            }
        }
        return best
    }
    // Row scrolling
    function panMove(v) {
        const max = scrollMax()
        let x = v
        if (v < 0)
            x = Motion.rubberBand(v, root.width)
        else if (v > max)
            x = max + Motion.rubberBand(v - max, root.width)
        scroll.snapTo(x)
        if (heroId >= 0)
            aimHero()
    }
    function panEnd(vx) {
        const max = scrollMax()
        const idx = Motion.clamp(Math.round(Motion.project(scroll.value, vx) / step), 0, Math.max(0, liveCount - 1))
        animate(scroll, Math.min(max, idx * step), vx)
    }
    // Keep a still-settling hero on its slot while the row scrolls.
    onScrollPosChanged: if (heroId >= 0 && mode === "switcher") aimHero()
    function aimHero() {
        const g = rowGeometry(heroId)
        sCx.animateTo(g.cx, sCx.velocity)
        sCy.animateTo(g.cy, sCy.velocity)
        sS.animateTo(g.s, sS.velocity)
    }
    // Card dragged vertically (close)
    function cardDragMove(c, v) {
        c.dy.snapTo(v > 0 ? Motion.rubberBand(v, 300) : v)
    }
    function cardDragEnd(c, vy) {
        const h = c.cardH * c.s
        if (c.dy.value < -h * 0.4 || vy < -700) {
            closeCard(c, Math.min(vy, -900))
        } else {
            animate(c.dy, 0, vy)
        }
    }
    function closeCard(c, vy) {
        Haptics.impact(Haptics.Light)
        c.closing = true
        animate(c.dy, -(c.cy - c.dy.value + c.cardH * c.s / 2 + 24), vy)
    }
    // Called by a card once it is fully off the top of the screen.
    function cardGone(c) {
        c.closing = false
        const i = c.index
        cardModel.setProperty(i, "dismissed", true)
        relayout()
        const id = c.windowId
        AppWindowModel.close(id)
        if (AppWindowModel.rowOf(id) >= 0)
            scheduleUndismiss(id)
        if (liveCount === 0) {
            Qt.callLater(function () { if (root.mode === "switcher") root.zoomHome(-1, true) })
        } else if (heroId < 0) {
            animate(scroll, Math.min(scroll.value, scrollMax()), scroll.velocity)
        }
    }
    // A client that ignores close (unsaved-changes dialog): bring its card back.
    property int undismissMs: 3500
    function scheduleUndismiss(id) {
        undismissTimer.ids = undismissTimer.ids.concat([id])
        undismissTimer.restart()
    }
    Timer {
        id: undismissTimer
        property var ids: []
        interval: root.undismissMs
        running: ids.length > 0
        repeat: true
        onTriggered: {
            const keep = []
            for (const id of ids) {
                const i = root.indexOfCard(id)
                if (i < 0 || AppWindowModel.rowOf(id) < 0)
                    continue
                cardModel.setProperty(i, "dismissed", false)
                const c = repeater.itemAt(i)
                if (c) c.dy.animateTo(0, 0)
            }
            ids = keep
            root.relayout()
        }
    }

    // ------------------------------------------------------------ the gesture
    property string gKind: ""            // "" | undecided | home | quick | exit
    property real gStartDy: 0
    property var gOrigin: ({ cx: 0, cy: 0, s: 1, r: 0 })
    property real quickBase: 0
    property real pauseD: 0

    // Hero pose for a finger that moved `dd` up and `lat` sideways from the
    // gesture origin (the pose the card had when the finger came down).
    function sOf(dd) {
        const t = Motion.clamp(dd / 320, 0, 1)
        if (dd <= 320)
            return 1 - 0.38 * (1 - (1 - t) * (1 - t))
        return 0.62 - 0.27 * Motion.clamp((dd - 320) / 300, 0, 1)
    }
    function yOf(dd) { return 0.3 * dd + Math.max(0, dd - 260) * 0.8 }
    function poseAt(dd, lat) {
        const o = gOrigin
        const k = sOf(dd) / sOf(0)
        return { cx: o.cx + lat * 0.95, cy: o.cy - yOf(dd), s: o.s * k,
                 r: Motion.mix(o.r, Theme.radius.card, Motion.clamp(dd / 110, 0, 1)) }
    }
    function veilAt(dd) {
        return 0.55 * Motion.clamp((dd - 20) / 180, 0, 1) * (1 - Motion.clamp((dd - 330) / 200, 0, 1))
    }

    // dir > 0 (finger right): the next older app of the frozen stack; dir < 0: the newer one.
    function neighborFor(dir) {
        const i = quickIndex + (dir > 0 ? 1 : -1)
        return i >= 0 && i < quickStack.length && indexOfCard(quickStack[i]) >= 0 ? quickStack[i] : -1
    }

    function gestureStarted() {
        syncCards()
        const wasQuickSettling = mode === "quick"
        if (mode === "switcher") {
            dropStack()
            gKind = "exit"
            return
        }
        // Grabbed while a committed quick switch settles: the app sliding in is
        // the one under the finger now.
        if (mode === "quick" && quickNeighborId >= 0 && heroId >= 0) {
            const rest0 = restOf(heroId)
            if (Math.abs(neighborCx - rest0.cx) < Math.abs(sCx.value - rest0.cx)) {
                const nb = quickNeighborId
                const pose = { cx: neighborCx, cy: sCy.value, s: neighborS, r: neighborR }
                stopHero()
                quickIndex = Math.max(0, quickStack.indexOf(nb))
                quickNeighborId = -1
                quickDir = 0
                heroId = nb
                snapHero(pose)
                lastActiveId = nb
                AppWindowModel.activate(nb)
            }
        }
        // A swipe while the window-less splash waits for its app cancels it.
        if (mode === "opening" && heroId === -2 && cancelSplash()) {
            gKind = ""
            return
        }
        let id = heroId
        if (mode === "idle")
            id = AppWindowModel.activeWindowId
        else if (mode === "closing" && heroId >= 0)
            AppWindowModel.activate(heroId)
        if (id < 0 || indexOfCard(id) < 0) {
            gKind = ""
            return
        }
        pauseTimer.stop()
        stopHero()
        aCards.snapTo(aCards.value)
        veil.snapTo(veil.value)
        settleAction = ""
        if (mode === "idle") {
            ensureStack()
            begin(id)
            const rest = restOf(id)
            snapHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 })
            // iconS0 stays 0.1: fully visible for any drag pose
            gOrigin = heroNow()
        } else {
            // Grab mid-flight: continue from wherever the card is now.
            gOrigin = heroNow()
            iconS0 = 0.1
            heroIconSize = 0
        }
        quickCommit = false
        quickBase = wasQuickSettling ? sCx.value - restOf(id).cx : 0
        mode = "drag"
        paused = false
        gKind = "undecided"
        anchor = gesture.position
        gStartDy = 0
    }
    property point anchor: Qt.point(0, 0)

    function gestureMoved() {
        if (gKind === "") return
        const dd = gesture.distance
        const lat = gesture.lateral
        if (gKind === "exit")
            return
        if (gKind === "undecided") {
            if (Math.hypot(dd, lat) < 10)
                return
            const canQuick = AppWindowModel.activeWindowId >= 0 && heroId >= 0
            if (canQuick && Math.abs(lat) > 1.25 * Math.max(dd, 0) && Math.abs(lat) > 10 && dd < 50) {
                gKind = "quick"
                mode = "quick"
                veil.snapTo(veil.value)
                animate(veil, 1)
                heroIconSize = 0
            } else {
                gKind = "home"
                dropStack()
            }
        }
        if (gKind === "quick") {
            moveQuick(quickBase + lat)
            return
        }
        // home
        const d = Math.max(0, dd)
        if (paused) {
            if (d > pauseD + 90) {
                paused = false
                animate(aCards, 0)
                gOrigin = heroNow()
                gOrigin2 = { dd: d, lat: lat }
            } else {
                trackPaused(d, lat)
                return
            }
        }
        const base = gOrigin2 ? gOrigin2 : { dd: 0, lat: 0 }
        const p = poseAt(Math.max(0, d - base.dd), lat - base.lat)
        snapHero(p)
        veil.snapTo(veilAt(d))
        ShellState.switcherProgress = Motion.clamp(d / 160, 0, 1)
        if (Math.hypot(gesture.position.x - anchor.x, gesture.position.y - anchor.y) > 6) {
            anchor = gesture.position
            pauseTimer.restart()
        }
    }
    property var gOrigin2: null
    property real pauseLat: 0

    // After the pause the card keeps following the finger: it hovers around its
    // switcher slot, and drags back toward full size as the finger returns down.
    function trackPaused(d, lat) {
        const slot = slotOfHero()
        const up = d - pauseD
        const k = Motion.clamp(-up / 140, 0, 1)
        const cy = slot.cy - (up > 0 ? Motion.rubberBand(up, 260) : up * 0.9)
        sCx.animateTo(slot.cx + (lat - pauseLat) * 0.95, sCx.velocity)
        sCy.animateTo(cy, sCy.velocity)
        sS.animateTo(slot.s * (1 + 0.4 * k), sS.velocity)
        sR.animateTo(slot.r * (1 - 0.5 * k), sR.velocity)
        veil.snapTo(1 - k)
        aCards.snapTo(1 - k)
        ShellState.switcherProgress = 1 - k
    }

    function moveQuick(off) {
        const dir = off > 0 ? 1 : off < 0 ? -1 : quickDir
        const nb = neighborFor(dir)
        quickDir = dir
        quickNeighborId = nb
        const W = restW + cardGap
        const o = nb >= 0 ? off : Motion.rubberBand(off, restW, 0.45)
        const rest = restOf(heroId)
        const u = Motion.clamp(Math.abs(o) / W, 0, 1)
        snapHero({ cx: rest.cx + o, cy: rest.cy, s: 1 - 0.1 * u, r: Theme.radius.card * Motion.clamp(Math.abs(o) / 12, 0, 1) })
    }

    function gestureReleased(v) {
        pauseTimer.stop()
        const kind = gKind
        gKind = ""
        const base = gOrigin2 || { dd: 0, lat: 0 }
        gOrigin2 = null
        ShellState.switcherProgress = 0
        const id = heroId
        if (kind === "exit") {
            if (gesture.distance > 60 || v > 500)
                zoomHome(frontCardId(), true)
            return
        }
        if (kind === "" || id < 0) {
            if (mode === "drag") finishIdle()
            return
        }
        if (kind === "undecided") {
            resume(id, undefined)
            return
        }
        if (kind === "quick") {
            releaseQuick(id)
            return
        }
        // home gesture
        const dd = Math.max(0, gesture.distance)
        if (paused) {
            const pv = { cx: sCx.velocity, cy: sCy.velocity, s: sS.velocity }
            if (dd < pauseD - 60 || v < -250)
                resume(id, pv)               // dragged back down: land in the app
            else if (v > 900)
                zoomHome(id, true, pv)
            else
                toSwitcher(pv)
            return
        }
        const eps = 1
        const p0 = poseAt(dd - base.dd, gesture.lateral - base.lat)
        const p1 = poseAt(dd - base.dd + eps, gesture.lateral - base.lat)
        const vel = { cx: gesture.lateralVelocity * 0.95, cy: (p1.cy - p0.cy) * v, s: (p1.s - p0.s) * v, r: 0 }
        // Decide by velocity first: a moving finger goes home or back, only a
        // nearly still finger (without having paused yet) opens the switcher.
        if (v < -250)
            resume(id, vel)
        else if (v > 250 && dd > 40)
            zoomHome(id, true, vel)
        else if (Math.abs(v) <= 250 && dd >= 110)
            toSwitcher(vel)
        else
            resume(id, vel)
    }
    function releaseQuick(id) {
        const rest = restOf(id)
        const off = sCx.value - rest.cx
        const vlat = gesture.lateralVelocity
        const W = restW + cardGap
        const nb = quickNeighborId
        const proj = Motion.project(off, vlat)
        const dir = quickDir
        const commit = nb >= 0 && dir !== 0 && Math.sign(proj) === dir && off * dir > 0
                       && (Math.abs(proj) > W * 0.5) && (Math.abs(off) > 20 || Math.abs(vlat) > 400)
        quickCommit = commit
        if (commit) {
            Haptics.selection()
            flyHero({ cx: rest.cx + dir * W, cy: rest.cy, s: 0.9, r: Theme.radius.card }, Motion.snappy,
                    { cx: vlat })
        } else {
            flyHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 }, Motion.snappy, { cx: vlat })
        }
        settleAction = "quick"
        Qt.callLater(checkSettled)
    }
    function finishQuick() {
        const nb = quickNeighborId
        if (quickCommit && nb >= 0) {
            quickIndex = Math.max(0, quickStack.indexOf(nb))
            lastActiveId = nb
            AppWindowModel.activate(nb)
            stackTimer.restart()
        } else if (quickStack.length > 0) {
            stackTimer.restart()
        }
        quickCommit = false
        finishIdle()
    }

    Timer {
        id: pauseTimer
        interval: 150
        onTriggered: {
            if (root.gKind !== "home" || root.paused)
                return
            const dd = gesture.distance
            if (dd < 70)
                return
            root.paused = true
            root.pauseD = dd
            root.pauseLat = gesture.lateral
            Haptics.impact(Haptics.Light)
            scroll.snapTo(0)
            setHeroPreset(Motion.snappy)
            flyHero(slotOfHero(), Motion.snappy, { cx: sCx.velocity, cy: sCy.velocity, s: sS.velocity })
            animate(veil, 1)
            animate(aCards, 1)
            ShellState.switcherProgress = 1
        }
    }

    EdgeSwipeArea {
        id: gesture
        objectName: "homeGesture"
        name: "home"
        edge: EdgeSwipeArea.BottomEdge
        z: 10
        enabled: !ShellState.locked && ShellState.setupComplete
                 && (AppWindowModel.activeWindowId >= 0 || root.busy)
        travel: Theme.screenHeight * 0.45
        onStarted: root.gestureStarted()
        onMoved: root.gestureMoved()
        onReleased: (velocity) => root.gestureReleased(velocity)
        onCanceled: {
            pauseTimer.stop()
            const id = root.heroId
            root.gKind = ""
            if (id >= 0 && root.mode !== "switcher")
                root.resume(id, undefined)
        }
    }

    // ----------------------------------------------------------- home indicator
    Rectangle {
        id: homeIndicator
        objectName: "homeIndicator"
        readonly property bool inApp: ShellState.appVisible && root.mode === "idle"
        // Light pill over dark content / the wallpaper, dark pill over light apps.
        readonly property var fgWin: AppWindowModel.window(AppWindowModel.activeWindowId)
        readonly property bool lightContent: {
            if (root.mode !== "idle" || !ShellState.appVisible)
                return true
            const c = fgWin && fgWin.color ? Qt.color(fgWin.color) : null
            if (c)
                return c.hslLightness < 0.5
            return ShellState.darkMode
        }
        property bool awake: true
        visible: !ShellState.locked && !ShellState.appFullscreen && (ShellState.appVisible || root.busy)
        width: 134
        height: 5
        radius: 2.5
        color: lightContent ? Theme.onWallpaper : Qt.rgba(0, 0, 0, 0.82)
        opacity: root.gKind === "home" || root.gKind === "quick" ? 1 : (awake ? 1 : 0.42)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        Behavior on color { ColorAnimation { duration: Motion.normal } }
        Behavior on opacity { NumberAnimation { duration: Motion.verySlow } }

        // Dim after a few quiet seconds in an app; wake on any change.
        Timer {
            id: dimTimer
            interval: 3000
            onTriggered: homeIndicator.awake = false
        }
        function wake() {
            awake = true
            dimTimer.restart()
        }
        Connections {
            target: root
            function onModeChanged() { homeIndicator.wake() }
        }
        Connections {
            target: AppWindowModel
            function onActiveChanged() { homeIndicator.wake() }
        }
        Component.onCompleted: wake()
    }

    Component.onCompleted: {
        lastActiveId = AppWindowModel.activeWindowId
        syncCards()
        if (ShellState.switcherOpen)
            openNow()
    }

    Binding {
        target: SwitcherState
        property: "overlay"
        value: root.mode !== "idle"
    }

    // The app keeps keyboard focus until a gesture commits to leaving it.
    Binding {
        target: SwitcherState
        property: "inputDropped"
        value: root.mode === "switcher" || root.mode === "closing" || root.paused
    }
}
