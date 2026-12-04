// Tessera.Voice / VoiceOverlay: Vera's face. A glowing orb at the bottom that listens (and reacts to
// the microphone level), the live transcript above it, then the answer on a Material card. Tap the
// orb to ask again, tap outside / swipe down / swipe home to dismiss. Mounted by the shell in slot
// "voice" (z 45: above apps and the lock screen, below banners, Control Center and the power menu).
// The controller (VeraController) holds the logic; this file is only the view.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    objectName: "voiceOverlay"

    readonly property alias controller: vera
    readonly property string phase: vera.phase
    readonly property bool shown: ShellState.voiceOpen
    // Smoothed 0..1 presence (spring), drives every fade and slide.
    readonly property real presence: Motion.clamp(presenceSpring.value, 0, 1)

    // Local tokens (core has none for this layer).
    readonly property color scrimColor: Qt.rgba(0, 0, 0, 0.38)
    readonly property real sideMargin: Theme.margin
    readonly property real orbBottom: Theme.homeIndicatorHeight + 8   // gap under the orb, above the screen edge
    readonly property real edgeStrip: 24                              // bottom strip left to the home gesture
    readonly property real buttonHeight: Theme.minTouchTarget

    visible: presence > 0.001
    anchors.fill: parent

    VeraController {
        id: vera
        objectName: "veraController"
        Component.onCompleted: Registry.registerObject("Vera", vera)
    }

    SpringValue { id: presenceSpring; preset: Motion.smooth }
    onShownChanged: {
        if (ShellState.reduceMotion || Motion.instantAnimations)
            presenceSpring.snapTo(shown ? 1 : 0)
        else
            presenceSpring.animateTo(shown ? 1 : 0)
    }
    Component.onCompleted: presenceSpring.snapTo(shown ? 1 : 0)

    // ---------------------------------------------------------------- scrim and dismissal
    Rectangle {
        objectName: "veraScrim"
        anchors.fill: parent
        color: root.scrimColor
        opacity: root.presence
    }
    Item {
        anchors.fill: parent
        anchors.bottomMargin: root.edgeStrip
        enabled: root.shown
        DragHandler {
            id: swipe
            target: null
            xAxis.enabled: false
            onTranslationChanged: {
                if (active && translation.y > 56)
                    vera.close(false)
            }
        }
        MouseArea {
            id: outside
            objectName: "veraOutside"
            anchors.fill: parent
            onClicked: vera.close(false)
        }
    }

    // ---------------------------------------------------------------- transcript and card
    readonly property bool hasOffer: vera.offer !== null && vera.offer !== undefined
    readonly property bool showCard: vera.phase === "reply" || vera.phase === "error"
    readonly property real slide: ShellState.reduceMotion ? 0 : (1 - root.presence) * 36

    Column {
        id: stack
        objectName: "veraStack"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: orbItem.top
        anchors.bottomMargin: -12
        width: parent.width - 2 * root.sideMargin
        spacing: Theme.spacing.m
        opacity: root.presence
        transform: Translate { y: root.slide }

        // what Vera heard
        ShellText {
            id: transcriptText
            objectName: "veraTranscript"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 4
            textStyle: root.showCard ? "subheadline" : "title3"
            emphasized: !root.showCard
            color: root.showCard ? Theme.onWallpaperSecondary : Theme.onWallpaper
            style: Text.Outline
            styleColor: Qt.rgba(0, 0, 0, 0)
            text: vera.phase === "listening" && vera.transcript.length === 0 ? qsTr("Listening…")
                : vera.transcript.length > 0 ? (root.showCard ? "“" + vera.transcript + "”" : vera.transcript) : ""
            visible: text.length > 0
        }

        // the answer
        Item {
            id: card
            objectName: "veraCard"
            width: parent.width
            height: cardContent.implicitHeight + 2 * Theme.cellPadding
            visible: root.showCard
            opacity: root.showCard ? 1 : 0

            Material {
                id: cardMaterial
                anchors.fill: parent
                kind: "regular"
                radius: Theme.radius.xlarge
            }
            MouseArea { anchors.fill: parent }   // taps on the card do not dismiss

            Column {
                id: cardContent
                x: Theme.cellPadding
                y: Theme.cellPadding
                width: parent.width - 2 * Theme.cellPadding
                spacing: Theme.spacing.s

                ShellText {
                    objectName: "veraReply"
                    width: parent.width
                    wrapMode: Text.Wrap
                    textStyle: "body"
                    emphasized: true
                    color: cardMaterial.vibrant.label
                    text: vera.phase === "error" ? vera.errorText : vera.reply
                    elide: Text.ElideNone
                }
                ShellText {
                    objectName: "veraNote"
                    width: parent.width
                    wrapMode: Text.Wrap
                    textStyle: "footnote"
                    color: cardMaterial.vibrant.secondaryLabel
                    text: vera.note
                    visible: text.length > 0
                    elide: Text.ElideNone
                }
                Row {
                    spacing: Theme.spacing.s
                    visible: root.hasOffer || vera.action.length > 0
                    VeraButton {
                        id: offerButton
                        objectName: "veraOffer"
                        visible: root.hasOffer
                        text: vera.offer ? vera.offer.label : ""
                        onClicked: vera.run({ intent: "search", query: vera.offer.query })
                    }
                    VeraButton {
                        id: actionButton
                        objectName: vera.action === "unlock" ? "veraUnlock" : vera.action === "dismiss" ? "veraDismiss" : "veraSettings"
                        visible: vera.action.length > 0
                        text: vera.action === "unlock" ? qsTr("Unlock") : vera.action === "dismiss" ? qsTr("Dismiss") : qsTr("Settings")
                        prominent: vera.action !== "settings"
                        onClicked: {
                            if (vera.action === "unlock")
                                vera.unlockTapped()
                            else if (vera.action === "dismiss")
                                vera.close(false)
                            else
                                root.openSettings()
                        }
                    }
                }
            }
        }
    }

    function openSettings(): void {
        const id = VoiceActions.appFor(["settings"], "x-scheme-handler/tessera-settings")
        vera.close(false)
        if (id.length > 0) {
            ShellState.beginLaunch(id, Qt.rect(Theme.screenWidth / 2 - 30, Theme.screenHeight - 150, 60, 60))
            AppModel.launchWithUrl(id, "tessera-settings:vera")
        }
    }

    // ---------------------------------------------------------------- the orb (also the mic button)
    Item {
        id: orbItem
        objectName: "veraMic"
        width: 120
        height: 120
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.orbBottom
        opacity: root.presence

        VeraOrb {
            anchors.fill: parent
            phase: vera.phase === "reply" && !root.shown ? "idle" : vera.phase
            level: VoiceEngine.state === "listening" ? VoiceEngine.level : 0
        }
        MouseArea {
            objectName: "veraMicTap"
            anchors.centerIn: parent
            width: Math.max(parent.width * 0.7, Theme.minTouchTarget)
            height: width
            enabled: root.shown
            onClicked: vera.micTapped()
        }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Vera, tap to speak")
    }
}
