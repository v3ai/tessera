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
    // Cards pre-allocate their offscreen layers (see SwitcherCard.warm) from the
    // first touch on the home-bar strip until the gesture ends, so the first
    // frames of the gesture only move textures instead of creating them.
    property bool touching: false
    readonly property bool warm: (touching && mode === "idle") || mode === "drag" || mode === "homedrag"
    readonly property alias cards: cardModel
    readonly property int cardCount: cardModel.count
    property var slots: []
    property int liveCount: 0

    // ---- layout of the switcher row (spec overlays 6.1) ------------------------
    // Cards are the windows at one scale. Relative position q of a card: 0 =
    // focus, q > 0 newer (to the right, on top), q < 0 older (to the left,
    // piling up behind). The scroll spring holds the focus index F times `step`
    // (so scrollPos / step is the focus index); card i (0 = newest) sits at
    // q = F - i.
    readonly property real cardScale: 0.66
    readonly property real cardGap: 20
    // Every app window rests in its screen frame (edge-to-edge apps, or the app area plus the
    // status bar strip the frame draws above it; AppWindowLayer), so cards and zooms use the
    // whole screen.
    readonly property real restW: Theme.screenWidth
    readonly property real restH: Theme.screenHeight
    readonly property real cardW: restW * cardScale
    readonly property real cardH: restH * cardScale
    readonly property real cardRadius: 26
    readonly property real focusX: 0.567 * width
    readonly property real cardCenterY: 0.49 * height
    readonly property real step: cardW * 0.76
    readonly property real scrollPos: scroll.value
    readonly property real focusIndex: scroll.value / step
    // f(q): card centre offset in card widths. Asymmetric: newer neighbour
    // +0.76, older -0.26, deeper cards -0.10 each; the knot at 0 is smoothed
    // over +-0.15 so scrolling has no velocity jump (exact at integer q).
    readonly property real knot: 0.15
    function fq(q: real): real {
        const e = knot
        if (q >= e)
            return 0.76 * q
        if (q >= -1 && q <= -e)
            return 0.26 * q
        if (q < -1)
            return -0.26 - 0.10 * (-q - 1)
        const c = 0.25 / (2 * e)
        const a = 0.25 * e - c * e * e
        const w = 1 - (q / e) * (q / e)
        return a + 0.51 * q + c * q * q - a * w * w
    }
    function fqSlope(q: real): real {
        const h = 0.002
        return (fq(q + h) - fq(q - h)) / (2 * h)
    }
    // Inverse of fq (monotonic): the q whose offset is `f` card widths.
    function fqInv(f: real): real {
        let lo = -40, hi = 40
        for (let i = 0; i < 40; ++i) {
            const m = (lo + hi) / 2
            if (fq(m) < f) lo = m; else hi = m
        }
        return (lo + hi) / 2
    }
    function layoutX(q: real): real { return focusX + cardW * fq(q) }
    function layoutY(q: real): real { return cardCenterY }
    function layoutS(q: real): real { return cardScale * (1 - 0.03 * Math.min(2, Math.max(0, -q))) }
    // Cards deeper than this are not drawn.
    readonly property real maxDepth: 3.2
    // The focus a freshly opened switcher shows: the previous app when opened
    // from an app (the current one peeks in at q = +1), else the newest.
    function initialFocus(fromApp: bool): real { return fromApp && liveCount > 1 ? 1 : 0 }

    // ---- hero (the card under the finger / zooming) --------------------------
    readonly property real heroCx: sCx.value
    readonly property real heroCy: sCy.value
    readonly property real heroS: sS.value
    readonly property real heroR: sR.value
    // Visible fraction: grows with scale away from the icon so the app "emerges".
    property real iconS0: 0.1
    readonly property real heroAlpha: sA.value * Motion.clamp((sS.value - iconS0) / 0.17, 0, 1)
    // The neighbour app beside the hero (quick switch, and while the sheet is dragged sideways): it
    // trades places with the hero between 1 and 0.9 (quick switch); below 0.9 it shrinks with the
    // hero (the same size again from 0.62 down) and the step between them with it.
    readonly property real neighborS: sS.value >= 0.9 ? 1.9 - sS.value
                                                      : Math.max(sS.value, 0.62 + (sS.value - 0.62) * 0.38 / 0.28)
    readonly property real neighborCx: sCx.value - quickDir * (restW + cardGap) * (sS.value >= 0.9 ? 1 : neighborS)
    readonly property real neighborR: sR.value
    // While dragging it shows as the sheet moves sideways (not on a straight push up).
    readonly property real neighborAlpha: mode === "drag" ? Motion.clamp(Math.abs(sheetGesture.offset) / 40, 0, 1) : 1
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

    function rootIds(): var {
        const ids = []
        for (let i = 0; i < AppWindowModel.count; ++i) {
            const w = AppWindowModel.get(i)
            if (w.parentWindowId < 0)
                ids.push(w.windowId)
        }
        return ids
    }
    function indexOfCard(id: var): var {
        for (let i = 0; i < cardModel.count; ++i)
            if (cardModel.get(i).windowId === id)
                return i
        return -1
    }
    // Keep the card list equal to the app windows. While something is animating
    // the order is frozen (only additions at the end / removals) so cards do not
    // jump under a finger.
    function syncCards(): void {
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
        if (mode === "switcher" && liveCount === 0 && cardModel.count === 0 && !emptyOpen)
            Qt.callLater(function () { if (root.mode === "switcher" && root.liveCount === 0) root.zoomHome(-1, true) })
    }
    function relayout(): void {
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
    function scrollMax(): real { return Math.max(0, (liveCount - 1) * step) }

    Connections {
        target: AppWindowModel
        function onCountChanged() { Qt.callLater(root.syncCards) }
        function onActiveChanged() { root.onActiveWindowChanged() }
        function onWindowRemoved() { Qt.callLater(root.syncCards) }
    }

    // ------------------------------------------------------------ quick stack
    function dropStack(): void {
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
    function ensureStack(): void {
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
    function restOf(id: var): var {
        const w = AppWindowModel.window(id)
        const W = Theme.screenWidth
        const H = Theme.screenHeight
        return { cx: W / 2, cy: H / 2, w: W, h: H, appId: w.appId || "" }
    }
    function iconRectFor(appId: var): var {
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
    function iconTarget(id: var): var {
        const rest = restOf(id)
        const ir = iconRectFor(rest.appId)
        if (ir.width > 0)
            return { cx: ir.x + ir.width / 2, cy: ir.y + ir.height / 2, s: ir.width / rest.w,
                     r: Theme.radius.icon(ir.width), icon: ir.width, appId: rest.appId }
        return { cx: rest.cx, cy: rest.cy, s: 0.3, r: Theme.radius.card, icon: 0, appId: "" }
    }
    // Where the hero card lands in the row (its own slot at the current focus).
    function slotOfHero(): var {
        return rowGeometry(heroId)
    }
    function heroNow(): var { return { cx: sCx.value, cy: sCy.value, s: sS.value, r: sR.value } }
    function snapHero(h: var): void {
        sCx.snapTo(h.cx); sCy.snapTo(h.cy); sS.snapTo(h.s); sR.snapTo(h.r)
    }
    function stopHero(): void {
        for (const sv of [sCx, sCy, sS, sR, sA])
            sv.snapTo(sv.value)
    }
    function setHeroPreset(p: var): void {
        for (const sv of [sCx, sCy, sS, sR])
            sv.preset = p
    }
    function animate(sv: var, target: var, vel: var): void {
        if (Motion.reduced)
            sv.snapTo(target)
        else
            sv.animateTo(target, vel === undefined ? 0 : vel)
    }
    function flyHero(t: var, preset: var, v: var): void {
        const vel = v || {}
        setHeroPreset(preset)
        animate(sCx, t.cx, vel.cx || 0)
        animate(sCy, t.cy, vel.cy || 0)
        animate(sS, t.s, vel.s || 0)
        animate(sR, t.r, vel.r || 0)
        Qt.callLater(checkSettled)
    }
    function checkSettled(): void {
        if (heroMoving || settleAction === "")
            return
        const a = settleAction
        settleAction = ""
        if (a === "idle")
            finishIdle()
        else if (a === "quick")
            finishQuick()
        else if (a === "hquick") {
            const id = heroId
            lastActiveId = id
            AppWindowModel.activate(id)
            finishIdle()
        }
        else if (a === "switcher" && mode === "switcher") {
            // Hand the card over to the row (same place, so no jump).
            heroId = -1
        }
    }

    // ---------------------------------------------------------- mode switching
    property bool _selfWrite: false
    function setSwitcherOpen(v: var): void {
        _selfWrite = true
        ShellState.switcherOpen = v
        _selfWrite = false
    }
    function begin(id: var): void {
        heroId = id
        heroIconId = ""
        heroIconSize = 0
        iconS0 = 0.1
        sA.snapTo(1)
    }
    function finishIdle(): void {
        stopHero()
        heroId = -1
        emptyOpen = false
        mode = "idle"
        paused = false
        splashAppId = ""
        sSplash.snapTo(1)
        quickNeighborId = -1
        quickDir = 0
        settleAction = ""
        gKind = ""
        sheetGesture.end()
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
            if (c) { c.closing = false; c.dy.snapTo(0); c.rise.snapTo(0) }
        }
        relayout()
        Qt.callLater(syncCards)
    }
    function abortToIdle(): void { finishIdle() }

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
    function settleInstantly(): void {
        for (const sv of [sCx, sCy, sS, sR, sA, veil, aCards, scroll]) {
            sv.snapTo(sv.target)
        }
        checkSettled()
    }

    // Switcher requested from outside (ShellState.switcherOpen = true).
    function openNow(): void {
        syncCards()
        if (ShellState.locked) {
            setSwitcherOpen(false)
            return
        }
        dropStack()
        const act = AppWindowModel.activeWindowId
        if (act >= 0 && indexOfCard(act) >= 0 && !Motion.reduced) {
            // An app is in front: its window becomes the card it was.
            begin(act)
            const rest = restOf(act)
            snapHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 })
            toSwitcher({})
            return
        }
        // From the home screen: the newest app in focus, cards rise from
        // below with a small stagger; with no apps the empty state shows.
        heroId = -1
        paused = false
        emptyOpen = liveCount === 0
        scroll.snapTo(initialFocus(act >= 0) * step)
        mode = "switcher"
        animate(veil, 1)
        aCards.snapTo(1)
        if (!Motion.reduced) {
            for (let i = 0; i < repeater.count; ++i) {
                const c = repeater.itemAt(i)
                if (c)
                    c.riseIn(240, 25 * (slots[i] !== undefined ? slots[i] : i))
            }
        }
        setSwitcherOpen(true)
        ShellState.switcherProgress = 0
    }
    // The switcher was opened with no apps at all ("No recent apps").
    property bool emptyOpen: false
    // Switcher closed from outside: goHome()/dismissOverlays() ran already.
    function leaveExternal(): void {
        if (AppWindowModel.activeWindowId >= 0) {
            // Still an app: just fall back into it.
            const id = AppWindowModel.activeWindowId
            zoomOpen(id)
        } else {
            zoomHome(cardModel.count > 0 ? cardModel.get(0).windowId : -1, false)
        }
    }

    // Layout geometry of a card in the row, as hero values.
    function rowGeometry(id: var): var {
        const i = indexOfCard(id)
        const vis = i >= 0 && slots[i] !== undefined ? slots[i] : 0
        const q = scroll.value / step - vis
        return { cx: layoutX(q), cy: layoutY(q), s: layoutS(q), r: cardRadius }
    }

    // Zoom card `id` (from its place in the row) to full screen and activate it.
    function zoomOpen(id: var): void {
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
    function zoomHome(id: var, callGoHome: var, vel: var): void {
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
    function resume(id: var, vel: var): void {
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
    function toSwitcher(vel: var): void {
        dropStack()
        mode = "switcher"
        paused = true
        scroll.snapTo(initialFocus(heroId >= 0) * step)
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
    function startLaunch(id: var): void {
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
    function startCrossfade(id: var): void {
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
    function maybeSplash(): void {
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
    function startSplash(appId: var, o: var): void {
        const rest = { cx: Theme.screenWidth / 2, cy: Theme.screenHeight / 2, w: Theme.screenWidth }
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
    // The card's `ready` is watched directly, so the fade starts in the frame the
    // first buffer arrives; the timer covers a card that does not exist yet when
    // the window attaches.
    function splashCheck(): void {
        if (splashAppId === "" || heroId < 0 || settleAction !== "")
            return
        const c = cardOfWindow(heroId)
        if (!c || !c.ready)
            return
        splashTimeout.stop()
        animate(sSplash, 0)
        settleAction = "idle"
        Qt.callLater(checkSettled)
        snapshotTimer.windowId = heroId
        snapshotTimer.appId = splashAppId
        snapshotTimer.tries = 0
        snapshotTimer.restart()
    }
    Timer {
        id: splashReady
        interval: 40
        repeat: true
        running: root.splashAppId !== "" && root.heroId >= 0 && root.settleAction === ""
        onTriggered: root.splashCheck()
    }
    Connections {
        target: splashReady.running ? root.cardOfWindow(root.heroId) : null
        ignoreUnknownSignals: true
        function onReadyChanged() { root.splashCheck() }
    }
    // A cold start that came through the splash: once the app has had time to
    // load and draw its first screen, keep a picture of it for the splash of its
    // next cold start. Only while it is still the app on screen, at rest.
    property int snapshotDelayMs: 1500
    Timer {
        id: snapshotTimer
        objectName: "snapshotTimer"
        property int windowId: -1
        property string appId: ""
        property int tries: 0
        interval: root.snapshotDelayMs
        onTriggered: {
            const c = root.cardOfWindow(windowId)
            // Still zooming (a slow start, a long spring): look again shortly.
            if (c && root.mode === "opening" && root.heroId === windowId && ++tries < 40) {
                restart()
                return
            }
            if (!c || !c.ready || root.mode !== "idle" || ShellState.locked || ShellState.switcherOpen
                    || AppWindowModel.activeWindowId !== windowId || AppWindowModel.window(windowId).appId !== appId)
                return
            LaunchSnapshots.capture(c.surfaceItem, appId, ShellState.darkMode, windowId)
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
    function cancelSplash(): bool {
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
    function cardOfWindow(id: var): var {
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
            // Fully in, it hides the wallpaper and the home screen: they are not drawn then.
            occlude: true
            strength: veil.value
            visible: veil.value > 0.01
        }

        // ---- row interaction (scroll, flick to close, tap) ----
        property point trPos: Qt.point(0, 0)
        property real trT: 0
        property real trVx: 0
        property real trVy: 0
        function trackReset(p: var): void { trPos = p; trT = Date.now(); trVx = 0; trVy = 0 }
        function trackAdd(p: var): void {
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
        function trackRelease(): void {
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
            function delta(): var {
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
                        root.panBegin(root.mapFromItem(null, centroid.scenePressPosition.x, centroid.scenePressPosition.y), d.x)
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
                    root.panMove(root.focusForDx(scroll0 / root.step, d.x))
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

        ShellText {
            objectName: "noRecentApps"
            anchors.centerIn: parent
            visible: root.mode === "switcher" && root.liveCount === 0
            opacity: veil.value
            text: qsTr("No recent apps")
            font: Theme.headline
            color: Qt.rgba(1, 1, 1, 0.6)
        }

        // Splash card (window colour + icon) while the app has no pixels yet.
        Item {
            id: splash
            objectName: "splash"
            readonly property real localRadius: root.heroR / Math.max(root.heroS, 0.05)
            visible: root.splashAppId !== "" && root.mode !== "idle" && opacity > 0.01
            opacity: root.heroAlpha * sSplash.value
            width: Theme.screenWidth
            height: Theme.screenHeight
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
                opacity: 1 - splashShot.opacity
            }
            // The app's first screen as it looked after its last cold start
            // (LaunchSnapshots): the card grows out of the icon as before and
            // turns into the picture once it is large enough that the picture's
            // square corners do not show; the first real frame then fades in
            // over it like over the plain card.
            Image {
                id: splashShot
                objectName: "splashSnapshot"
                anchors.fill: parent
                readonly property bool shown: status === Image.Ready
                source: root.splashAppId !== "" && LaunchSnapshots.revision >= 0
                        ? LaunchSnapshots.source(root.splashAppId, ShellState.darkMode) : ""
                asynchronous: true
                cache: false
                visible: shown
                opacity: shown ? Motion.clamp((root.heroS - 0.45) / 0.3, 0, 1) : 0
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
    function stopMotion(): var {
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
    function cardItem(i: var): var { return repeater.itemAt(i) }
    function frontCardId(): var {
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
    function cardAt(p: var): var {
        let best = null, bd = 1e9
        for (let i = 0; i < repeater.count; ++i) {
            const c = repeater.itemAt(i)
            if (!c || !c.visible || c.dismissed)
                continue
            // the topmost card under the point (newer cards lie on top)
            if (Math.abs(p.x - c.cx) <= c.cardW * c.s / 2 && Math.abs(p.y - c.cy) <= c.cardH * c.s / 2 && -c.z < bd) {
                bd = -c.z
                best = c
            }
        }
        return best
    }
    // Row scrolling (spec 6.2): the card under the finger tracks it 1:1, so the
    // focus moves by the inverse of the layout curve at that card.
    property int panSlot: -1
    property real panCx0: 0
    // p: press point; dx: how far the finger already moved when the pan started
    function panBegin(p: var, dx: var): void {
        const c = cardAt(p)
        if (c) {
            panSlot = c.visIndex
            panCx0 = c.cx - dx
        } else {
            panSlot = -1
        }
    }
    function focusForDx(F0: real, dx: real): real {
        if (panSlot < 0)
            return F0 + dx / step
        const q = fqInv((panCx0 + dx - focusX) / cardW)
        return panSlot + q
    }
    function panMove(F: real): void {
        const maxF = Math.max(0, liveCount - 1)
        let x = F
        if (F < 0)
            x = -Motion.rubberBand(-F * step, cardW, 0.55) / step
        else if (F > maxF)
            x = maxF + Motion.rubberBand((F - maxF) * step, cardW, 0.55) / step
        scroll.snapTo(x * step)
        if (heroId >= 0)
            aimHero()
    }
    function panEnd(vx: real): void {
        // finger px/s -> focus units/s at the grabbed card
        const q = panSlot >= 0 ? focusIndex - panSlot : 0
        const vF = vx / (cardW * Math.max(0.05, panSlot >= 0 ? fqSlope(q) : 0.76))
        const idx = Motion.clamp(Math.round(Motion.project(focusIndex, vF, 0.998)), 0, Math.max(0, liveCount - 1))
        animate(scroll, idx * step, vF * step)
        panSlot = -1
    }
    // Keep a still-settling hero on its slot while the row scrolls.
    onScrollPosChanged: if (heroId >= 0 && mode === "switcher") aimHero()
    function aimHero(): void {
        const g = rowGeometry(heroId)
        sCx.animateTo(g.cx, sCx.velocity)
        sCy.animateTo(g.cy, sCy.velocity)
        sS.animateTo(g.s, sS.velocity)
    }
    // Card dragged vertically (close)
    function cardDragMove(c: var, v: var): void {
        c.dy.snapTo(v > 0 ? Motion.rubberBand(v, 300, 0.55) : v)
    }
    function cardDragEnd(c: var, vy: var): void {
        const h = c.cardH * c.s
        if (c.dy.value < -h * 0.4 || vy < -700) {
            closeCard(c, Math.min(vy, -900))
        } else {
            animate(c.dy, 0, vy)
        }
    }
    function closeCard(c: var, vy: var): void {
        Haptics.impact(Haptics.Light)
        c.closing = true
        animate(c.dy, -(c.cy - c.dy.value + c.cardH * c.s / 2 + 24), vy)
    }
    // Called by a card once it is fully off the top of the screen.
    function cardGone(c: var): void {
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
    function scheduleUndismiss(id: var): void {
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
    // The bottom edge is a sheet of paper under the finger (docs/specs/gestures-home-bar.md 7):
    // SheetGesture (C++) places the card under the finger in x and y from the first report, runs the
    // pause detector and decides at release; this file only draws its pose and carries out the
    // decision. gKind: "" | app (a card under the finger) | home (on the home screen) | exit (the
    // switcher was open).
    property string gKind: ""
    // The home screen reacts like a home press: no switcher or app peek while these are open.
    readonly property bool homeBlocked: ShellState.folderOpen || ShellState.appLibraryOpen || ShellState.editMode
    // The newest app waiting off the left edge of the home screen (it comes in with a swipe right).
    readonly property var homePeek: ({ cx: restW / 2 - (restW + cardGap), cy: restH / 2, s: 0.9, r: cardRadius })
    // Gesture tokens (pt, pt/s, ms; spec 7.4): sheet.homeMinVelocity, sheet.sideCone, ...
    readonly property alias sheet: sheetGesture

    SheetGesture {
        id: sheetGesture
        objectName: "sheetGesture"
        switchStep: root.restW + root.cardGap
        cornerRadius: Theme.radius.card
        pauseEnabled: root.gKind !== "home" || !root.homeBlocked
        // The release thresholds the lock screen shares (Theme.edge, gestures-home-bar.md 7.5).
        grazeMinDistance: Theme.edge.grazeMinDistance
        grazeMinVelocity: Theme.edge.grazeMinVelocity
        sideCone: Theme.edge.sideCone
        homeMinDistance: Theme.edge.flickMinTravel
        backVelocity: Theme.edge.backVelocity
        onPauseArmed: root.armPause()
        onPauseDisarmed: root.disarmPause()
    }

    // dir > 0 (finger right): the next older app of the frozen stack; dir < 0: the newer one.
    function neighborFor(dir: var): var {
        const i = quickIndex + (dir > 0 ? 1 : -1)
        return i >= 0 && i < quickStack.length && indexOfCard(quickStack[i]) >= 0 ? quickStack[i] : -1
    }

    function gestureStarted(): void {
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
        // On the home screen (no app in front): the newest app waits off the left
        // edge; up opens the switcher on a pause or is "home" again (spec 5.7).
        if (mode === "idle" && AppWindowModel.activeWindowId < 0) {
            homeStart()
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
        stopHero()
        aCards.snapTo(aCards.value)
        veil.snapTo(veil.value)
        settleAction = ""
        const rest = restOf(id)
        if (mode === "idle") {
            ensureStack()
            begin(id)
            snapHero({ cx: rest.cx, cy: rest.cy, s: 1, r: 0 })
            // iconS0 stays 0.1: fully visible for any drag pose
        } else {
            // Grab mid-flight: continue from wherever the card is now.
            iconS0 = 0.1
            heroIconSize = 0
        }
        quickCommit = false
        mode = "drag"
        paused = false
        gKind = "app"
        sheetGesture.homeScreen = false
        sheetGesture.canSwitchLeft = neighborFor(-1) >= 0
        sheetGesture.canSwitchRight = neighborFor(1) >= 0
        sheetGesture.begin(gesture.startPosition.x, gesture.startPosition.y, sCx.value, sCy.value, sS.value, sR.value,
                           rest.w / 2, rest.h / 2, wasQuickSettling ? sCx.value - rest.cx : 0)
        // The claim already moved the finger 6 pt or more: the card is there now.
        gestureMoved()
    }

    function homeStart(): void {
        dropStack()
        heroId = -1
        mode = "homedrag"
        paused = false
        gKind = "home"
        veil.snapTo(0)
        aCards.snapTo(0)
        const id = cardModel.count > 0 && !homeBlocked ? cardModel.get(0).windowId : -1
        if (id >= 0) {
            begin(id)
            snapHero(homePeek)
        }
        sheetGesture.homeScreen = true
        sheetGesture.canSwitchLeft = false
        sheetGesture.canSwitchRight = id >= 0
        sheetGesture.begin(gesture.startPosition.x, gesture.startPosition.y, homePeek.cx, homePeek.cy, homePeek.s, homePeek.r,
                           restW / 2, restH / 2, 0)
        gestureMoved()
    }

    function gestureMoved(): void {
        if (gKind !== "app" && gKind !== "home")
            return
        if (gKind === "home" && mode === "switcher")
            return                      // the pause opened the switcher: the sheet is done with this touch
        sheetGesture.move(gesture.distance, gesture.lateral, gesture.sampleTime, gesture.velocity)
        ShellState.switcherProgress = sheetGesture.progress
        veil.snapTo(sheetGesture.veil)
        if (paused) {
            // Armed: the card hovers around its switcher slot and grows back toward
            // the app as the finger comes down (springs, so it trails a little).
            aCards.snapTo(sheetGesture.cardsReveal)
            sCx.animateTo(sheetGesture.cx, sCx.velocity)
            sCy.animateTo(sheetGesture.cy, sCy.velocity)
            sS.animateTo(sheetGesture.scale, sS.velocity)
            sR.animateTo(sheetGesture.radius, sR.velocity)
            return
        }
        if (gKind === "app") {
            quickDir = sheetGesture.direction
            quickNeighborId = neighborFor(quickDir)
        }
        if (heroId >= 0)
            snapHero({ cx: sheetGesture.cx, cy: sheetGesture.cy, s: sheetGesture.scale, r: sheetGesture.radius })
    }

    // The pause armed: the switcher (cards come in, the card flies to its slot; on the home
    // screen the cards rise).
    function armPause(): void {
        paused = true
        Haptics.impact(Haptics.Light)
        if (gKind === "home") {
            openNow()
            return
        }
        quickNeighborId = -1
        quickDir = 0
        scroll.snapTo(initialFocus(true) * step)
        const slot = slotOfHero()
        sheetGesture.setSlot(slot.cx, slot.cy, slot.s, slot.r)
        flyHero(slot, Motion.snappy, { cx: sCx.velocity, cy: sCy.velocity, s: sS.velocity })
        animate(veil, 1)
        animate(aCards, 1)
        ShellState.switcherProgress = 1
    }
    // Pushed on past the pause: the card follows the finger again from where it is drawn.
    function disarmPause(): void {
        if (mode === "switcher")
            return                      // opened from the home screen: nothing to hand back
        paused = false
        animate(aCards, 0)
        sheetGesture.rebase(sCx.value, sCy.value, sS.value, sR.value)
    }

    function gestureReleased(v: var): void {
        const kind = gKind
        gKind = ""
        ShellState.switcherProgress = 0
        if (kind === "exit") {
            if (gesture.distance > 60 || v > 500)
                zoomHome(frontCardId(), true)
            return
        }
        if (kind === "") {
            if (mode === "drag")
                finishIdle()
            return
        }
        const wasPaused = paused
        const act = sheetGesture.release(v, gesture.lateralVelocity, gesture.now())
        // Both axes go to the springs; armed, the springs that track the slot keep their own.
        const vel = wasPaused ? { cx: sCx.velocity, cy: sCy.velocity, s: sS.velocity }
                              : { cx: sheetGesture.velocityCx, cy: sheetGesture.velocityCy, s: sheetGesture.velocityScale,
                                  r: sheetGesture.velocityRadius }
        if (kind === "home") {
            homeReleased(act, vel)
            return
        }
        const id = heroId
        if (id < 0) {
            if (mode === "drag")
                finishIdle()
            return
        }
        if (act === SheetGesture.Switch) {
            switchTo(id, neighborFor(sheetGesture.actionDirection), sheetGesture.actionDirection, vel)
        } else if (act === SheetGesture.Home) {
            dropStack()
            zoomHome(id, true, vel)
        } else if (act === SheetGesture.Switcher) {
            toSwitcher(vel)
        } else {
            // Back into the app keeps a recent quick-switch order (not after a pause).
            if (wasPaused || !stackTimer.running)
                dropStack()
            resume(id, vel)
        }
    }
    // Quick switch (along the bottom, or an arc): the card leaves sideways and the
    // neighbour lands in its place.
    function switchTo(id: var, nb: var, dir: var, vel: var): void {
        const rest = restOf(id)
        mode = "quick"
        quickDir = dir
        quickNeighborId = nb
        quickCommit = true
        paused = false
        animate(aCards, 0)
        animate(veil, 1)
        Haptics.selection()
        flyHero({ cx: rest.cx + dir * (restW + cardGap), cy: rest.cy, s: 0.9, r: Theme.radius.card }, Motion.snappy, vel)
        settleAction = "quick"
        Qt.callLater(checkSettled)
    }

    // Home screen: right brings the newest app in, a flick up is "home" again
    // (ShellState.goHome: closes a folder / the app library / edit mode, else page 1),
    // a pause opened the switcher already; anything else settles back.
    function homeReleased(act: var, vel: var): void {
        if (mode === "switcher")
            return
        if (act === SheetGesture.Switch && heroId >= 0) {
            Haptics.selection()
            flyHero({ cx: restW / 2, cy: restH / 2, s: 1, r: 0 }, Motion.snappy, vel)
            animate(veil, 0)
            settleAction = "hquick"
            Qt.callLater(checkSettled)
            return
        }
        if (act === SheetGesture.Home) {
            finishIdle()
            _selfWrite = true
            ShellState.goHome()
            _selfWrite = false
            return
        }
        if (heroId >= 0)
            flyHero(homePeek, Motion.snappy, vel)
        animate(veil, 0)
        mode = "closing"
        settleAction = "idle"
        Qt.callLater(checkSettled)
    }
    function gestureCanceled(): void {
        sheetGesture.end()
        const id = heroId
        gKind = ""
        if (mode === "homedrag") {
            finishIdle()
            return
        }
        if (id >= 0 && mode !== "switcher")
            resume(id, undefined)
    }

    function finishQuick(): void {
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

    // The pause detector runs every frame while the finger is down (a stopped
    // finger sends no reports), on the edge area's event clock.
    Timer {
        id: pauseProbe
        interval: 16
        repeat: true
        running: sheetGesture.probing
        onTriggered: sheetGesture.tick(gesture.now())
    }

    // Passive: sees the touch down before the gesture claims it (warm-up only).
    Item {
        objectName: "homeBarTouchZone"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: gesture.thickness
        enabled: gesture.enabled
        PointHandler {
            id: barTouch
            onActiveChanged: root.touching = active
        }
    }

    EdgeSwipeArea {
        id: gesture
        objectName: "homeGesture"
        name: "home"
        edge: EdgeSwipeArea.BottomEdge
        // Thumb-friendly: a quick stroke starting 30-54 pt above the bottom also counts (not over the
        // keyboard, whose bottom row lives there).
        lateZone: ShellState.keyboardVisible ? 0 : Theme.edge.lateZone
        z: 10
        // Apps and the home screen alike (spec 5.7); overlays that own the
        // bottom edge (CC, NC, search, power sheet) keep it while open.
        enabled: !ShellState.locked && ShellState.setupComplete
                 && !ShellState.ccOpen && !ShellState.ncOpen && !ShellState.searchOpen && !ShellState.powerMenuOpen
        travel: Theme.screenHeight * 0.45
        onStarted: root.gestureStarted()
        onMoved: root.gestureMoved()
        onReleased: (velocity) => root.gestureReleased(velocity)
        onCanceled: root.gestureCanceled()
    }

    // ----------------------------------------------------------- home indicator
    // Spec 5.1: always fully shown in normal apps; in a full-screen app it shows
    // on entry, fades out after `indicatorHideMs` without touches in the bottom
    // 60 pt and comes back on any touch there. Fades with the card while a
    // gesture runs and is hidden in the switcher and on the home screen.
    property bool appFullscreen: ShellState.appFullscreen   // overridable (tests, previews)
    // Vera does not draw the bar (it clutters apps); the bottom strip still takes the gesture and
    // touches there still warm the cards. The pill and its rules below stay for showIndicator.
    property bool showIndicator: false
    property int indicatorHideMs: 3000
    property bool _indicatorRevealed: true
    onAppFullscreenChanged: revealIndicator()
    function revealIndicator(): void {
        _indicatorRevealed = true
        if (appFullscreen)
            indicatorTimer.restart()
        else
            indicatorTimer.stop()
    }
    Timer {
        id: indicatorTimer
        interval: root.indicatorHideMs
        onTriggered: root._indicatorRevealed = false
    }
    // Touches in the bottom 60 pt reveal it (passive: the app still gets them).
    Item {
        objectName: "indicatorRevealZone"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 60
        enabled: root.appFullscreen
        PointHandler {
            onActiveChanged: if (active) root.revealIndicator()
        }
    }

    Rectangle {
        id: homeIndicator
        objectName: "homeIndicator"
        // Mean luminance of what is behind it: the app's colour, else the
        // wallpaper/veil (dark). Dark pill above 0.62, light below 0.48.
        readonly property var fgWin: AppWindowModel.window(AppWindowModel.activeWindowId)
        readonly property real behindLuminance: {
            if (!ShellState.appVisible)
                return 0
            const c = fgWin && fgWin.color ? Qt.color(fgWin.color) : null
            if (c)
                return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
            return ShellState.darkMode ? 0.1 : 0.95
        }
        property bool darkPill: false
        onBehindLuminanceChanged: {
            if (behindLuminance > 0.62) darkPill = true
            else if (behindLuminance < 0.48) darkPill = false
        }
        Component.onCompleted: darkPill = behindLuminance > 0.62
        readonly property bool lightContent: !darkPill
        // Fades with the card during a gesture: 1 - min(1, travel / 40), up or sideways.
        readonly property real gestureFade: root.gKind === "app"
                                            ? 1 - Math.min(1, Math.max(0, gesture.distance, Math.abs(gesture.lateral)) / 40) : 1
        property real fsOpacity: !root.appFullscreen || root._indicatorRevealed ? 1 : 0
        Behavior on fsOpacity { NumberAnimation { duration: Math.round(300 * Motion.timeScale) } }
        visible: root.showIndicator && !ShellState.locked && ShellState.appVisible && root.mode !== "switcher"
                 && !root.paused && opacity > 0.01
        width: 134
        height: 5
        radius: 2.5
        color: lightContent ? Theme.onWallpaper : Qt.rgba(0, 0, 0, 0.82)
        opacity: fsOpacity * gestureFade
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        Behavior on color { ColorAnimation { duration: Math.round(250 * Motion.timeScale) } }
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
