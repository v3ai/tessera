// AppIcon — an application icon on the shell's continuous-corner tile.
//   AppIcon { appId: model.appId; size: Theme.iconSize.app }
// or pass `source` directly (AppModel's iconSource role).
//
// Appearance (Settings > Home Screen > icon style, LiveSettings.iconStyle): "default", "dark",
// "tinted" ("auto" follows ShellState.darkMode, "light" is "default"); the provider picks the
// app's -dark / -tinted artwork and falls back to the base icon. Calendar-style apps
// (dynamicIcon "date") draw Clock's weekday and day and change at midnight.
// Icon pack (LiveSettings.iconPack, docs/ICON-PACKS.md): its picture of the app comes first.
import QtQuick

Item {
    id: root
    property string appId
    property string source: appId.length > 0 ? (AppModel.app(appId).iconSource || "") : ""
    property real size: Theme.iconSize.app
    // Darken while pressed (homescreen/dock/app library press feedback): a black veil masked to the
    // tile (Theme.dim.iconPressed), on at once on press, faded out over Motion.fast on release.
    // The icon stays opaque, so the wallpaper never shows through it.
    property bool pressed: false
    // "default" | "dark" | "tinted". Bound to the icon style setting; set it to force one.
    property string appearance: {
        const s = LiveSettings.iconStyle
        if (s === "auto")
            return ShellState.darkMode ? "dark" : "default"
        return s === "dark" || s === "tinted" ? s : "default"
    }
    // Colour of the tinted appearance (LiveSettings.iconTintHue).
    property color tint: Qt.hsva(LiveSettings.iconTintHue / 360, 150 / 255, 1, 1)
    // Icon pack id, "" = the apps' own icons.
    property string pack: LiveSettings.iconPack
    // The image actually requested: `source` plus appearance, tint, (for date icons) the day and the pack.
    readonly property string effectiveSource: _decorate(source, appearance, tint, _day, pack)

    // Only date icons depend on the clock; the string changes once a day, so the image reloads at midnight.
    readonly property string _day: source.indexOf("dynamic=date") > 0 ? Qt.formatDate(Clock.now, "yyyy-MM-dd") : ""

    // Pure in its arguments: bindings update in no fixed order, so a stale _day (from the previous
    // source) must not leak into a new one.
    function _decorate(src: var, look: var, colour: var, day: var, fromPack: var): var {
        if (src.indexOf("image://tessera/appicon/") !== 0)
            return src
        if (src.indexOf("dynamic=date") < 0)
            day = ""
        const extra = []
        if (look === "dark" || look === "tinted")
            extra.push("appearance=" + look)
        if (look === "tinted")
            extra.push("tint=" + colour.toString().substring(1, 7))
        if (day.length > 0)
            extra.push("date=" + day)
        if (fromPack.length > 0)
            extra.push("pack=" + fromPack)
        if (extra.length === 0)
            return src
        return src + (src.indexOf("?") >= 0 ? "&" : "?") + extra.join("&")
    }

    implicitWidth: size
    implicitHeight: size

    Image {
        id: image
        objectName: "appIconImage"
        anchors.fill: parent
        source: root.effectiveSource
        sourceSize: Qt.size(Math.ceil(root.size * Screen.devicePixelRatio), Math.ceil(root.size * Screen.devicePixelRatio))
        smooth: true
        mipmap: true
    }

    ContinuousRect {
        id: shade
        objectName: "appIconPressedShade"
        anchors.fill: parent
        superellipse: true
        color: Theme.dim.iconPressed
        opacity: 0
        visible: opacity > 0
    }

    states: State {
        name: "down"
        when: root.pressed
        PropertyChanges { shade.opacity: 1 }
    }
    transitions: Transition {
        from: "down"
        to: ""
        NumberAnimation { target: shade; property: "opacity"; duration: Motion.fast }
    }
}
