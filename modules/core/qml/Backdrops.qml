// Backdrops — the items Materials blur. OWNED BY CORE; set by shell/Main.qml
// (and by tessera-shot when rendering a single component).
//   underlay:  wallpaper + home screen + app windows (everything below the
//              system overlays). Default source for Material.
//   wallpaper: the home wallpaper only. Use for materials that live *inside*
//              the underlay (dock, folders, widgets) to avoid recursive capture.
//
// Shared blurs (Material's wallpaper path): every Material over the wallpaper with the same
// blur and saturation uses ONE blurred copy of the whole wallpaper, made here. It renders again
// only when the wallpaper itself changes (palette crossfade, zoom, parallax, overlay blur), never
// because a Material moved: a Material only cuts its rect out of it (one small textured pass).
// Without this every widget, folder and badge re-captured and re-blurred (5+ offscreen passes)
// on every frame it moved, e.g. each frame of a Home Screen page swipe.
pragma Singleton
import QtQuick
import QtQuick.Effects

QtObject {
    id: backdrops

    property Item underlay: null
    property Item wallpaper: null

    // Number of shared blurs alive (tests, diagnostics).
    readonly property int sharedBlurCount: _count
    property int _count: 0
    property var _blurs: []

    // A blurred copy of `source` for Material (returns its output item, or null). Pair every
    // call with releaseBlur(). Same source + parameters => the same item.
    function acquireBlur(source, blur, saturation, blurMax) {
        if (!source || !source.parent)
            return null
        for (let i = 0; i < _blurs.length; ++i) {
            const e = _blurs[i]
            if (e.source === source && e.blur === blur && e.saturation === saturation && e.blurMax === blurMax) {
                ++e.users
                return e.item.output
            }
        }
        // A sibling of the source, never inside it (capturing the source must not include us).
        // Invisible: it only feeds Materials, which render it into their own small textures.
        const item = _blurComponent.createObject(source.parent, {
            source: source, blurAmount: blur, saturationAmount: saturation, blurMaximum: blurMax })
        if (!item)
            return null
        _blurs.push({ source: source, blur: blur, saturation: saturation, blurMax: blurMax, item: item, users: 1 })
        _count = _blurs.length
        return item.output
    }
    function releaseBlur(output) {
        for (let i = 0; i < _blurs.length; ++i) {
            const e = _blurs[i]
            if (e.item.output !== output)
                continue
            if (--e.users <= 0) {
                _blurs.splice(i, 1)
                _count = _blurs.length
                e.item.destroy()
            }
            return
        }
    }
    function _forget(item) {
        for (let i = 0; i < _blurs.length; ++i) {
            if (_blurs[i].item === item) {
                _blurs.splice(i, 1)
                _count = _blurs.length
                return
            }
        }
    }

    property Component _blurComponent: Component {
        Item {
            id: shared
            objectName: "materialSharedBlur"
            property Item source: null
            property real blurAmount: 0
            property real saturationAmount: 0
            property real blurMaximum: 64
            readonly property Item output: fx
            visible: false
            width: source ? source.width : 0
            height: source ? source.height : 0

            ShaderEffectSource {
                id: cap
                anchors.fill: parent
                visible: false
                sourceItem: shared.source
                hideSource: false
                live: true
                // Blurred anyway: 1 px per logical point, as each Material captured before.
                textureSize: Qt.size(Math.max(1, Math.ceil(width)), Math.max(1, Math.ceil(height)))
                smooth: true
            }
            MultiEffect {
                id: fx
                anchors.fill: parent
                source: cap
                autoPaddingEnabled: false
                blurEnabled: true
                blur: shared.blurAmount
                blurMax: shared.blurMaximum
                saturation: shared.saturationAmount
            }
            Component.onDestruction: backdrops._forget(shared)
        }
    }
}
