// CCMedia — now-playing module (Media service / MPRIS).
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    readonly property bool active: Media.hasPlayer
    readonly property real _pad: Theme.spacing.l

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
            anchors.fill: parent
            // Local art goes through the shell's image provider (regular files only, size capped,
            // loaded off the GUI thread). Remote art (http/https) is fetched by Qt asynchronously.
            asynchronous: true
            source: !root.active || Media.artUrl.length === 0 ? ""
                    : Media.artUrl.indexOf("file://") === 0
                      ? "image://tessera/file/art?path=" + encodeURIComponent(Media.artUrl.substring(7))
                      : (/^https?:\/\//.test(Media.artUrl) ? Media.artUrl : "")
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
