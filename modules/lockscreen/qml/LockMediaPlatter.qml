// LockMediaPlatter - the now playing platter of the lock screen (spec lockscreen.md 3.6).
//
// Expanded (148 pt): art, title/artist, a "Play on" button, a scrubber with
// elapsed / remaining time and previous / play-pause / next. Compact (72 pt,
// when the list is busy): art, titles and the play button.
//
//   LockMediaPlatter { width: 371; compact: NotificationStore.recentCount >= 3 }
import QtQuick
import Tessera.Core
import Tessera.Services
import Tessera.Notifications

Item {
    id: root
    objectName: "lockMedia"

    property bool compact: false
    // What the material blurs (the lock screen passes its wallpaper).
    property Item backdropSource: null

    // Scrubbing: the knob follows the finger, the player seeks on release.
    readonly property bool scrubbing: scrubDrag.active
    property real _scrubPosition: 0
    // Media.position is read only while the platter is on screen: it changes once a second
    // while playing, and each change would render a frame of the shell behind an app too.
    readonly property real shownPosition: scrubbing ? _scrubPosition : (visible ? Media.position : 0)
    readonly property real fraction: Media.length > 0 ? Motion.clamp(shownPosition / Media.length, 0, 1) : 0

    readonly property real pad: 14
    readonly property real artSize: compact ? 46 : 56
    readonly property real expandedHeight: 148
    readonly property real compactHeight: 72
    readonly property real hitSize: 44
    readonly property real outputSize: 28

    // The art / titles were tapped (open the player's app after the unlock).
    signal openRequested()
    // "Play on" (output picker, not there yet).
    signal outputRequested()
    // previous / playPause / next / seek: tests and the lock screen hear what was asked.
    signal transportInvoked(string action)

    function format(seconds: var): var {
        var s = Math.max(0, Math.round(seconds))
        var m = Math.floor(s / 60)
        s = s % 60
        return m + ":" + (s < 10 ? "0" : "") + s
    }
    function previous(): void { Haptics.selection(); Media.previous(); transportInvoked("previous") }
    function playPause(): void { Haptics.selection(); Media.playPause(); transportInvoked("playPause") }
    function next(): void { Haptics.selection(); Media.next(); transportInvoked("next") }
    function seekTo(seconds: var): void { Media.seek(seconds); transportInvoked("seek") }

    height: compact ? compactHeight : expandedHeight
    Behavior on height { SpringBehavior { preset: Motion.snappy } }
    clip: true

    Material {
        anchors.fill: parent
        source: root.backdropSource
        kind: "regular"
        radius: Theme.radius.banner
        tint: Qt.rgba(0.08, 0.08, 0.10, ShellState.darkMode ? 0.55 : 0.40)
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.banner
        color: "transparent"
        border.width: 0.5
        border.color: Theme.veil.cardEdge
    }

    // ---- art + titles (tap: open the player)
    Rectangle {
        id: art
        x: root.pad
        y: root.compact ? (root.compactHeight - height) / 2 : root.pad
        width: root.artSize
        height: width
        radius: 10
        color: Theme.veil.appTile
        clip: true
        // Cover art of the playing track (MPRIS mpris:artUrl). Local files go through
        // the shell's image provider (regular files, size capped, off the GUI thread),
        // remote art is fetched by Qt, any other scheme is dropped. Same rules as the
        // Control Center media module.
        function artSource(url: var): var {
            if (!url)
                return ""
            if (url.indexOf("file://") === 0) {
                try {
                    return "image://tessera/file/art?path=" + encodeURIComponent(decodeURIComponent(url.substring(7)))
                } catch (e) {
                    return ""   // malformed escape
                }
            }
            return /^https?:\/\//.test(url) ? url : ""
        }
        Image {
            id: artImage
            objectName: "lockMediaArt"
            anchors.fill: parent
            asynchronous: true
            source: Media.hasPlayer ? art.artSource(Media.artUrl) : ""
            sourceSize: Qt.size(112, 112)
            fillMode: Image.PreserveAspectCrop
            visible: status === Image.Ready
        }
        Icon {
            anchors.centerIn: parent
            name: "audio-x-generic-symbolic"
            size: 24
            color: Theme.onWallpaper
            visible: artImage.status !== Image.Ready
        }
    }
    Column {
        id: titles
        anchors.left: art.right
        anchors.leftMargin: 12
        anchors.right: root.compact ? playCompact.left : output.left
        anchors.rightMargin: Theme.spacing.s
        anchors.verticalCenter: art.verticalCenter
        ShellText {
            objectName: "lockMediaTitle"
            width: parent.width
            text: Media.title
            elide: Text.ElideRight
            font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
            color: Theme.onWallpaper
        }
        ShellText {
            objectName: "lockMediaArtist"
            width: parent.width
            text: Media.artist
            elide: Text.ElideRight
            font: Theme.subheadline
            color: Theme.onWallpaperSecondary
        }
    }
    // Art and titles: tap opens the player's app.
    Item {
        objectName: "lockMediaInfo"
        x: art.x
        y: art.y
        width: titles.x + titles.width - x
        height: art.height
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: root.openRequested()
        }
    }

    // ---- "Play on" (top right, expanded only)
    Rectangle {
        id: output
        objectName: "lockMediaOutput"
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Play on")
        Accessible.onPressAction: root.outputRequested()
        visible: !root.compact
        x: root.width - root.pad - width
        y: root.pad
        width: root.outputSize
        height: width
        radius: width / 2
        color: outputTap.pressed ? Theme.veil.pill : "transparent"
        Image {
            anchors.centerIn: parent
            width: 20
            height: 20
            source: "qrc:/qt/qml/Tessera/LockScreen/assets/cast.svg"
            sourceSize: Qt.size(40, 40)
            opacity: 0.85
        }
        TapHandler {
            id: outputTap
            margin: 8
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: { Haptics.selection(); root.outputRequested() }
        }
    }

    // ---- compact play button
    Item {
        id: playCompact
        // The visible play button is always `lockMediaPlay`.
        objectName: root.compact ? "lockMediaPlay" : "lockMediaPlayCompact"
        visible: root.compact
        anchors.right: parent.right
        anchors.rightMargin: Theme.spacing.s
        anchors.verticalCenter: art.verticalCenter
        width: root.hitSize + 4
        height: width
        opacity: compactTap.pressed ? 0.5 : 1
        Icon {
            anchors.centerIn: parent
            name: Media.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
            size: 24
            color: Theme.onWallpaper
        }
        TapHandler { id: compactTap; onTapped: root.playPause() }
    }

    // ---- scrubber
    Item {
        id: scrubber
        objectName: "lockMediaScrubber"
        Accessible.role: Accessible.Slider
        Accessible.name: qsTr("Playback position, %1 of %2").arg(root.format(root.shownPosition)).arg(root.format(Media.length))
        visible: !root.compact
        x: root.pad
        y: root.pad + 56 + 6
        width: root.width - 2 * root.pad
        height: 20   // touch band around the 6 pt track
        readonly property real trackHeight: root.scrubbing ? 10 : 6
        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: scrubber.trackHeight
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.20)
            Behavior on height { SpringBehavior { preset: Motion.snappy } }
            Rectangle {
                objectName: "lockMediaFill"
                width: Math.max(parent.height, parent.width * root.fraction)
                height: parent.height
                radius: parent.radius
                color: Qt.rgba(1, 1, 1, 0.80)
            }
        }
        DragHandler {
            id: scrubDrag
            target: null
            yAxis.enabled: false
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onCentroidChanged: {
                if (active && Media.length > 0)
                    root._scrubPosition = Motion.clamp(centroid.position.x / scrubber.width, 0, 1) * Media.length
            }
            onActiveChanged: {
                if (active)
                    root._scrubPosition = Media.position
                else
                    root.seekTo(root._scrubPosition)
            }
        }
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: (point) => {
                if (Media.length > 0)
                    root.seekTo(Motion.clamp(point.position.x / scrubber.width, 0, 1) * Media.length)
            }
        }
    }
    ShellText {
        objectName: "lockMediaElapsed"
        visible: !root.compact
        x: root.pad
        y: scrubber.y + scrubber.height - 2
        text: root.format(root.shownPosition)
        font.family: Theme.caption1.family
        font.pixelSize: Theme.caption1.pixelSize
        font.features: { "tnum": 1 }
        color: Theme.onWallpaperSecondary
    }
    ShellText {
        objectName: "lockMediaRemaining"
        visible: !root.compact
        anchors.right: parent.right
        anchors.rightMargin: root.pad
        y: scrubber.y + scrubber.height - 2
        text: "-" + root.format(Media.length - root.shownPosition)
        font.family: Theme.caption1.family
        font.pixelSize: Theme.caption1.pixelSize
        font.features: { "tnum": 1 }
        color: Theme.onWallpaperSecondary
    }

    // ---- transport
    Row {
        id: transport
        objectName: "lockMediaTransport"
        visible: !root.compact
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.expandedHeight - root.hitSize - 6
        spacing: 28
        Repeater {
            // previous, play/pause, next (a fixed model: the delegates are not rebuilt on play/pause)
            model: ["lockMediaPrevious", "lockMediaPlay", "lockMediaNext"]
            delegate: Item {
                id: key
                required property string modelData
                required property int index
                readonly property bool usable: index === 1 || Media.backend === "mock"
                                               || (index === 0 ? Media.canGoPrevious : Media.canGoNext)
                objectName: index === 1 && root.compact ? "lockMediaPlayFull" : modelData
                Accessible.role: Accessible.Button
                Accessible.name: index === 0 ? qsTr("Previous") : index === 2 ? qsTr("Next")
                               : Media.playing ? qsTr("Pause") : qsTr("Play")
                Accessible.onPressAction: if (usable) { index === 0 ? root.previous() : index === 2 ? root.next() : root.playPause() }
                width: root.hitSize
                height: root.hitSize
                opacity: !usable ? 0.35 : keyTap.pressed ? 0.5 : 1
                Icon {
                    anchors.centerIn: parent
                    name: key.index === 0 ? "media-skip-backward-symbolic"
                        : key.index === 2 ? "media-skip-forward-symbolic"
                        : Media.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                    size: key.index === 1 ? 34 : 28
                    color: Theme.onWallpaper
                }
                TapHandler {
                    id: keyTap
                    enabled: key.usable
                    onTapped: key.index === 0 ? root.previous() : key.index === 1 ? root.playPause() : root.next()
                }
            }
        }
    }
}
