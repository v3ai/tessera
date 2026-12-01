// CCMedia — now-playing module (Media service / MPRIS).
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    readonly property bool active: Media.hasPlayer
    readonly property real _pad: Theme.spacing.l

    // Image source for an MPRIS artUrl. Local art goes through the shell's image
    // provider (regular files only, size capped, loaded off the GUI thread); the
    // file URL is percent-decoded first (players escape spaces and non-ASCII), the
    // provider gets a plain path. Remote art (http/https) is fetched by Qt
    // asynchronously; any other scheme is dropped.
    function artSource(url) {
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
        radius: Theme.radius.widget
        color: Theme.tileOff
    }

    // Art / placeholder
    Rectangle {
        id: art
        x: root._pad; y: root._pad
        width: 44; height: 44
        radius: Theme.radius.medium
        color: Theme.dimmer
        clip: true
        Image {
            id: artImage
            objectName: "ccMediaArt"
            anchors.fill: parent
            asynchronous: true
            source: root.active ? root.artSource(Media.artUrl) : ""
            sourceSize: Qt.size(88, 88)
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

    Column {
        anchors.left: art.right
        anchors.leftMargin: Theme.spacing.s
        anchors.right: parent.right
        anchors.rightMargin: root._pad
        anchors.verticalCenter: art.verticalCenter
        spacing: 1
        // Title: marquee when it does not fit.
        Item {
            id: titleBox
            width: parent.width
            height: titleText.implicitHeight
            clip: true
            readonly property real overflow: Math.max(0, titleText.implicitWidth - width)
            ShellText {
                id: titleText
                objectName: "mediaTitle"
                width: titleBox.overflow > 0 ? implicitWidth : titleBox.width
                text: root.active ? Media.title : "Not Playing"
                font: Theme.subheadline
                color: Theme.onWallpaper
                elide: Text.ElideNone
                SequentialAnimation on x {
                    running: titleBox.overflow > 0 && root.visible && ShellState.ccOpen
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) titleText.x = 0
                    PauseAnimation { duration: 1200 }
                    NumberAnimation { to: -titleBox.overflow; duration: Math.max(600, titleBox.overflow * 30); easing.type: Easing.InOutSine }
                    PauseAnimation { duration: 1200 }
                    NumberAnimation { to: 0; duration: Math.max(600, titleBox.overflow * 30); easing.type: Easing.InOutSine }
                }
            }
        }
        ShellText {
            objectName: "mediaArtist"
            width: parent.width
            text: root.active ? Media.artist : ""
            visible: text.length > 0
            font: Theme.caption1
            color: Theme.onWallpaperSecondary
        }
    }

    // Scrubber (read-only position)
    Rectangle {
        id: bar
        objectName: "mediaProgress"
        x: root._pad
        y: art.y + art.height + Theme.spacing.m
        width: root.width - 2 * root._pad
        height: 4
        radius: 2
        color: Theme.tileOff
        opacity: root.active ? 1 : 0.4
        Rectangle {
            width: Media.length > 0 ? parent.width * Motion.clamp(Media.position / Media.length, 0, 1) : 0
            height: parent.height
            radius: 2
            color: Theme.onWallpaper
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.spacing.m
        spacing: Theme.spacing.xs
        opacity: root.active ? 1 : 0.4

        component Transport: CCTile {
            width: 44; height: 44; circle: true
            inactiveColor: "transparent"
            dimmed: !root.active
            glyphSize: Theme.iconSize.small
            pressedScale: 0.85
        }

        Transport {
            objectName: "mediaPrevious"
            icon: "media-skip-backward-symbolic"
            dimmed: !root.active || !Media.canGoPrevious
            onClicked: Media.previous()
        }
        Transport {
            objectName: "mediaPlayPause"
            icon: Media.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
            glyphSize: Theme.iconSize.medium
            onClicked: Media.playPause()
        }
        Transport {
            objectName: "mediaNext"
            icon: "media-skip-forward-symbolic"
            dimmed: !root.active || !Media.canGoNext
            onClicked: Media.next()
        }
    }
}
