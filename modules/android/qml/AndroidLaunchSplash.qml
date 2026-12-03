// AndroidLaunchSplash — covers the app area while an Android app waits for the
// Android session to boot (docs/specs/android.md 3.1). Shell slot "android",
// inside the underlay above the app windows; status bar and home indicator stay
// above it. Hides when the app's window maps, on the home gesture or lock; a
// failed launch shows "Android apps unavailable" and the reason for a moment.
// Never a silent wait: while Android boots the bar fills (Android.startPercent,
// an estimate from the last boot) under "Starting Android…" / "Loading
// Android…"; installing the store on its first launch and opening the app show
// their own line over a moving thumb.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "androidLaunchSplashLayer"

    // Package shown ("" = none): the pending launch, or a failed one while its error is up.
    readonly property string packageName: _failedPackage !== "" ? _failedPackage : Android.pendingLaunch
    readonly property bool failed: _failedPackage !== ""
    property string failureText: ""
    property int failureHoldMs: 2500
    readonly property bool shown: packageName !== "" && !ShellState.locked
    readonly property var appInfo: Android.apps.find(a => a.packageName === packageName) || ({})
    readonly property string label: appInfo.label || packageName
    // The store is installed into Android the first time it is opened.
    readonly property bool installing: !failed && packageName === Android.storePackageName
                                       && Android.storeState === "installing"
                                       && (Android.state === "running" || Android.state === "starting")
    readonly property string statusLine: failed ? "Android apps unavailable"
                                       : installing && Android.state === "running" ? "Installing " + label + "…"
                                       : Android.state === "running" ? "Opening " + label + "…"
                                       : Android.state === "starting" ? (Android.startMessage !== "" ? Android.startMessage : "Starting Android…")
                                       : Android.statusText
    // The bar shows how far the boot is; afterwards (installing, opening) a thumb keeps moving.
    readonly property bool determinate: !failed && Android.state === "starting"
    readonly property real progress: determinate ? Android.startPercent / 100 : 0
    onProgressChanged: fill.animateTo(progress)
    onDeterminateChanged: if (!determinate) fill.snapTo(0)
    property string _failedPackage: ""

    function clearFailure() {
        failHold.stop()
        _failedPackage = ""
        failureText = ""
    }

    onShownChanged: appear.animateTo(shown ? 1 : 0)

    Connections {
        target: Android
        function onLaunchFailed(packageName, message) {
            root._failedPackage = packageName
            root.failureText = message
            failHold.restart()
            Haptics.notification(Haptics.Error)
        }
    }
    Connections {
        target: ShellState
        // Going home gives up on the window, not on the boot: a later launch is instant.
        function onHomeRequested() {
            Android.cancelPendingLaunch()
            root.clearFailure()
        }
    }
    Timer {
        id: failHold
        interval: root.failureHoldMs
        onTriggered: root.clearFailure()
    }

    SpringValue {
        id: appear
        objectName: "androidSplashAppear"
        preset: root.shown ? Motion.appLaunch : Motion.appClose
        value: 0
    }

    Rectangle {
        id: card
        objectName: "androidLaunchSplash"
        x: Theme.appArea.x
        y: Theme.appArea.y
        width: Theme.appArea.width
        height: Theme.appArea.height
        color: Theme.background
        visible: appear.value > 0.01
        opacity: Motion.clamp(appear.value, 0, 1)
        scale: Motion.reduced ? 1 : 0.94 + 0.06 * Motion.clamp(appear.value, 0, 1.2)

        // Taps while waiting must not reach the home screen underneath.
        MouseArea {
            anchors.fill: parent
            objectName: "androidSplashTouchBlocker"
        }

        Column {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Theme.spacing.s
            width: parent.width - 2 * Theme.margin
            spacing: Theme.spacing.m

            AppIcon {
                objectName: "androidSplashIcon"
                anchors.horizontalCenter: parent.horizontalCenter
                source: root.appInfo.iconSource || ""
                size: Theme.iconSize.app
            }
            ShellText {
                objectName: "androidSplashLabel"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textStyle: "headline"
                text: root.label
            }
            ShellText {
                objectName: "androidSplashStatus"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textStyle: "subheadline"
                color: root.failed ? Theme.destructive : Theme.secondaryLabel
                text: root.statusLine
            }
            ShellText {
                objectName: "androidSplashDetail"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textStyle: "footnote"
                color: Theme.secondaryLabel
                wrapMode: Text.Wrap
                visible: root.failed && root.failureText !== ""
                text: root.failureText
            }

            // Boot progress (a bar that fills), then a short thumb springing between the ends.
            Rectangle {
                id: track
                objectName: "androidSplashProgress"
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.round(card.width * 0.4)
                height: Theme.spacing.xs
                radius: height / 2
                color: Theme.fill
                visible: !root.failed

                Rectangle {
                    objectName: "androidSplashProgressFill"
                    visible: root.determinate
                    width: Math.max(height, track.width * Motion.clamp(fill.value, 0, 1))
                    height: track.height
                    radius: height / 2
                    color: Theme.accent
                }
                Rectangle {
                    objectName: "androidSplashProgressThumb"
                    visible: !root.determinate
                    width: track.width * 0.3
                    height: track.height
                    radius: height / 2
                    color: Theme.accent
                    x: Motion.reduced ? (track.width - width) / 2 : sweep.value * (track.width - width)
                    opacity: Motion.reduced ? 0.4 + 0.6 * sweep.value : 1
                }
            }
        }
    }

    SpringValue {
        id: fill
        objectName: "androidSplashFill"
        preset: Motion.smooth
        value: 0
    }
    SpringValue {
        id: sweep
        preset: Motion.smooth
        value: 0
        // Bounce between the ends while the card is up.
        onRunningChanged: if (!running && card.visible && !root.failed) animateTo(target > 0.5 ? 0 : 1)
    }
    Connections {
        target: card
        function onVisibleChanged() {
            if (card.visible)
                sweep.animateTo(sweep.value > 0.5 ? 0 : 1)
        }
    }
}
