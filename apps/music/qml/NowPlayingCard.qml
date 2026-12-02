import QtQuick
import QtQuick.Shapes
import Tessera.Kit
import TesseraApp.Music
import "Art.js" as Art

// Now Playing: a full-window, always-dark card coloured from the artwork. One progress spring `p`
// (0 = collapsed into the mini player, 1 = open) drives everything: the card's top edge travels
// from the mini player to y 10, the mini artwork morphs into the big artwork, the rest fades in
// over p 0.3..1, and the app content behind scales to 0.94 and dims (MusicContent reads `progress`).
//
// * open() / close(): taps, no momentum: (0.50, 1.0).
// * A downward pan anywhere on the card (not on the sliders; buttons hand the gesture over after
//   10 pt) drags it 1:1; release past 120 pt or faster than 500 pt/s closes with (0.50, 0.80) and the
//   finger's velocity, otherwise it springs back with (0.40, 0.90).
// * The mini player drives beginDrag / dragTopTo / endDrag: the card's top edge follows the finger.
// * Queue and lyrics panes morph the artwork into a 64 pt header (second spring `paneProgress`).
Item {
    id: root
    objectName: "nowPlaying"

    property Item miniPlayer                 // MiniPlayer: capsule + art, where the card collapses to
    property bool presented: false           // open (or opening); false once a close starts
    property bool dragging: false
    property string pane: ""                 // "" | "queue" | "lyrics"
    readonly property bool showQueue: pane === "queue"
    readonly property bool showLyrics: pane === "lyrics"
    readonly property real progress: ps.value
    readonly property real paneProgress: qs.value
    readonly property alias card: card
    readonly property real openY: 10
    property real closedY: height - 140      // top of the mini player, refreshed when a gesture starts
    property rect artFrom: Qt.rect(20, 8, 36, 36)   // the mini artwork, in card coordinates at p = 0
    readonly property real cardY: closedY + (openY - closedY) * ps.value + _over
    property real _over: 0                   // rubber band above the open position

    visible: ps.value > 0.001 || dragging || presented

    // Springs (local media tokens; see docs/core-requests/kit-music.md).
    readonly property var tapSpring: ({ response: 0.50, dampingFraction: 1.0 })
    readonly property var flickSpring: ({ response: 0.50, dampingFraction: 0.80 })
    readonly property var backSpring: ({ response: 0.40, dampingFraction: 0.90 })

    function syncOrigin() {
        if (!miniPlayer || !miniPlayer.capsule)
            return
        const c = miniPlayer.capsule.mapToItem(root, 0, 0)
        closedY = c.y
        const a = miniPlayer.art.mapToItem(root, 0, 0)
        artFrom = Qt.rect(a.x, a.y - c.y, miniPlayer.art.width, miniPlayer.art.height)
    }
    function open() {
        syncOrigin()
        presented = true
        dragging = false
        _over = 0
        ps.preset = tapSpring
        ps.animateTo(1, 0)
    }
    function close() {
        if (!presented && !dragging)
            return
        presented = false
        dragging = false
        _over = 0
        menu.menu.dismiss()
        outputMenu.shown = false
        ps.preset = tapSpring
        ps.animateTo(0, 0)
    }
    function togglePane(name) {
        pane = pane === name ? "" : name
        qs.animateTo(pane === "" ? 0 : 1, 0)
        KitHaptics.selection()
    }

    // ---- gesture API (card body and mini player)
    readonly property real travel: Math.max(1, closedY - openY)
    function beginDrag() {
        if (!presented)
            syncOrigin()
        dragging = true
        ps.stop()
        _over = 0
    }
    // The card's top edge at window y `top` (1:1 with the finger).
    function dragTopTo(top) {
        let p = (closedY - top) / travel
        if (p > 1) {
            _over = -KitMotion.rubberBand((p - 1) * travel, height, 0.55)
            p = 1
        } else {
            _over = 0
        }
        ps.snapTo(Math.max(0, p))
    }
    // vy: finger velocity in pt/s (positive = down). fromMini: the gesture started on the mini player.
    function endDrag(vy, fromMini) {
        dragging = false
        _over = 0
        const vp = -vy / travel
        if (fromMini) {
            const projected = KitMotion.project(ps.value * travel, -vy, 0.998) / travel
            if (projected > 0.35 || vy < -500) {
                presented = true
                ps.preset = flickSpring
                ps.animateTo(1, vp)
            } else {
                presented = false
                ps.preset = tapSpring
                ps.animateTo(0, vp)
            }
            return
        }
        const moved = (1 - ps.value) * travel
        if (moved > 120 || vy > 500) {
            presented = false
            menu.menu.dismiss()
            outputMenu.shown = false
            ps.preset = flickSpring
            ps.animateTo(0, vp)
        } else {
            presented = true
            ps.preset = backSpring
            ps.animateTo(1, vp)
        }
    }

    KitSpring { id: ps; value: 0; epsilon: 0.0005 }
    KitSpring { id: qs; value: 0; epsilon: 0.0005; preset: KitMotion.smooth }
    onPresentedChanged: if (!presented && pane !== "") { pane = ""; qs.animateTo(0, 0) }

    // ---- colours from the artwork (always dark)
    readonly property var artColors: ArtPalette.colors(Player.current.art ?? "", Art.hue(Player.current.seed ?? ""))
    readonly property color primary: artColors[0]
    readonly property color secondary: artColors[1]

    // ---- the card
    Item {
        id: card
        objectName: "nowPlayingCard"
        y: root.cardY
        width: root.width
        height: root.height - root.openY
        readonly property real fade: KitMotion.clamp((root.progress - 0.3) / 0.7, 0, 1)

        // Dark, art-coloured background with rounded top corners (the bottom runs off the window).
        Item {
            id: bg
            objectName: "npBackground"
            anchors.fill: parent
            anchors.bottomMargin: -24
            opacity: KitMotion.clamp(root.progress / 0.15, 0, 1)
            clip: true
            property color topColor: root.primary
            property color bottomColor: root.secondary
            Behavior on topColor { ColorAnimation { duration: 600 } }
            Behavior on bottomColor { ColorAnimation { duration: 600 } }
            Rectangle {
                anchors.fill: parent
                radius: 12
                gradient: Gradient {
                    GradientStop { position: 0; color: bg.topColor }
                    GradientStop { position: 1; color: Qt.darker(bg.bottomColor, 1.35) }
                }
            }
            // Two large soft blobs; they drift slowly while playing on the GL renderer.
            Repeater {
                model: 2
                Shape {
                    id: blob
                    required property int index
                    readonly property real r: card.width * (index === 0 ? 0.75 : 0.65)
                    property real phase: 0
                    x: (index === 0 ? -0.25 : 0.45) * card.width + Math.sin(phase * 2 * Math.PI) * 30
                    y: (index === 0 ? 0.12 : 0.52) * card.height + Math.cos(phase * 2 * Math.PI) * 40
                    width: r * 2
                    height: r * 2
                    opacity: 0.55
                    NumberAnimation on phase {
                        from: 0; to: 1
                        duration: 20000 + blob.index * 4000
                        loops: Animation.Infinite
                        running: root.visible && Player.playing && !KitSettings.reduceMotion
                                 && GraphicsInfo.api !== GraphicsInfo.Software
                    }
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: blob.r; centerY: blob.r; centerRadius: blob.r
                            focalX: blob.r; focalY: blob.r
                            GradientStop { position: 0; color: Qt.lighter(blob.index === 0 ? bg.bottomColor : bg.topColor, 1.25) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        PathAngleArc { centerX: blob.r; centerY: blob.r; radiusX: blob.r; radiusY: blob.r; startAngle: 0; sweepAngle: 360 }
                    }
                }
            }
        }

        // Swallow touches: nothing below reacts while the card is up.
        MouseArea { anchors.fill: parent; enabled: root.presented }

        // Grabber: tap closes.
        Item {
            objectName: "grabber"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: 80
            height: 24
            opacity: card.fade
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                width: 36
                height: 5
                radius: 2.5
                color: Qt.rgba(1, 1, 1, 0.4)
            }
            MouseArea { anchors.fill: parent; onClicked: root.close() }
        }

        // ---- layout (card coordinates), built from the bottom up so smaller windows still fit
        readonly property real bottomCentre: height - KitTheme.safeBottom - 8 - 22
        readonly property real volumeCentre: bottomCentre - 86
        readonly property real transportCentre: volumeCentre - 61
        readonly property real scrubCentre: transportCentre - 96
        readonly property real titleTop: scrubCentre - 28 - 52
        readonly property real bigSize: Math.max(120, Math.min(width - 56, titleTop - 28 - 52))
        readonly property rect bigRect: Qt.rect((width - bigSize) / 2, 52, bigSize, bigSize)
        readonly property rect headerRect: Qt.rect(28, 40, 64, 64)
        readonly property real paneTop: 120
        readonly property real paneBottom: scrubCentre - 22 - 12

        // ---- artwork (morphs mini -> big -> header)
        Item {
            id: artBox
            objectName: "bigArt"
            readonly property rect target: Qt.rect(card.bigRect.x + (card.headerRect.x - card.bigRect.x) * root.paneProgress,
                                                   card.bigRect.y + (card.headerRect.y - card.bigRect.y) * root.paneProgress,
                                                   card.bigRect.width + (card.headerRect.width - card.bigRect.width) * root.paneProgress,
                                                   card.bigRect.height + (card.headerRect.height - card.bigRect.height) * root.paneProgress)
            readonly property real p: KitMotion.clamp(root.progress, 0, 1.05)
            x: root.artFrom.x + (target.x - root.artFrom.x) * p
            y: root.artFrom.y + (target.y - root.artFrom.y) * p
            width: root.artFrom.width + (target.width - root.artFrom.width) * p
            height: root.artFrom.height + (target.height - root.artFrom.height) * p
            // Paused: 0.82 about its centre (only while big).
            property real pauseScale: Player.playing ? 1 : 0.82
            Behavior on pauseScale { KitSpringBehavior { preset: ({ response: 0.45, dampingFraction: 0.72 }) } }
            scale: 1 + (pauseScale - 1) * KitMotion.clamp(root.progress, 0, 1) * (1 - root.paneProgress)

            CoverArt {
                id: prevArt
                anchors.fill: parent
                radius: bigArt.radius
                opacity: 0
                visible: opacity > 0.01
            }
            CoverArt {
                id: bigArt
                objectName: "bigArtImage"
                anchors.fill: parent
                radius: 8 + ((12 + (8 - 12) * root.paneProgress) - 8) * KitMotion.clamp(root.progress, 0, 1)
                raised: root.progress > 0.6 && root.paneProgress < 0.5 && artBox.width > 150
                source: Player.current.art ?? ""
                seed: Player.current.seed ?? ""
                property real swap: 1
                scale: 0.98 + 0.02 * swap
            }
            // Track change: the art is replaced in place, a short cross-fade with 0.98 -> 1.0.
            property string _src: ""
            property string _seed: ""
            Connections {
                target: Player
                function onCurrentChanged() {
                    const src = Player.current.art ?? "", seed = Player.current.seed ?? ""
                    if (src === artBox._src && seed === artBox._seed)
                        return
                    if (root.visible && artBox._seed !== "") {
                        prevArt.source = artBox._src
                        prevArt.seed = artBox._seed
                        prevFade.restart()
                        swapS.snapTo(0)
                        swapS.animateTo(1, 0)
                    }
                    artBox._src = src
                    artBox._seed = seed
                }
            }
            Component.onCompleted: { _src = Player.current.art ?? ""; _seed = Player.current.seed ?? "" }
            NumberAnimation { id: prevFade; target: prevArt; property: "opacity"; from: 1; to: 0; duration: 250 }
            KitSpring { id: swapS; value: 1; preset: KitMotion.smooth; epsilon: 0.0005; onValueChanged: bigArt.swap = value }
        }

        // ---- title, artist, more (fade with p; hidden while a pane shows the header instead)
        Item {
            id: info
            x: 28
            y: card.titleTop
            width: card.width - 56
            height: 52
            opacity: card.fade * (1 - root.paneProgress)
            visible: opacity > 0.01
            Column {
                width: parent.width - 28 - 12
                KitText {
                    objectName: "npTitle"
                    width: parent.width
                    text: Player.current.title ?? ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                    color: "white"
                    elide: Text.ElideRight
                }
                KitText {
                    objectName: "npArtist"
                    width: parent.width
                    text: Player.current.artist ?? ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 20
                    color: Qt.rgba(1, 1, 1, 0.6)
                    elide: Text.ElideRight
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Chrome.showArtist(Player.current.albumArtist ?? "")
                    }
                }
            }
            CircleButton {
                id: moreButton
                objectName: "moreButton"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                glyph: "ellipsis"
                accessibleName: "More"
                onClicked: menu.openFor(Player.current, moreButton, width / 2, height)
            }
        }

        // ---- queue / lyrics header (the artwork sits at its left)
        Item {
            id: header
            objectName: "queueHeader"
            x: 28 + 64 + 12
            y: 40
            width: card.width - x - 28
            height: 64
            opacity: KitMotion.clamp(root.paneProgress * 1.4 - 0.4, 0, 1) * card.fade
            visible: opacity > 0.01
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                KitText {
                    objectName: "headerTitle"
                    width: parent.width
                    text: Player.current.title ?? ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: "white"
                    elide: Text.ElideRight
                }
                KitText {
                    width: parent.width
                    text: Player.current.artist ?? ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 15
                    color: Qt.rgba(1, 1, 1, 0.6)
                    elide: Text.ElideRight
                }
            }
        }

        // ---- queue pane
        QueuePane {
            id: queuePane
            objectName: "queuePane"
            x: 0
            y: card.paneTop
            width: card.width
            height: card.paneBottom - card.paneTop
            opacity: root.showQueue ? root.paneProgress * card.fade : 0
            visible: opacity > 0.01
            enabled: root.showQueue
        }

        // ---- lyrics pane (no lyrics yet: placeholder)
        Item {
            id: lyricsPane
            objectName: "lyricsPane"
            x: 28
            y: card.paneTop
            width: card.width - 56
            height: card.paneBottom - card.paneTop
            opacity: root.showLyrics ? root.paneProgress * card.fade : 0
            visible: opacity > 0.01
            Column {
                id: lyricsEmpty
                objectName: "lyricsEmpty"
                anchors.centerIn: parent
                width: parent.width
                spacing: 10
                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    glyph: "lyrics"
                    size: 40
                    strokeWidth: 1.6
                    color: Qt.rgba(1, 1, 1, 0.4)
                }
                KitText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "No lyrics for this song"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: Qt.rgba(1, 1, 1, 0.6)
                }
                KitText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Put a .lrc file with the same name next to the song to see lyrics here."
                    font: KitTheme.footnote
                    color: Qt.rgba(1, 1, 1, 0.4)
                }
            }
        }

        // ---- scrubber + times
        Item {
            id: scrubBlock
            x: 28
            width: card.width - 56
            y: card.scrubCentre - 22
            height: 60
            opacity: card.fade
            MediaSlider {
                id: scrubber
                objectName: "scrubber"
                accessibleName: qsTr("Playback position")
                width: parent.width
                height: 44
                value: Player.duration > 0 ? Player.position / Player.duration : 0
                onReleased: (v) => Player.seek(v * Player.duration)
            }
            readonly property real shownMs: scrubber.shownValue * Player.duration
            readonly property real labelY: 22 + 6 + scrubber.track.height / 2 + (scrubber.dragging ? 4 : 0)
            KitText {
                objectName: "elapsedLabel"
                y: scrubBlock.labelY
                text: Library.formatDuration(scrubBlock.shownMs)
                font.family: KitTheme.fontFamily
                font.pixelSize: 12
                font.features: { "tnum": 1 }
                color: scrubber.dragging ? "white" : Qt.rgba(1, 1, 1, 0.6)
                Behavior on y { KitSpringBehavior { preset: KitMotion.snappy } }
            }
            KitText {
                objectName: "remainingLabel"
                anchors.right: parent.right
                y: scrubBlock.labelY
                text: "−" + Library.formatDuration(Math.max(0, Player.duration - scrubBlock.shownMs))
                font.family: KitTheme.fontFamily
                font.pixelSize: 12
                font.features: { "tnum": 1 }
                color: scrubber.dragging ? "white" : Qt.rgba(1, 1, 1, 0.6)
                Behavior on y { KitSpringBehavior { preset: KitMotion.snappy } }
            }
        }

        // ---- transport
        Item {
            id: transport
            objectName: "transport"
            width: card.width
            height: 72
            y: card.transportCentre - 36
            opacity: card.fade
            TransportButton {
                objectName: "prevButton"
                x: card.width / 2 - 100 - width / 2
                glyph: "prev"
                size: 34
                accessibleName: "Previous track"
                onClicked: Player.previous()
            }
            TransportButton {
                objectName: "playPauseButton"
                x: card.width / 2 - width / 2
                glyph: Player.playing ? "pause" : "play"
                size: 44
                accessibleName: Player.playing ? "Pause" : "Play"
                onClicked: Player.toggle()
            }
            TransportButton {
                objectName: "nextButton"
                x: card.width / 2 + 100 - width / 2
                glyph: "next"
                size: 34
                enabled: Player.hasNext
                accessibleName: "Next track"
                onClicked: Player.next()
            }
        }

        // ---- volume
        Item {
            id: volumeRow
            x: 28
            width: card.width - 56
            height: 44
            y: card.volumeCentre - 22
            opacity: card.fade
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                glyph: "volume-off"
                size: 14
                color: Qt.rgba(1, 1, 1, 0.6)
            }
            MediaSlider {
                objectName: "volumeSlider"
                accessibleName: qsTr("Volume")
                x: 24
                width: parent.width - 48
                height: 44
                value: Player.volume
                onMoved: (v) => Player.volume = v
            }
            Glyph {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                glyph: "volume-high"
                size: 14
                color: Qt.rgba(1, 1, 1, 0.6)
            }
        }

        // ---- bottom row: Lyrics, Play on, Queue
        Item {
            id: bottomRow
            objectName: "bottomRow"
            width: card.width
            height: 44
            y: card.bottomCentre - 22
            opacity: card.fade
            PaneToggle {
                objectName: "lyricsToggle"
                x: card.width / 2 - 100 - width / 2
                glyph: "lyrics"
                active: root.showLyrics
                accessibleName: "Lyrics"
                onClicked: root.togglePane("lyrics")
            }
            PaneToggle {
                objectName: "outputButton"
                x: card.width / 2 - width / 2
                glyph: "output"
                active: outputMenu.shown
                accessibleName: "Play on"
                onClicked: { outputMenu.shown = !outputMenu.shown; KitHaptics.selection() }
            }
            PaneToggle {
                objectName: "queueToggle"
                x: card.width / 2 + 100 - width / 2
                glyph: "queue"
                active: root.showQueue
                accessibleName: "Queue"
                onClicked: root.togglePane("queue")
            }
        }

        // ---- Play on: only this phone until the shell exposes audio outputs (core request).
        Item {
            id: outputMenu
            objectName: "outputMenu"
            property bool shown: false
            anchors.fill: parent
            visible: outS.value > 0.01
            KitSpring { id: outS; value: 0; preset: KitMotion.snappy; epsilon: 0.0005 }
            onShownChanged: outS.animateTo(shown ? 1 : 0, 0)
            MouseArea { anchors.fill: parent; onClicked: outputMenu.shown = false }
            Rectangle {
                width: 220
                height: 52
                radius: 14
                x: (card.width - width) / 2
                y: card.bottomCentre - 22 - 12 - height + (1 - outS.value) * 12
                opacity: outS.value
                color: Qt.rgba(0.14, 0.14, 0.16, 0.96)
                Glyph { x: 14; anchors.verticalCenter: parent.verticalCenter; glyph: "volume-high"; size: 20; color: "white" }
                KitText {
                    x: 46
                    anchors.verticalCenter: parent.verticalCenter
                    text: "This Phone"
                    color: "white"
                    font: KitTheme.body
                }
                KitIcon {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    name: "check"
                    size: 18
                    color: "white"
                }
            }
        }

        TrackMenu {
            id: menu
            anchors.fill: parent
        }
    }

    // ---- dismiss: drag the card down from anywhere (sliders keep their own drags)
    DragHandler {
        id: dismissDrag
        objectName: "npDismissDrag"
        target: null
        xAxis.enabled: false
        enabled: root.presented && !root.dragging || dismissDrag.active
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType | PointerHandler.ApprovesTakeOverByAnything
        property real lastY: 0
        property real lastT: 0
        property real vy: 0
        onActiveChanged: {
            if (active) {
                root.beginDrag()
                lastY = 0
                lastT = Date.now()
                vy = 0
            } else if (root.dragging) {
                root.endDrag(Date.now() - lastT > 100 ? 0 : vy, false)
            }
        }
        onTranslationChanged: {
            if (!active)
                return
            const now = Date.now()
            const dt = now - lastT
            if (dt > 0) {
                vy = vy * 0.4 + 0.6 * (translation.y - lastY) / dt * 1000
                lastY = translation.y
                lastT = now
            }
            root.dragTopTo(root.openY + translation.y)
        }
    }
    // The queue list hands a pull-down at its top over to the card.
    Connections {
        target: queuePane
        function onPullDown(dy) {
            if (!root.dragging)
                root.beginDrag()
            root.dragTopTo(root.openY + dy)
        }
        function onPullReleased(vy) {
            if (root.dragging)
                root.endDrag(vy, false)
        }
    }

    // ---- small local controls
    component CircleButton: Item {
        id: cb
        property string glyph
        property string accessibleName
        signal clicked()
        width: 44
        height: 44
        Accessible.role: Accessible.Button
        Accessible.name: accessibleName
        Rectangle {
            anchors.centerIn: parent
            width: 28
            height: 28
            radius: 14
            color: Qt.rgba(1, 1, 1, cbTouch.pressed ? 0.25 : 0.15)
        }
        Glyph {
            anchors.centerIn: parent
            glyph: cb.glyph
            size: 18
            color: "white"
        }
        MouseArea { id: cbTouch; anchors.fill: parent; onClicked: cb.clicked() }
    }
    component TransportButton: Item {
        id: tb
        property string glyph
        property real size: 34
        property string accessibleName
        signal clicked()
        width: 72
        height: 72
        opacity: enabled ? 1 : 0.35
        Accessible.role: Accessible.Button
        Accessible.name: accessibleName
        Rectangle {
            anchors.centerIn: parent
            width: 72
            height: 72
            radius: 36
            color: "white"
            opacity: tbTouch.pressed ? 0.12 : 0
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        }
        Item {
            anchors.centerIn: parent
            width: tb.size
            height: tb.size
            property real pressScale: tbTouch.pressed ? 0.85 : 1
            Behavior on pressScale { KitSpringBehavior { preset: KitMotion.snappy } }
            scale: pressScale * (0.6 + 0.4 * swapS2.value)
            opacity: KitMotion.clamp(swapS2.value, 0, 1)
            Glyph {
                anchors.centerIn: parent
                glyph: tb.glyph
                size: tb.size
                color: "white"
            }
        }
        // Glyph swap (play <-> pause): cross-fade + scale 0.6 -> 1.0.
        KitSpring { id: swapS2; value: 1; preset: KitMotion.snappy; epsilon: 0.0005 }
        onGlyphChanged: { swapS2.snapTo(0); swapS2.animateTo(1, 0) }
        MouseArea {
            id: tbTouch
            anchors.fill: parent
            enabled: tb.enabled
            onClicked: tb.clicked()
            onDoubleClicked: tb.clicked()
        }
    }
    component PaneToggle: Item {
        id: pt
        property string glyph
        property bool active: false
        property string accessibleName
        signal clicked()
        width: 44
        height: 44
        Accessible.role: Accessible.Button
        Accessible.name: accessibleName
        Rectangle {
            anchors.centerIn: parent
            width: 44
            height: 30
            radius: 15
            color: "white"
            opacity: pt.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        }
        Glyph {
            anchors.centerIn: parent
            glyph: pt.glyph
            size: 22
            color: pt.active ? "black" : Qt.rgba(1, 1, 1, ptTouch.pressed ? 0.5 : 0.8)
        }
        MouseArea { id: ptTouch; anchors.fill: parent; onClicked: pt.clicked() }
    }
}
