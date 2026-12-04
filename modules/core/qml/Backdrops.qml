// Backdrops — the items Materials blur. OWNED BY CORE; set by shell/Main.qml
// (and by tessera-shot when rendering a single component).
//   underlay:  wallpaper + home screen + app windows (everything below the
//              system overlays). Default source for Material.
//   wallpaper: the home wallpaper only. Use for materials that live *inside*
//              the underlay (dock, folders, widgets) to avoid recursive capture.
//
// Shared blurs (Material's wallpaper path): every Material over the wallpaper with the same
// blur and saturation uses ONE blurred copy of the whole wallpaper, made here. It renders again
// only when the wallpaper's art changes (palette crossfade, another wallpaper), never because a
// Material moved or the wallpaper dims, zooms or tilts: a Material samples its rect of that
// texture in its own draw call (no offscreen pass), and applies the source's `backdropDim` there.
// Without this every widget, folder and badge re-captured and re-blurred (5+ offscreen passes)
// on every frame it moved, e.g. each frame of a Home Screen page swipe.
pragma Singleton
import QtQuick
import QtQuick.Effects

QtObject {
    id: backdrops

    property Item underlay: null
    property Item wallpaper: null

    // Visible Materials and MaterialBackdrops that capture `underlay` right now. While it is 0
    // nothing but the screen shows the underlay, so the shell may stop drawing the parts of it
    // that are covered (the home wallpaper under the lock screen).
    property int underlayUsers: 0

    // Blur Quality "efficient" blurs a snapshot of the underlay, taken when a veil opens and then
    // (there is no timer). Call this when the underlay changed in a way that shows
    // through a veil (an app closed, the page changed) to re-capture now.
    signal underlayInvalidated()
    function invalidateUnderlay(): void { underlayInvalidated() }

    // The underlay changes in ways a veil shows: a window opens, closes or comes to the front,
    // the Home Screen page changes. Re-capture once the transition has settled
    // (Theme.blurSettleMs after the last change), so an open Control Center or app switcher
    // does not show the old screen until the next periodic snapshot.
    property Timer _settle: Timer {
        interval: Theme.blurSettleMs
        onTriggered: backdrops.invalidateUnderlay()
    }
    // Appearance and wallpaper changes crossfade for a while (springs), so wait longer.
    property Timer _settleSlow: Timer {
        interval: Math.max(Theme.blurSettleMs, 900)
        onTriggered: backdrops.invalidateUnderlay()
    }
    function _underlayChanged(): void { if (Theme.blurSnapshot && underlayUsers > 0) _settle.restart() }
    function _appearanceChanged(): void { if (Theme.blurSnapshot && underlayUsers > 0) _settleSlow.restart() }
    property Connections _windows: Connections {
        target: AppWindowModel
        function onCountChanged() { backdrops._underlayChanged() }
        function onActiveChanged() { backdrops._underlayChanged() }
    }
    property Connections _shell: Connections {
        target: ShellState
        function onHomePageChanged() { backdrops._underlayChanged() }
        function onAppVisibleChanged() { backdrops._underlayChanged() }
        function onDarkModeChanged() { backdrops._appearanceChanged() }
    }
    // The wallpaper art / palette (a Wallpaper item; other sources lack these signals).
    property Connections _wallpaperArt: Connections {
        target: backdrops.wallpaper
        ignoreUnknownSignals: true
        function onWallpaperIdChanged() { backdrops._appearanceChanged() }
        function onEntryChanged() { backdrops._appearanceChanged() }
    }

    // Number of shared blurs alive (tests, diagnostics).
    readonly property int sharedBlurCount: _count
    property int _count: 0
    property var _blurs: []

    // A blurred copy of `source` for Material (returns its output item, or null). Pair every
    // call with releaseBlur(). Same source + parameters => the same item.
    //
    // A source may offer `backdropSource`: an item of its own size and coordinates showing what
    // the blur should see, without the transforms (zoom, tilt) and animated blur the source
    // itself carries (the wallpaper does). The blur then captures that item instead, so those
    // animations never re-run it. All blurs of one source share one capture of it.
    function acquireBlur(source: var, blur: var, saturation: var, blurMax: var): var {
        if (!source || !source.parent)
            return null
        for (let i = 0; i < _blurs.length; ++i) {
            const e = _blurs[i]
            if (e.source === source && e.blur === blur && e.saturation === saturation && e.blurMax === blurMax) {
                ++e.users
                return e.item.output
            }
        }
        const cap = _acquireCapture(source)
        if (!cap)
            return null
        // A sibling of the source, never inside it (capturing the source must not include us).
        // Invisible: it only feeds Materials, which render it into their own small textures.
        const item = _blurComponent.createObject(source.parent, {
            source: source, capture: cap, blurAmount: blur, saturationAmount: saturation, blurMaximum: blurMax })
        if (!item) {
            _releaseCapture(source)
            return null
        }
        _blurs.push({ source: source, blur: blur, saturation: saturation, blurMax: blurMax, item: item, users: 1 })
        _count = _blurs.length
        return item.output
    }
    function releaseBlur(output: var): void {
        for (let i = 0; i < _blurs.length; ++i) {
            const e = _blurs[i]
            if (e.item.output !== output)
                continue
            if (--e.users <= 0) {
                _blurs.splice(i, 1)
                _count = _blurs.length
                e.item.destroy()
                _releaseCapture(e.source)
            }
            return
        }
    }
    function _forget(item: var): void {
        for (let i = 0; i < _blurs.length; ++i) {
            if (_blurs[i].item === item) {
                _blurs.splice(i, 1)
                _count = _blurs.length
                return
            }
        }
    }

    // One capture per source, shared by its blurs.
    property var _caps: []
    function _acquireCapture(source: var): var {
        for (let i = 0; i < _caps.length; ++i) {
            if (_caps[i].source === source) {
                ++_caps[i].users
                return _caps[i].item
            }
        }
        const item = _captureComponent.createObject(source.parent, { source: source })
        if (!item)
            return null
        _caps.push({ source: source, item: item, users: 1 })
        return item
    }
    function _releaseCapture(source: var): void {
        for (let i = 0; i < _caps.length; ++i) {
            if (_caps[i].source !== source)
                continue
            if (--_caps[i].users <= 0) {
                const it = _caps[i].item
                _caps.splice(i, 1)
                it.destroy()
            }
            return
        }
    }

    property Component _captureComponent: Component {
        ShaderEffectSource {
            id: cap
            objectName: "materialSharedCapture"
            property Item source: null
            readonly property Item _what: source && source.backdropSource ? source.backdropSource : source
            visible: false
            width: source ? source.width : 0
            height: source ? source.height : 0
            sourceItem: _what
            hideSource: false
            live: true
            // Blurred anyway: Theme.blurTexScale pixels per logical point (1 for Full).
            textureSize: Theme.blurTexSize(width, height)
            smooth: true
        }
    }

    property Component _blurComponent: Component {
        Item {
            id: shared
            objectName: "materialSharedBlur"
            property Item source: null
            property Item capture: null
            property real blurAmount: 0
            property real saturationAmount: 0
            property real blurMaximum: Theme.blurMax
            readonly property Item output: fx
            visible: false
            width: source ? source.width : 0
            height: source ? source.height : 0

            MultiEffect {
                id: fx
                // Blurred on a proxy of Theme.blurProxyScale times the size (see Material); the
                // layer texture is sampled by coordinates.
                width: parent.width * Theme.blurProxyScale
                height: parent.height * Theme.blurProxyScale
                source: shared.capture
                autoPaddingEnabled: false
                blurEnabled: true
                blur: shared.blurAmount
                blurMax: Theme.blurProxyMax(shared.blurMaximum)
                saturation: shared.saturationAmount
                // A texture Materials sample directly (same size as the capture).
                layer.enabled: true
                layer.smooth: true
                layer.textureSize: shared.capture ? shared.capture.textureSize : Qt.size(1, 1)
            }
            Component.onDestruction: backdrops._forget(shared)
        }
    }
}
