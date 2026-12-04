// CCMedia — now-playing module (Media service / MPRIS).
import QtQuick
import Tessera.Core
import Tessera.Services
import QtQuick.Effects

Item {
    id: root
    property real radius: Theme.radius.widget

    readonly property bool active: Media.hasPlayer
    readonly property real _pad: CCStyle.mediaPadding

    // Image source for an MPRIS artUrl. Local art goes through the shell's image
    // provider (regular files only, size capped, loaded off the GUI thread); the
    // file URL is percent-decoded first (players escape spaces and non-ASCII), the
    // provider gets a plain path. Remote art (http/https) is fetched by Qt
    // asynchronously; any other scheme is dropped.
    function artSource(url: var): var {
        if (!url)
            return ""
        if (url.indexOf("file://") === 0) {
            let path = ""
            try {
                path = decodeURIComponent(url.substring(7))
            } catch (e) {
                return "" // malformed escape
            }
            return "image://tessera/file/art?path=" + encodeURIComponent(path)
        }
        return /^https?:\/\//.test(url) ? url : ""
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: Theme.tileOff
    }

    // Artwork / placeholder: 48 pt, radius 10, top-left (spec 4.7).
    Rectangle {
        id: art
        objectName: "ccMediaArtBox"
        x: root._pad; y: root._pad
        width: CCStyle.mediaArt; height: CCStyle.mediaArt
        radius: CCStyle.mediaArtRadius
        color: Theme.dimmer
        clip: true
        Image {
            id: artImage
            objectName: "ccMediaArt"
            anchors.fill: parent
            asynchronous: true
            source: root.active ? root.artSource(Media.artUrl) : ""
            sourceSize: Qt.size(2 * CCStyle.mediaArt, 2 * CCStyle.mediaArt)
            fillMode: Image.PreserveAspectCrop
            visible: status === Image.Ready
        }
        Icon {
            anchors.centerIn: parent
            name: "audio-x-generic-symbolic"
            size: Theme.iconSize.small
            color: Theme.onWallpaperSecondary
            visible: artImage.status !== Image.Ready
        }
    }

    // One line that scrolls when it does not fit: waits 1.5 s, scrolls, waits,
    // scrolls back. Both edges fade over 8 pt while it overflows (GL only; the
    // software renderer clips hard).
    component Marquee: Item {
        id: mq
        property alias text: label.text
        property alias font: label.font
        property alias color: label.color
        property alias label: label
        readonly property real overflow: Math.max(0, label.implicitWidth - width)
        readonly property bool scrolling: overflow > 0 && root.visible && ShellState.ccOpen
        height: label.implicitHeight
        clip: true
        layer.enabled: overflow > 0 && GraphicsInfo.api !== GraphicsInfo.Software
                       && GraphicsInfo.api !== GraphicsInfo.Unknown
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fadeMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        Item {
            id: fadeMask
            anchors.fill: parent
            visible: false
            layer.enabled: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: Math.min(0.5, CCStyle.marqueeFade / Math.max(1, mq.width)); color: "black" }
                    GradientStop { position: 1 - Math.min(0.5, CCStyle.marqueeFade / Math.max(1, mq.width)); color: "black" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
        ShellText {
            id: label
            width: mq.overflow > 0 ? implicitWidth : mq.width
            elide: Text.ElideNone
            SequentialAnimation on x {
                running: mq.scrolling
                loops: Animation.Infinite
                onRunningChanged: if (!running) label.x = 0
                PauseAnimation { duration: CCStyle.marqueePauseMs }
                NumberAnimation { to: -mq.overflow; duration: Math.max(600, mq.overflow * 30); easing.type: Easing.InOutSine }
                PauseAnimation { duration: CCStyle.marqueePauseMs }
                NumberAnimation { to: 0; duration: Math.max(600, mq.overflow * 30); easing.type: Easing.InOutSine }
            }
        }
    }

    // Title and artist under the artwork, one line each.
    Column {
        id: texts
        x: root._pad
        y: art.y + art.height + CCStyle.mediaTextGap
        width: root.width - 2 * root._pad
        spacing: 0
        Marquee {
            id: titleBox
            objectName: "mediaTitleBox"
            width: parent.width
            label.objectName: "mediaTitle"
            text: root.active ? Media.title : qsTr("Not Playing")
            font.family: Theme.subheadline.family
            font.pixelSize: Theme.subheadline.pixelSize
            font.weight: Font.DemiBold
            color: Theme.onWallpaper
        }
        Marquee {
            width: parent.width
            label.objectName: "mediaArtist"
            visible: text.length > 0
            text: root.active ? Media.artist : ""
            font: Theme.footnote
            color: Theme.onWallpaperSecondary
        }
    }

    // Transport: previous / play-pause / next, evenly spread, 18 pt above the
    // bottom. Nothing playing: 30 % and inert.
    Item {
        id: transport
        objectName: "mediaTransport"
        x: root._pad
        width: root.width - 2 * root._pad
        height: CCStyle.mediaTransportHit
        y: root.height - CCStyle.mediaTransportBottom - height / 2 - CCStyle.mediaPlayGlyph / 2
        enabled: root.active
        opacity: root.active ? 1 : CCStyle.mediaInertOpacity

        component Transport: CCTile {
            width: CCStyle.mediaTransportHit; height: CCStyle.mediaTransportHit; circle: true
            inactiveColor: "transparent"
            glyphSize: CCStyle.mediaSkipGlyph
            pressedScale: 0.85
            opacity: dimmed ? 0.4 : 1
        }

        Transport {
            objectName: "mediaPrevious"
            x: 0
            icon: "media-skip-backward-symbolic"
            dimmed: root.active && !Media.canGoPrevious
            onClicked: Media.previous()
        }
        Transport {
            objectName: "mediaPlayPause"
            x: (transport.width - width) / 2
            icon: Media.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
            glyphSize: CCStyle.mediaPlayGlyph
            onClicked: Media.playPause()
        }
        Transport {
            objectName: "mediaNext"
            x: transport.width - width
            icon: "media-skip-forward-symbolic"
            dimmed: root.active && !Media.canGoNext
            onClicked: Media.next()
        }
    }
}
