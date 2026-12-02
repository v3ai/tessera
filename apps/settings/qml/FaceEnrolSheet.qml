import QtQuick
import QtQuick.Shapes
import Tessera.Kit
import "Glyphs.js" as Glyphs

// Face unlock enrolment (docs/specs/biometrics.md 8.3): a full-screen sheet, always dark. Intro with the
// honest warning -> scan 1 (live preview in a circle, 72-mark progress ring, guidance) -> "First scan
// complete" -> scan 2 -> done; errors offer Try Again. Cancel (or the window losing focus) cancels the
// enrolment: nothing is stored before the engine commits. Driven by AuthClient (enrolStart/Continue/Cancel).
//   enrol.open()      // the page made sure a fresh token exists
Sheet {
    id: sheet
    objectName: "faceEnrolSheet"
    detents: ["large"]
    showHeader: false
    showGrabber: false
    dismissOnDimTap: false
    dismissible: false
    backgroundColor: dark.bg

    // Local tokens: this sheet is dark in light mode too (KitTheme has no forced-dark palette yet,
    // docs/core-requests/kit-settings.md).
    QtObject {
        id: dark
        readonly property color bg: "#000000"
        readonly property color label: "#FFFFFF"
        readonly property color secondary: Qt.rgba(235 / 255, 235 / 255, 245 / 255, 0.6)
        readonly property color card: Qt.rgba(1, 1, 1, 0.12)
        readonly property color unlit: Qt.rgba(1, 1, 1, 0.3)
    }

    property bool intro: true
    readonly property string st: AuthClient.enrolState
    readonly property string step: intro ? "intro"
                                 : st === "starting" ? "position"
                                 : st === "scanning" ? (AuthClient.enrolLit === 0 ? "position" : "scan")
                                 : st === "scanDone" ? "scanDone"
                                 : st === "committing" ? "saving"
                                 : st === "done" ? "done"
                                 : st === "failed" ? "error" : "intro"

    function open() {
        AuthClient.enrolReset()
        intro = true
        present("large")
    }
    function close() {
        if (st !== "done" && st !== "idle" && st !== "failed")
            AuthClient.enrolCancel()
        else
            AuthClient.enrolReset()
        dismiss()
    }
    function start() {
        intro = false
        AuthClient.enrolStart()
    }

    function guidanceText(g) {
        if (g === "noFace" || g === "") return "Position your face within the frame."
        if (g === "closer") return "Move closer."
        if (g === "farther") return "Move a little farther away."
        if (g === "dark") return "More light is needed."
        if (g === "level") return "Hold your head straight."
        if (g === "oneFace") return "Make sure only you are in the frame."
        return "Move your head slowly to complete the circle."
    }
    function errorText(r) {
        if (r === "cameraBusy") return "Camera in use. Close the app that uses the camera and try again."
        if (r === "noFace") return "Face not detected."
        if (r === "inconsistent") return "This doesn’t look like the first scan."
        if (r === "timeout") return "Set up took too long."
        if (r === "token") return "Enter your passcode again to set up face unlock."
        if (r === "unavailable") return "Face unlock is not available on this phone."
        return "Face unlock can’t use the camera."
    }
    // The octant (0 = right, counter-clockwise in screen space) the engine asks for: "stall:<n>".
    readonly property int stallOctant: AuthClient.enrolGuidance.indexOf("stall:") === 0
                                       ? parseInt(AuthClient.enrolGuidance.slice(6)) : -1

    onStepChanged: {
        if (step === "scanDone" || step === "done")
            KitHaptics.notification(KitHaptics.Success)
        else if (step === "error")
            KitHaptics.notification(KitHaptics.Error)
    }
    // Leaving the app mid-scan stops the camera at once.
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive && sheet.presented
                && (sheet.st === "starting" || sheet.st === "scanning" || sheet.st === "scanDone"))
                AuthClient.enrolCancel()
        }
    }

    Item {
        id: body
        anchors.fill: parent

        NavButton {
            objectName: "enrolCancel"
            x: KitTheme.margin
            y: KitTheme.spacing.l
            text: sheet.step === "done" ? "" : "Cancel"
            visible: sheet.step !== "done"
            onClicked: sheet.close()
        }

        // ------------------------------------------------ circle: glyph, preview, ring
        Item {
            id: stage
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(body.height * 0.36) - height / 2
            width: ring.width
            height: ring.height

            // Live preview: cover-scaled, clipped round by a mask in the sheet colour. The engine
            // sends it upright and already mirrored (FaceEngine1.EnrolPreview); flipping it again
            // here undid the mirror.
            Item {
                id: preview
                objectName: "facePreview"
                anchors.centerIn: parent
                width: 236
                height: 236
                visible: sheet.step === "scan" || sheet.step === "position" || sheet.step === "scanDone"
                Image {
                    objectName: "facePreviewImage"
                    anchors.fill: parent
                    source: AuthClient.previewSerial > 0 ? "image://face/preview/" + AuthClient.previewSerial : ""
                    cache: false
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(240, 240)
                }
                Rectangle {        // frozen after a scan
                    anchors.fill: parent
                    color: dark.bg
                    opacity: sheet.step === "scanDone" ? 0.45 : 0
                }
                Shape {
                    anchors.fill: parent
                    ShapePath {
                        fillColor: dark.bg
                        strokeColor: "transparent"
                        fillRule: ShapePath.OddEvenFill
                        PathRectangle { x: -1; y: -1; width: preview.width + 2; height: preview.height + 2 }
                        PathAngleArc { centerX: 118; centerY: 118; radiusX: 118; radiusY: 118; startAngle: 0; sweepAngle: 360 }
                    }
                }
            }

            KitIcon {
                objectName: "faceGlyph"
                anchors.centerIn: parent
                visible: sheet.step === "intro" || sheet.step === "error"
                path: Glyphs.path("face")
                size: 96
                strokeWidth: 1.6
                color: dark.label
            }
            KitIcon {
                objectName: "faceDoneGlyph"
                anchors.centerIn: parent
                visible: sheet.step === "done"
                path: Glyphs.path("check")
                size: 88
                strokeWidth: 2.4
                color: KitTheme.green
            }
            Spinner {
                anchors.centerIn: parent
                visible: sheet.step === "saving" || (sheet.st === "starting" && !sheet.intro)
                size: 28
            }

            FaceRing {
                id: ring
                objectName: "faceRing"
                anchors.centerIn: parent
                innerRadius: 128
                unlitColor: dark.unlit
                ticks: AuthClient.enrolTicks
                allLit: sheet.step === "scanDone" || sheet.step === "done" || sheet.step === "saving"
                visible: sheet.step !== "intro" && sheet.step !== "error"
            }

            // Stalled: a chevron outside the ring towards the emptiest octant, pulsing.
            Item {
                objectName: "stallArrow"
                visible: sheet.stallOctant >= 0 && sheet.step === "scan"
                anchors.centerIn: parent
                width: 1
                height: 1
                rotation: 90 - sheet.stallOctant * 45
                KitIcon {
                    x: -12
                    y: -(ring.innerRadius + 54)
                    path: "M6 15l6-6 6 6"
                    size: 24
                    color: dark.label
                    opacity: pulse.value
                }
                // The pulse: a gentle spring between full and 35 % opacity, retargeted every beat.
                KitSpring { id: pulse; value: 1; preset: KitMotion.gentle; epsilon: 0.005 }
                Timer {
                    interval: 700           // one beat; the spring does the easing
                    repeat: true
                    running: sheet.stallOctant >= 0 && sheet.step === "scan" && !KitMotion.reduced
                    onTriggered: pulse.animateTo(pulse.target > 0.5 ? 0.35 : 1)
                    onRunningChanged: if (!running) pulse.snapTo(1)
                }
            }
        }

        // ------------------------------------------------ text
        Column {
            id: texts
            x: KitTheme.spacing.xxl
            width: parent.width - 2 * KitTheme.spacing.xxl
            // Intro and errors show only the 96 pt glyph: the text follows it closely, leaving room for
            // the warning card above the buttons.
            y: sheet.step === "intro" || sheet.step === "error"
               ? stage.y + stage.height / 2 + 48 + KitTheme.spacing.xxxl
               : stage.y + stage.height + KitTheme.spacing.l
            spacing: KitTheme.spacing.s
            KitText {
                objectName: "enrolTitle"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font: KitTheme.title2          // 22 pt, emphasized
                color: dark.label
                text: sheet.step === "intro" ? "Set Up Face Unlock"
                    : sheet.step === "scanDone" ? "First scan complete."
                    : sheet.step === "saving" ? "Saving…"
                    : sheet.step === "done" ? "Face Unlock Is Set Up"
                    : sheet.step === "error" ? sheet.errorText(AuthClient.enrolError)
                    : sheet.guidanceText(AuthClient.enrolGuidance)
            }
            KitText {
                objectName: "enrolBody"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font: KitTheme.body
                color: dark.secondary
                visible: text !== ""
                text: sheet.step === "intro" ? "Look at your phone to unlock it."
                    : sheet.step === "scanDone" ? "Now move your head slowly once more."
                    : sheet.step === "done" ? "Look at your phone to unlock it. You will still need your passcode after a restart and from time to time."
                    : sheet.step === "scan" ? (AuthClient.enrolScan === 2 ? "Second scan" : "First scan")
                    : ""
            }
        }

        // The honest warning (intro only).
        Rectangle {
            objectName: "faceWarning"
            visible: sheet.step === "intro"
            x: KitTheme.spacing.xxl
            width: parent.width - 2 * KitTheme.spacing.xxl
            y: texts.y + texts.height + KitTheme.spacing.l
            height: warn.implicitHeight + 2 * KitTheme.spacing.l
            radius: 14
            color: dark.card
            KitText {
                id: warn
                x: KitTheme.spacing.l
                y: KitTheme.spacing.l
                width: parent.width - 2 * KitTheme.spacing.l
                wrapMode: Text.WordWrap
                font: KitTheme.subheadline
                color: dark.label
                textFormat: Text.StyledText
                text: "<b>Less secure than your passcode.</b> This phone has no depth sensor. A photo or video of you, or a person who looks like you, may unlock it. Use your passcode if that matters to you."
            }
        }

        // ------------------------------------------------ buttons
        Column {
            x: 24
            width: parent.width - 48
            anchors.bottom: parent.bottom
            anchors.bottomMargin: KitTheme.safeBottom + KitTheme.spacing.l
            spacing: KitTheme.spacing.s
            KitButton {
                objectName: "enrolPrimary"
                width: parent.width
                size: "large"
                cornerStyle: "rounded"
                visible: text !== ""
                text: sheet.step === "intro" ? "Get Started"
                    : sheet.step === "scanDone" ? "Continue"
                    : sheet.step === "done" ? "Done"
                    : sheet.step === "error" ? "Try Again" : ""
                onClicked: {
                    if (sheet.step === "intro" || sheet.step === "error") sheet.start()
                    else if (sheet.step === "scanDone") AuthClient.enrolContinue()
                    else if (sheet.step === "done") sheet.close()
                }
            }
            KitButton {
                objectName: "enrolNotNow"
                width: parent.width
                style: "plain"
                visible: sheet.step === "intro"
                text: "Not Now"
                onClicked: sheet.close()
            }
        }
    }
}
