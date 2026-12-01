// Tessera.LockScreen / LockScreen - date and big clock, notifications stacked
// from the bottom, flashlight/camera buttons, swipe up anywhere to unlock.
//
// Gesture: a full-screen upward drag moves the whole lock layer 1:1 (rubber
// band when pulled down); on release the projected travel decides between
// unlocking (the layer flies off on a spring that inherits the finger
// velocity) and springing back. With a passcode the same drag cross-fades to
// the keypad instead; the layer leaves only after the code is right.
//
// ShellState.lockProgress follows the layer (0 covering .. 1 gone) so the
// wallpaper can zoom the home screen into place. `locked` flips to false once
// the layer has left, so that zoom is not cut short.
import QtQuick
import Tessera.Core
import Tessera.Services
import Tessera.Wallpaper
import Tessera.Notifications

Item {
    id: root

    // The layer is still on screen while it flies away after a successful unlock.
    property bool exiting: false
    // Keypad is up (passcode mode only).
    property bool padOpen: false
    // 0..1 keypad cross-fade (finger driven while dragging).
    readonly property real padShown: pad.value
    // How far the layer is lifted, px (0 = resting, height = gone).
    readonly property real lift: layerLift.value
    // App to open right after the next successful unlock (camera button).
    property string pendingAppId: ""
    // Notification action to send after the next successful unlock.
    property var pendingAction: null
    readonly property real travel: height * 0.4

    // The camera button fired (after the unlock, if one is needed).
    signal cameraRequested()

    visible: ShellState.locked || exiting

    // ------------------------------------------------------------ state ---
    SpringValue {
        id: layerLift
        preset: Motion.snappy
        onValueChanged: {
            ShellState.lockProgress = Motion.clamp(value / Math.max(1, root.height), 0, 1)
            if (root.exiting && value >= root.height)
                root._finishUnlock()
        }
    }
    SpringValue { id: pad; preset: Motion.snappy }

    function _resetState() {
        exiting = false
        padOpen = false
        layerLift.snapTo(0)
        pad.snapTo(0)
        keypad.clear()
        pendingAction = null
        // Failures and lockout deliberately survive a re-lock; only a correct code clears them.
    }

    function openPad(velocity) {
        padOpen = true
        pad.animateTo(1, velocity === undefined ? 0 : velocity / travel)
        layerLift.animateTo(0)
    }
    function closePad() {
        padOpen = false
        keypad.clear()
        pendingAppId = ""
        pendingAction = null
        pad.animateTo(0)
        layerLift.animateTo(0)
    }

    // Unlock now: the layer leaves on a spring, then `locked` turns false.
    function unlock(velocity) {
        if (exiting || !ShellState.locked)
            return
        exiting = true
        layerLift.animateTo(height + 80, velocity === undefined ? 0 : velocity)
    }
    function _finishUnlock() {
        exiting = false
        const app = pendingAppId
        const action = pendingAction
        pendingAppId = ""
        pendingAction = null
        padOpen = false
        ShellState.locked = false
        ShellState.lockProgress = 0
        layerLift.snapTo(0)
        pad.snapTo(0)
        keypad.clear()
        if (app.length > 0)
            AppModel.launch(app)
        if (action)
            NotificationStore.invokeAction(action.id, action.key)
    }

    // Swipe-up entry point: with a passcode the keypad comes first.
    function requestUnlock(velocity) {
        if (LockAuth.passcodeSet)
            openPad(velocity)
        else
            unlock(velocity)
    }

    function _cameraAppId() {
        // Exact id / name first, then a Camera-named app; never an arbitrary search hit.
        const hits = AppModel.search("camera", 12)
        let best = ""
        for (let i = 0; i < hits.length; ++i) {
            const id = String(hits[i].appId).toLowerCase()
            const name = String(hits[i].name).toLowerCase()
            if (id === "camera" || id.endsWith(".camera") || name === "camera")
                return hits[i].appId
            if (best === "" && (name.indexOf("camera") >= 0 || id.indexOf("camera") >= 0))
                best = hits[i].appId
        }
        return best
    }
    function openCamera() {
        Haptics.impact(Haptics.Medium)
        cameraRequested()
        pendingAppId = _cameraAppId()
        requestUnlock(0)
    }
    function toggleFlashlight() {
        if (!Flashlight.available)
            return
        Flashlight.on = !Flashlight.on
    }

    Connections {
        target: ShellState
        function onLockedChanged() {
            if (ShellState.locked)
                root._resetState()
        }
        function onScreenOnChanged() {
            // A blanked screen forgets a half-typed code.
            if (!ShellState.screenOn && root.padOpen && !root.exiting)
                root.closePad()
        }
    }
    Connections {
        target: LockAuth
        function onVerified(ok) {
            if (!root.padOpen)
                return
            if (ok) {
                Haptics.notification(Haptics.Success)
                root.unlock(0)
            } else {
                keypad.reject()
            }
        }
        function onPasscodeSetChanged() {
            if (!LockAuth.passcodeSet && root.padOpen)
                root.closePad()
        }
    }

    // ------------------------------------------------------------ layer ---
    Item {
        id: layer
        objectName: "lockLayer"
        width: parent.width
        height: parent.height
        y: -root.lift

        Wallpaper {
            anchors.fill: parent
            variant: "lock"
        }

        // Legibility scrims for the white clock and cards on any wallpaper.
        Rectangle {
            anchors.top: parent.top
            width: parent.width
            height: 300
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, ShellState.darkMode ? 0.42 : 0.26) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 320
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, ShellState.darkMode ? 0.5 : 0.3) }
            }
        }
        // Extra veil behind the keypad, and in dark mode generally.
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: (ShellState.darkMode ? 0.12 : 0) + 0.38 * root.padShown
        }

        // Swallow touches so nothing underneath reacts while locked.
        MouseArea { anchors.fill: parent }

        // With the keypad up, a downward drag anywhere (keys keep their taps) hands
        // the screen back: the pad follows the finger and either leaves or springs back.
        // Sits above the touch swallower but below the keys.
        Item {
            anchors.fill: parent
            DragHandler {
                id: dismissDrag
                objectName: "padDismissDrag"
                target: null
                xAxis.enabled: false
                enabled: root.padOpen && !root.exiting
                dragThreshold: Theme.edge.dragThreshold
                property real _dy: 0
                onTranslationChanged: {
                    if (!active)
                        return
                    const d = Math.max(0, translation.y)
                    _dy = d
                    pad.snapTo(1 - Motion.clamp(d / (root.travel * 0.9), 0, 1))
                    layerLift.snapTo(-Motion.rubberBand(d, root.height * 0.08))
                }
                onActiveChanged: {
                    if (active) {
                        pad.stop()
                        layerLift.stop()
                        return
                    }
                    const d = _dy
                    const v = centroid.velocity.y
                    if (Motion.project(d, v) > root.travel * 0.5 && d > 48) {
                        root.closePad()
                    } else {
                        pad.animateTo(1, -v / root.travel)
                        layerLift.animateTo(0)
                    }
                }
            }
        }

        // ---- date + clock
        Column {
            id: clockBlock
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.safeArea.top + 30 - 36 * root.padShown
            spacing: -6
            opacity: 1 - root.padShown
            visible: opacity > 0.01
            ShellText {
                objectName: "lockDate"
                anchors.horizontalCenter: parent.horizontalCenter
                text: Clock.longDate
                font: Theme.lockDate
                color: Theme.onWallpaperSecondary
            }
            ShellText {
                objectName: "lockClock"
                anchors.horizontalCenter: parent.horizontalCenter
                text: Clock.time
                font: Theme.lockClock
                color: Theme.onWallpaper
            }
        }

        // ---- notifications, stacked from the bottom edge upwards
        LockScreenNotifications {
            id: notifications
            objectName: "lockNotifications"
            x: 0
            width: parent.width
            readonly property real listTop: clockBlock.y + clockBlock.height + Theme.spacing.m
            readonly property real avail: layer.height - 128 - listTop - (mediaCard.visible ? mediaCard.height + Theme.spacing.m : 0)
            height: Math.min(contentHeight, avail)
            y: layer.height - 128 - height
            opacity: 1 - root.padShown
            visible: opacity > 0.01 && count > 0
            interactive: contentHeight > avail
            // Acting on a notification needs the same authentication as unlocking.
            onLockedActionRequested: (id, key) => {
                if (LockAuth.passcodeSet) {
                    root.pendingAction = { id: id, key: key }
                    root.requestUnlock(0)
                } else {
                    NotificationStore.invokeAction(id, key)
                }
            }
        }

        // ---- now playing, sits on top of the notification stack
        Rectangle {
            id: mediaCard
            objectName: "lockMedia"
            x: Theme.margin
            width: layer.width - 2 * Theme.margin
            height: 72
            y: (notifications.visible ? notifications.y - Theme.spacing.m : layer.height - 128) - height
            radius: Theme.radius.large
            color: Qt.rgba(0.1, 0.1, 0.12, ShellState.darkMode ? 0.55 : 0.4)
            border.width: 0.5
            border.color: Qt.rgba(1, 1, 1, 0.16)
            opacity: 1 - root.padShown
            visible: Media.hasPlayer && opacity > 0.01

            Rectangle {
                id: art
                x: Theme.spacing.m
                anchors.verticalCenter: parent.verticalCenter
                width: 46
                height: 46
                radius: Theme.radius.small
                color: Qt.rgba(1, 1, 1, 0.18)
                clip: true
                // Cover art of the playing track (MPRIS mpris:artUrl). Local files go through
                // the shell's image provider (regular files, size capped, off the GUI thread),
                // remote art is fetched by Qt, any other scheme is dropped. Same rules as the
                // Control Center media module.
                function artSource(url) {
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
                    sourceSize: Qt.size(92, 92)
                    fillMode: Image.PreserveAspectCrop
                    visible: status === Image.Ready
                }
                Icon {
                    anchors.centerIn: parent
                    name: "audio-x-generic-symbolic"
                    size: 22
                    color: Theme.onWallpaper
                    visible: artImage.status !== Image.Ready
                }
            }
            Column {
                anchors.left: art.right
                anchors.leftMargin: Theme.spacing.m
                anchors.right: playButton.left
                anchors.rightMargin: Theme.spacing.s
                anchors.verticalCenter: parent.verticalCenter
                ShellText {
                    objectName: "lockMediaTitle"
                    width: parent.width
                    text: Media.title
                    elide: Text.ElideRight
                    font: Theme.headline
                    color: Theme.onWallpaper
                }
                ShellText {
                    width: parent.width
                    text: Media.artist
                    elide: Text.ElideRight
                    font: Theme.subheadline
                    color: Theme.onWallpaperSecondary
                }
            }
            Item {
                id: playButton
                objectName: "lockMediaPlay"
                anchors.right: parent.right
                anchors.rightMargin: Theme.spacing.s
                anchors.verticalCenter: parent.verticalCenter
                width: 48
                height: 48
                opacity: playTap.pressed ? 0.5 : 1
                Icon {
                    anchors.centerIn: parent
                    name: Media.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                    size: 24
                    color: Theme.onWallpaper
                }
                TapHandler {
                    id: playTap
                    onTapped: { Haptics.selection(); Media.playPause() }
                }
            }
        }

        // ---- quick buttons
        LockQuickButton {
            id: flashlightButton
            objectName: "flashlightButton"
            glyph: "flashlight"
            active: Flashlight.on
            x: 46
            y: layer.height - 50 - 52
            opacity: 1 - root.padShown
            visible: opacity > 0.01
            onActivated: root.toggleFlashlight()
        }
        LockQuickButton {
            id: cameraButton
            objectName: "cameraButton"
            glyph: "camera-photo-symbolic"
            x: layer.width - 46 - width
            y: layer.height - 50 - 52
            opacity: 1 - root.padShown
            visible: opacity > 0.01
            onActivated: root.openCamera()
        }

        // ---- keypad
        PasscodePad {
            id: keypad
            objectName: "passcodePad"
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(Theme.safeArea.top + 40, (layer.height - height) / 2 - 20) + 70 * (1 - root.padShown)
            opacity: root.padShown
            visible: opacity > 0.01
            enabled: root.padOpen && !root.exiting
            digits: LockAuth.digits
            variableLength: LockAuth.variableLength
            keysEnabled: root.padOpen && !LockAuth.lockedOut && !LockAuth.busy && !root.exiting
            message: LockAuth.lockedOut
                     ? qsTr("Try again in %1").arg(root._lockoutText(LockAuth.lockoutRemaining))
                     : (LockAuth.failedAttempts > 0
                        ? qsTr("%n failed passcode attempt(s)", "", LockAuth.failedAttempts) : "")
            onCompleted: (code) => LockAuth.verify(code)
            onCancelled: root.closePad()
        }

        // ---- home indicator
        Rectangle {
            objectName: "lockHomeIndicator"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: 134
            height: 5
            radius: 2.5
            color: Theme.onWallpaper
            opacity: 0.85
        }
    }

    function _lockoutText(seconds) {
        return seconds >= 60 ? qsTr("%1 min").arg(Math.ceil(seconds / 60)) : qsTr("%1 s").arg(seconds)
    }

    // ---------------------------------------------------------- gesture ---
    // Anywhere on screen: a full-height "bottom edge" area, so it takes part
    // in the shell's gesture arbitration (control center still wins at the top).
    EdgeSwipeArea {
        id: swipe
        objectName: "unlockGesture"
        name: "unlock"
        edge: EdgeSwipeArea.BottomEdge
        thickness: root.height
        travel: root.travel
        enabled: root.visible && ShellState.locked && !root.exiting && !root.padOpen

        property real _base: 0

        onStarted: {
            layerLift.stop()
            pad.stop()
            _base = layerLift.value
        }
        onMoved: {
            if (LockAuth.passcodeSet) {
                // The layer follows the finger a little (rubber-banded)
                // while the keypad and its veil arrive underneath.
                const d = Math.max(0, distance)
                layerLift.snapTo(Motion.rubberBand(d, root.height * 0.15))
                pad.snapTo(Motion.clamp(d / (root.travel * 0.9), 0, 1))
            } else {
                const raw = _base + distance
                // Pulling down rubber-bands; pulling up is 1:1.
                layerLift.snapTo(raw >= 0 ? raw : -Motion.rubberBand(-raw, root.height * 0.2))
            }
        }
        onReleased: (velocity) => {
            const commit = Motion.project(distance, velocity) > root.travel * 0.5
                           && distance > Theme.edge.dragThreshold
            if (commit) {
                root.requestUnlock(velocity)
            } else {
                layerLift.animateTo(0, velocity)
                pad.animateTo(0)
            }
        }
        onCanceled: {
            layerLift.animateTo(0)
            pad.animateTo(0)
        }
    }
}
