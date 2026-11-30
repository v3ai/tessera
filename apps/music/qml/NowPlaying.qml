import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Art.js" as Art
import "Sections.js" as Sections

// The full player: a large sheet. Big art that shrinks while paused, scrubber, transport, volume,
// shuffle / repeat and the queue. Open with `open()`.
Item {
    id: root
    property bool showQueue: false
    readonly property alias sheet: sheet
    readonly property bool presented: sheet.presented
    function open() { sheet.present("large") }
    function close() { sheet.dismiss() }

    Sheet {
        id: sheet
        objectName: "nowPlaying"
        anchors.fill: parent
        detents: ["large"]
        backgroundColor: Qt.hsla(Art.hue(Player.current.seed ?? ""), KitTheme.dark ? 0.30 : 0.55,
                                 KitTheme.dark ? 0.11 : 0.94, 1)
        onDismissed: root.showQueue = false

        Item {
            id: page
            anchors.fill: parent

            // ---- bottom controls (anchored from the bottom edge up)
            Row {
                id: bottomRow
                objectName: "bottomRow"
                anchors.bottom: parent.bottom
                anchors.bottomMargin: KitTheme.safeBottom + 8
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 36
                GlyphButton {
                    objectName: "shuffleToggle"
                    glyph: "shuffle"
                    size: 24
                    highlighted: Player.shuffle
                    onClicked: { Player.shuffle = !Player.shuffle; KitHaptics.selection() }
                }
                GlyphButton {
                    objectName: "queueToggle"
                    glyph: "queue"
                    size: 24
                    highlighted: root.showQueue
                    onClicked: { root.showQueue = !root.showQueue; KitHaptics.selection() }
                }
                GlyphButton {
                    objectName: "repeatToggle"
                    glyph: Player.repeat === 2 ? "repeat-one" : "repeat"
                    size: 24
                    highlighted: Player.repeat > 0
                    onClicked: { Player.cycleRepeat(); KitHaptics.selection() }
                }
            }
            Item {
                id: volumeRow
                anchors.bottom: bottomRow.top
                anchors.bottomMargin: 14
                x: 28
                width: parent.width - 56
                height: 36
                Glyph {
                    id: volLow
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: Player.volume <= 0.001 ? "volume-off" : "volume-low"
                    size: 20
                    color: KitTheme.secondaryLabel
                }
                Slider {
                    objectName: "volumeSlider"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 32
                    width: parent.width - 64
                    from: 0
                    to: 1
                    tint: KitTheme.secondaryLabel
                    value: Player.volume
                    onMoved: Player.volume = value
                }
                Glyph {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "volume-high"
                    size: 20
                    color: KitTheme.secondaryLabel
                }
            }
            Row {
                id: transport
                anchors.bottom: volumeRow.top
                anchors.bottomMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 28
                GlyphButton {
                    objectName: "prevButton"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 64
                    height: 64
                    glyph: "prev"
                    size: 34
                    onClicked: Player.previous()
                }
                GlyphButton {
                    objectName: "playPauseButton"
                    width: 76
                    height: 76
                    glyph: Player.playing ? "pause" : "play"
                    size: 46
                    onClicked: Player.toggle()
                }
                GlyphButton {
                    objectName: "nextButton"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 64
                    height: 64
                    glyph: "next"
                    size: 34
                    enabled: Player.hasNext
                    onClicked: Player.next()
                }
            }
            Scrubber {
                id: scrubber
                objectName: "scrubber"
                anchors.bottom: transport.top
                anchors.bottomMargin: 10
                x: 28
                width: parent.width - 56
                duration: Player.duration
                position: Player.position
                onSeekRequested: (ms) => Player.seek(ms)
            }

            // ---- title row
            Item {
                id: info
                anchors.bottom: scrubber.top
                anchors.bottomMargin: 6
                x: 28
                width: parent.width - 56
                height: 52
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 48
                    spacing: 1
                    KitText {
                        objectName: "npTitle"
                        width: parent.width
                        text: Player.current.title ?? ""
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 21
                        font.weight: Font.Bold
                    }
                    KitText {
                        objectName: "npArtist"
                        width: parent.width
                        text: Player.current.artist ?? ""
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 18
                        color: KitTheme.pink
                    }
                }
                GlyphButton {
                    id: moreButton
                    objectName: "moreButton"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    glyph: "ellipsis"
                    size: 28
                    color: KitTheme.label
                    onClicked: menu.openFor(Player.current, moreButton, width / 2, height)
                }
            }

            // ---- art (or the queue)
            Item {
                id: stage
                x: 0
                y: 4
                width: parent.width
                height: info.y - 4 - 6

                CoverArt {
                    id: bigArt
                    objectName: "bigArt"
                    readonly property real full: Math.min(stage.width - 56, stage.height - 16)
                    anchors.centerIn: parent
                    width: full
                    height: full
                    radius: KitTheme.radius.large
                    raised: true
                    source: Player.current.art ?? ""
                    seed: Player.current.seed ?? ""
                    scale: Player.playing ? 1 : 0.8
                    opacity: root.showQueue ? 0 : 1
                    visible: opacity > 0.01
                    Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                    Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
                }

                Item {
                    id: queuePane
                    objectName: "queuePane"
                    anchors.fill: parent
                    opacity: root.showQueue ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }

                    KitText {
                        x: 28
                        y: 4
                        text: Player.upNext.length > 0 ? "Playing Next" : "Queue is empty"
                        font: KitTheme.headline
                    }
                    KitText {
                        visible: Player.upNext.length > 0
                        anchors.right: parent.right
                        anchors.rightMargin: 28
                        y: 4
                        text: "Clear"
                        color: KitTheme.pink
                        font: KitTheme.callout
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -10
                            onClicked: Player.clearUpNext()
                        }
                    }
                    ListView {
                        id: queueList
                        objectName: "queueList"
                        x: 0
                        y: 34
                        width: parent.width
                        height: parent.height - 34
                        clip: true
                        model: Player.upNext
                        boundsBehavior: Flickable.DragAndOvershootBounds
                        delegate: SwipeActions {
                            id: qrow
                            required property var modelData
                            required property int index
                            width: queueList.width
                            background: sheet.backgroundColor
                            actions: [{ name: "remove", text: "Remove", color: KitTheme.red }]
                            onTriggered: Player.removeUpNext(index)
                            MediaRow {
                                objectName: "queueRow"
                                x: 12
                                width: queueList.width - 24
                                artSize: 44
                                implicitHeight: 60
                                title: qrow.modelData.title
                                subtitle: qrow.modelData.artist
                                art: qrow.modelData.art
                                seed: qrow.modelData.seed
                                value: Library.formatDuration(qrow.modelData.duration)
                                showSeparator: false
                                onClicked: Player.jumpToUpNext(qrow.index)
                            }
                        }
                    }
                }
            }

            TrackMenu {
                id: menu
                anchors.fill: parent
            }
        }
    }
}
