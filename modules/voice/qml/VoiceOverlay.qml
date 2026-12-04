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

    // Sizes, times and colours: VeraTokens.
    readonly property real sideMargin: VeraTokens.sideMargin
    readonly property real edgeStrip: VeraTokens.edgeStrip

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
        color: VeraTokens.scrim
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
                if (active && translation.y > VeraTokens.swipeDismiss)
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
    readonly property bool showCard: vera.phase === "reply" || vera.phase === "error" || (vera.phase === "listening" && vera.reply.length > 0)
    readonly property real slide: ShellState.reduceMotion ? 0 : (1 - root.presence) * VeraTokens.slideDistance

    Column {
        id: stack
        objectName: "veraStack"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: orbItem.top
        anchors.bottomMargin: VeraTokens.cardOverlap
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

        // how to reach the power menu while Vera is up
        ShellText {
            objectName: "veraHint"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textStyle: "footnote"
            color: Theme.onWallpaperSecondary
            text: qsTr("Hold power and volume up to power off")
            visible: vera.source === "button" && (vera.phase === "listening" || vera.phase === "error")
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
                        objectName: "veraOffer"
                        visible: root.hasOffer
                        text: vera.offer ? vera.offer.label : ""
                        onClicked: vera.run({ intent: "search", query: vera.offer.query })
                    }
                    // Yes / No (confirm), Snooze / Stop (alarm), Stop (timer), Unlock, Settings
                    VeraButton {
                        objectName: "veraYes"
                        visible: vera.action === "confirm"
                        prominent: true
                        text: qsTr("Yes")
                        onClicked: vera.confirmTapped()
                    }
                    VeraButton {
                        objectName: "veraNo"
                        visible: vera.action === "confirm"
                        text: qsTr("No")
                        onClicked: vera.declineTapped()
                    }
                    VeraButton {
                        objectName: "veraSnooze"
                        visible: vera.action === "ring"
                        text: qsTr("Snooze")
                        onClicked: vera.snoozeTapped()
                    }
                    VeraButton {
                        objectName: "veraDismiss"
                        visible: vera.action === "ring" || vera.action === "dismiss"
                        prominent: true
                        text: vera.action === "ring" ? qsTr("Stop") : qsTr("Dismiss")
                        onClicked: vera.close(false)
                    }
                    VeraButton {
                        objectName: "veraUnlock"
                        visible: vera.action === "unlock"
                        prominent: true
                        text: qsTr("Unlock")
                        onClicked: vera.unlockTapped()
                    }
                    VeraButton {
                        objectName: "veraSettings"
                        visible: vera.action === "settings"
                        text: qsTr("Settings")
                        onClicked: root.openSettings()
                    }
                }
            }
        }
    }

    // Settings opens through the controller, so a locked phone asks to unlock first.
    function openSettings(): void {
        vera.run({ intent: "settings" })
    }

    // ---------------------------------------------------------------- the orb (also the mic button)
    Item {
        id: orbItem
        objectName: "veraMic"
        width: VeraTokens.orbSize
        height: VeraTokens.orbSize
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: VeraTokens.orbBottomGap
        opacity: root.presence

        VeraOrb {
            anchors.fill: parent
            phase: vera.phase === "reply" && !root.shown ? "idle" : vera.phase
            level: VoiceEngine.state === "listening" ? VoiceEngine.level : 0
        }
        MouseArea {
            objectName: "veraMicTap"
            anchors.centerIn: parent
            width: VeraTokens.micTarget
            height: width
            enabled: root.shown
            onClicked: vera.micTapped()
        }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Vera, tap to speak")
    }
}
