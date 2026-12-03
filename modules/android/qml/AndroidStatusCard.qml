// AndroidStatusCard — Android apps status, first-time setup and session control
// (docs/specs/android.md section 5) as an inset grouped card, for in-shell
// surfaces (App Library row, setup assistant). Out-of-process UI uses the same
// flow through org.tessera.Android1 (AndroidClient).
//
//   AndroidStatusCard { width: parent.width }
import QtQuick
import Tessera.Core

Rectangle {
    id: root
    objectName: "androidStatusCardRoot"
    // Paint the grouped page background around the card (stand-alone use, screenshots).
    property bool fillBackground: false
    readonly property string androidState: Android.state
    readonly property bool canSetUp: androidState === "not-installed" || (androidState === "error" && !Android.installed)

    implicitWidth: Theme.screenWidth
    implicitHeight: card.height + 2 * Theme.spacing.l
    color: fillBackground ? Theme.groupedBackground : "transparent"

    function detailText() {
        switch (androidState) {
        case "unsupported": return Android.errorMessage
        case "not-installed": return Android.bundled
                ? "Run Android apps next to your other apps. The Android system is part of this phone’s software: setting it up takes a moment and needs no download."
                : "Run Android apps next to your other apps. Setup needs about 3 GB of free space and a network connection."
        case "installing": return Android.setupPercent + " %"
        case "stopped":
        case "starting":
        case "running": return Android.appCount === 1 ? "1 Android app" : Android.appCount + " Android apps"
        default: return ""
        }
    }

    Rectangle {
        id: card
        objectName: "androidStatusCard"
        x: Theme.insetMargin
        y: Theme.spacing.l
        width: root.width - 2 * Theme.insetMargin
        height: content.height + 2 * Theme.cellPadding
        radius: Theme.radius.medium
        color: Theme.secondaryGroupedBackground

        Column {
            id: content
            x: Theme.cellPadding
            y: Theme.cellPadding
            width: card.width - 2 * Theme.cellPadding
            spacing: Theme.spacing.s

            ShellText {
                width: parent.width
                textStyle: "headline"
                text: "Android apps"
            }
            ShellText {
                objectName: "androidStatusText"
                width: parent.width
                textStyle: "subheadline"
                wrapMode: Text.Wrap
                color: root.androidState === "error" ? Theme.destructive : Theme.secondaryLabel
                text: Android.statusText
            }
            ShellText {
                objectName: "androidStatusDetail"
                width: parent.width
                textStyle: "footnote"
                wrapMode: Text.Wrap
                color: Theme.secondaryLabel
                visible: text !== ""
                text: root.detailText()
            }

            Rectangle {
                id: track
                objectName: "androidSetupProgress"
                width: parent.width
                height: Theme.spacing.xs
                radius: height / 2
                color: Theme.fill
                visible: root.androidState === "installing"

                Rectangle {
                    objectName: "androidSetupProgressFill"
                    height: parent.height
                    radius: height / 2
                    color: Theme.accent
                    width: Math.max(height, track.width * Motion.clamp(Android.setupPercent / 100, 0, 1))
                    Behavior on width { SpringBehavior { preset: Motion.smooth } }
                }
            }

            // Air above the buttons, only when there are any.
            Item {
                width: 1
                height: Theme.spacing.xs
                visible: root.androidState !== "unsupported" && root.androidState !== "installing"
            }

            AndroidButton {
                objectName: "androidSetupVanilla"
                width: parent.width
                visible: root.canSetUp
                text: "Set up Android"
                onClicked: Android.setup("vanilla")
            }
            AndroidButton {
                objectName: "androidSetupGapps"
                width: parent.width
                visible: root.canSetUp
                primary: false
                text: "Set up with Google services"
                onClicked: Android.setup("gapps")
            }
            AndroidButton {
                objectName: "androidRetry"
                width: parent.width
                visible: root.androidState === "error" && Android.installed
                text: "Try again"
                onClicked: Android.startSession()
            }
            AndroidButton {
                objectName: "androidSessionButton"
                width: parent.width
                visible: root.androidState === "stopped" || root.androidState === "running" || root.androidState === "starting"
                enabled: root.androidState !== "starting"
                primary: root.androidState === "stopped"
                text: root.androidState === "stopped" ? "Start Android" : "Stop Android"
                onClicked: root.androidState === "stopped" ? Android.startSession() : Android.stopSession()
            }
        }
    }
}
