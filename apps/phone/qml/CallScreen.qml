import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// The call: who, how long, mute / keypad / speaker / hold, end. Slides up over the whole app when
// the engine has a call (placed here or started elsewhere) and away when it is over.
Item {
    id: screen
    property var engine: null
    property var app: null
    property bool showKeypad: false
    readonly property bool shown: engine !== null && engine.present
    readonly property string who: app && engine ? (app.nameFor(engine.number) || engine.number) : ""
    readonly property string status: {
        if (!engine)
            return ""
        switch (engine.state) {
        case CallEngine.Dialing: return "calling…"
        case CallEngine.Ringing: return "ringing…"
        case CallEngine.Active: return Fmt.clock(engine.duration)
        case CallEngine.Held: return "on hold · " + Fmt.clock(engine.duration)
        case CallEngine.Ended: return engine.failure !== "" ? engine.failure : engine.duration > 0 ? "call ended · " + Fmt.clock(engine.duration) : "call ended"
        }
        return ""
    }
    readonly property color ink: "#FFFFFF"
    readonly property color softInk: Qt.rgba(1, 1, 1, 0.68)

    // 0 = away below the window, 1 = up. Springs on the way in and out.
    readonly property real slide: slideSpring.value
    readonly property bool moving: slideSpring.running
    y: (1 - slide) * height
    visible: slide > 0.001 || shown
    z: 1000
    KitSpring {
        id: slideSpring
        preset: KitMotion.smooth
        epsilon: 0.0005
    }
    onShownChanged: {
        slideSpring.animateTo(shown ? 1 : 0)
        if (!shown)
            showKeypad = false
    }
    Component.onCompleted: slideSpring.snapTo(shown ? 1 : 0)

    // swallow touches while it is up
    MouseArea { anchors.fill: parent; enabled: screen.shown }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.darker(KitTheme.indigo, 2.2) }
            GradientStop { position: 1; color: Qt.darker(KitTheme.blue, 3.4) }
        }
    }

    // ----- who
    Column {
        id: header
        objectName: "callHeader"
        anchors.horizontalCenter: parent.horizontalCenter
        y: screen.showKeypad ? 40 : 76
        spacing: KitTheme.spacing.s
        Behavior on y { KitSpringBehavior { preset: KitMotion.smooth } }
        Avatar {
            anchors.horizontalCenter: parent.horizontalCenter
            name: screen.app && screen.engine ? screen.app.nameFor(screen.engine.number) : ""
            size: 112
            visible: !screen.showKeypad && name !== ""
        }
        KitText {
            objectName: "callName"
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, screen.width - 2 * KitTheme.margin)
            text: screen.who
            color: screen.ink
            font: KitTheme.largeTitle
            horizontalAlignment: Text.AlignHCenter
        }
        KitText {
            objectName: "callStatus"
            anchors.horizontalCenter: parent.horizontalCenter
            text: screen.status
            color: screen.softInk
            font: KitTheme.title3
        }
    }

    // ----- controls
    Item {
        id: controls
        objectName: "callControls"
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(screen.height * 0.41)
        width: 76 * 3 + 2 * 28
        height: 2 * (76 + 26) + 24
        opacity: screen.showKeypad ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

        Grid {
            columns: 3
            columnSpacing: 28
            rowSpacing: 24
            CallControl {
                objectName: "muteButton"
                glyph: Glyphs.micOff
                text: "mute"
                enabled: screen.engine && screen.engine.audioAvailable
                active: screen.engine && screen.engine.muted
                onClicked: screen.engine.muted = !screen.engine.muted
            }
            CallControl {
                objectName: "keypadButton"
                glyph: Glyphs.keypad
                glyphStrokeWidth: 3.4
                text: "keypad"
                enabled: screen.engine && screen.engine.state === CallEngine.Active
                onClicked: screen.showKeypad = true
            }
            CallControl {
                objectName: "speakerButton"
                glyph: Glyphs.speaker
                text: "speaker"
                enabled: screen.engine && screen.engine.audioAvailable
                active: screen.engine && screen.engine.speaker
                onClicked: screen.engine.speaker = !screen.engine.speaker
            }
            CallControl {
                objectName: "holdButton"
                glyph: Glyphs.pause
                glyphStrokeWidth: 3
                text: "hold"
                enabled: screen.engine && screen.engine.canHold && (screen.engine.state === CallEngine.Active || screen.engine.state === CallEngine.Held)
                active: screen.engine && screen.engine.held
                onClicked: screen.engine.toggleHold()
            }
        }
    }

    // ----- keypad overlay: digits go to the network as DTMF
    Item {
        id: dtmfPad
        objectName: "dtmfPad"
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(screen.height * 0.2)
        width: parent.width
        height: 480
        opacity: screen.showKeypad ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

        KitText {
            objectName: "dtmfDisplay"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: parent.width - 2 * 48
            height: 44
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: screen.engine ? screen.engine.dtmf : ""
            color: screen.ink
            font.family: KitTheme.displayFontFamily
            font.pixelSize: KitTheme.title1.pixelSize + 4
            font.weight: Font.Light
            elide: Text.ElideLeft
        }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 60
            spacing: 14
            Repeater {
                model: [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["*", "0", "#"]]
                delegate: Row {
                    id: padRow
                    required property var modelData
                    spacing: 22
                    Repeater {
                        model: padRow.modelData
                        delegate: DialKey {
                            required property string modelData
                            digit: modelData
                            size: 72
                            fill: Qt.rgba(1, 1, 1, 0.18)
                            pressFill: Qt.rgba(1, 1, 1, 0.30)
                            ink: screen.ink
                            letterInk: screen.ink
                            onPressedDown: if (screen.engine) screen.engine.sendDtmf(modelData)
                        }
                    }
                }
            }
        }
        KitButton {
            objectName: "hideKeypad"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 60 + 4 * 72 + 3 * 14 + 22
            text: "Hide"
            style: "plain"
            tint: screen.ink
            onClicked: screen.showKeypad = false
        }
    }

    // ----- end
    Item {
        id: endButton
        objectName: "endCallButton"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: KitTheme.safeBottom + 44
        width: 76
        height: 76
        scale: endArea.pressed ? 0.94 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: KitTheme.red
        }
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.phone
            size: 34
            filled: true
            strokeWidth: 1.4
            rotation: 135
            color: screen.ink
        }
        MouseArea {
            id: endArea
            anchors.fill: parent
            onClicked: { KitHaptics.impact(KitHaptics.Medium); screen.engine.hangup() }
            onDoubleClicked: screen.engine.hangup()
        }
    }
}
