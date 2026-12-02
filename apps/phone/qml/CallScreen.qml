import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// The in-call screen (spec 3.7), the same design the shell draws on the device: who and how long
// at the top, a 3 x 2 grid (speaker, mute, keypad / hold, end, message) at the bottom. Slides up
// over the whole app while the engine has a call (placed here or started elsewhere) and away a
// moment after "Call Ended". Not shown at all when the shell draws the call UI
// (`engine.shellCallUi`); the collapse button hides it behind a "return to call" banner.
// Buttons: callSpeaker, callMute, callKeypad, callHold, callEnd, callMessage, callCollapse.
Item {
    id: screen
    property var engine: null
    property var app: null
    property bool showKeypad: false
    property bool collapsed: false
    readonly property bool shown: engine !== null && engine.present && !engine.shellCallUi && !collapsed
    readonly property bool ended: engine !== null && engine.state === CallEngine.Ended
    readonly property var match: app && engine && engine.number !== "" ? app.lookup(engine.number) : ({})
    readonly property bool known: match.name !== undefined && match.name !== ""
    readonly property string who: known ? match.name : (engine ? Fmt.formatNumber(engine.number) : "")
    readonly property string status: {
        if (!engine)
            return ""
        switch (engine.state) {
        case CallEngine.Dialing: return "calling…"
        case CallEngine.Ringing: return "ringing…"
        case CallEngine.Active: return Fmt.timer(engine.duration)
        case CallEngine.Held: return "on hold"
        case CallEngine.Ended: return engine.failure !== "" ? engine.failure : "Call Ended"
        }
        return ""
    }

    // 0 = away below the window, 1 = up. Springs on the way in and out; a fade with reduce motion.
    readonly property real slide: slideSpring.value
    readonly property bool moving: slideSpring.running || fadeAnim.running
    property real fade: shown ? 1 : 0
    Behavior on fade { NumberAnimation { id: fadeAnim; duration: PhoneTokens.crossFadeMs } }
    y: KitMotion.reduced ? 0 : (1 - slide) * height
    opacity: KitMotion.reduced ? fade : 1
    visible: KitMotion.reduced ? fade > 0.001 : (slide > 0.001 || shown)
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

    // A call that is over forgets the collapse (the next one comes up again).
    Connections {
        target: screen.engine
        function onStateChanged() {
            const s = screen.engine.state
            if (s === CallEngine.Active && (screen._prev === CallEngine.Dialing || screen._prev === CallEngine.Ringing))
                KitHaptics.notification(KitHaptics.Success)
            if (s === CallEngine.Idle)
                screen.collapsed = false
            if (s === CallEngine.Ended)
                screen.showKeypad = false
            screen._prev = s
        }
    }
    property int _prev: CallEngine.Idle

    // swallow touches while it is up
    MouseArea { anchors.fill: parent; enabled: screen.shown }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: PhoneTokens.callTop }
            GradientStop { position: 1; color: PhoneTokens.callBottom }
        }
    }

    // ----- collapse (back to the app, a banner leads back here)
    Item {
        id: collapseButton
        objectName: "callCollapse"
        x: KitTheme.margin
        y: KitTheme.safeTop + KitTheme.spacing.m
        width: 44
        height: 44
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Minimise call")
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: collapseArea.pressed ? PhoneTokens.callButtonPressed : PhoneTokens.callButtonFill
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.chevronDown
                size: 20
                strokeWidth: 2.4
                color: PhoneTokens.callInk
            }
        }
        MouseArea {
            id: collapseArea
            anchors.fill: parent
            enabled: screen.shown
            onClicked: { KitHaptics.selection(); screen.collapsed = true }
        }
    }

    // ----- who
    PersonAvatar {
        id: avatar
        objectName: "callAvatar"
        anchors.horizontalCenter: parent.horizontalCenter
        y: 56
        size: PhoneTokens.callAvatar
        name: screen.who
        visible: screen.known
        opacity: screen.showKeypad ? 0 : 1
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.005 } }
    }
    Column {
        id: header
        objectName: "callHeader"
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 2 * KitTheme.spacing.xxl
        y: screen.showKeypad ? 40 : (screen.known ? avatar.y + avatar.height + 14 : 104)
        Behavior on y { KitSpringBehavior { preset: KitMotion.smooth } }
        spacing: KitTheme.spacing.xs
        KitText {
            objectName: "callName"
            width: parent.width
            text: screen.who
            color: PhoneTokens.callInk
            font: PhoneTokens.callNameFont
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: PhoneTokens.callNameMin
            elide: Text.ElideRight
        }
        Item {
            width: parent.width
            height: statusText.implicitHeight
            KitText {
                id: statusText
                objectName: "callStatus"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: screen.status
                color: PhoneTokens.callSoftInk
                font: KitTheme.body
                opacity: screen.showKeypad && screen.engine && screen.engine.dtmf !== "" ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
            }
            KitText {
                objectName: "dtmfDisplay"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: screen.engine ? screen.engine.dtmf : ""
                color: PhoneTokens.callInk
                font: KitTheme.title2
                elide: Text.ElideLeft
                anchors.verticalCenter: parent.verticalCenter
                opacity: 1 - statusText.opacity
            }
        }
    }

    // ----- the grid: columns at the centre -/+ 106, rows 112 apart above the safe area
    readonly property real row2: height - KitTheme.safeBottom - PhoneTokens.callBottomRow
    readonly property real row1: row2 - PhoneTokens.callRowGap
    function colX(c) { return width / 2 + (c - 1) * PhoneTokens.callColumnGap - PhoneTokens.callButton / 2 }

    Item {
        id: controls
        objectName: "callControls"
        anchors.fill: parent
        opacity: screen.showKeypad ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.005 } }

        CallControl {
            objectName: "callSpeaker"
            x: screen.colX(0)
            y: screen.row1 - height / 2
            glyph: Glyphs.speaker
            text: "speaker"
            enabled: !screen.ended && screen.engine !== null && screen.engine.audioAvailable
            active: screen.engine !== null && screen.engine.speaker
            onClicked: screen.engine.speaker = !screen.engine.speaker
        }
        CallControl {
            objectName: "callMute"
            x: screen.colX(1)
            y: screen.row1 - height / 2
            glyph: Glyphs.micOff
            text: "mute"
            enabled: !screen.ended && screen.engine !== null && screen.engine.audioAvailable
            active: screen.engine !== null && screen.engine.muted
            onClicked: screen.engine.muted = !screen.engine.muted
        }
        CallControl {
            objectName: "callKeypad"
            x: screen.colX(2)
            y: screen.row1 - height / 2
            glyph: Glyphs.keypad
            glyphStrokeWidth: 3.4
            text: "keypad"
            enabled: !screen.ended && screen.engine !== null && screen.engine.state === CallEngine.Active
            onClicked: screen.showKeypad = true
        }
        CallControl {
            objectName: "callHold"
            x: screen.colX(0)
            y: screen.row2 - height / 2
            glyph: Glyphs.pause
            glyphStrokeWidth: 3
            text: "hold"
            enabled: !screen.ended && screen.engine !== null && screen.engine.canHold
                     && (screen.engine.state === CallEngine.Active || screen.engine.state === CallEngine.Held)
            active: screen.engine !== null && screen.engine.held
            onClicked: screen.engine.toggleHold()
        }
        CallControl {
            objectName: "callMessage"
            x: screen.colX(2)
            y: screen.row2 - height / 2
            glyph: Glyphs.message
            text: "message"
            enabled: !screen.ended && screen.engine !== null && screen.engine.number !== ""
            onClicked: screen.app.links.open(screen.app.links.smsUri(screen.engine.number))
        }
    }

    // ----- in-call keypad: same geometry as the dialer, above the End button
    Item {
        id: dtmfPad
        objectName: "dtmfPad"
        anchors.fill: parent
        opacity: screen.showKeypad ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.005 } }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: screen.row2 - PhoneTokens.callButton / 2 - PhoneTokens.keyGapY - height
            spacing: PhoneTokens.keyGapY
            Repeater {
                model: [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["*", "0", "#"]]
                delegate: Row {
                    id: padRow
                    required property var modelData
                    spacing: PhoneTokens.keyGapX
                    Repeater {
                        model: padRow.modelData
                        delegate: DialKey {
                            required property string modelData
                            digit: modelData
                            fill: PhoneTokens.callButtonFill
                            pressFill: PhoneTokens.callButtonPressed
                            ink: PhoneTokens.callInk
                            enabled: screen.showKeypad
                            onPressedDown: {
                                KitHaptics.selection()
                                if (screen.engine)
                                    screen.engine.sendDtmf(modelData)
                            }
                        }
                    }
                }
            }
        }
        KitText {
            objectName: "hideKeypad"
            x: screen.colX(2) + (PhoneTokens.callButton - width) / 2
            y: screen.row2 - height / 2
            text: "Hide"
            font: KitTheme.body
            color: hideArea.pressed ? PhoneTokens.callSoftInk : PhoneTokens.callInk
            Accessible.role: Accessible.Button
            Accessible.name: "Hide keypad"
            MouseArea {
                id: hideArea
                anchors.fill: parent
                anchors.margins: -KitTheme.spacing.m
                enabled: screen.showKeypad
                onClicked: screen.showKeypad = false
            }
        }
    }

    // ----- end
    Item {
        id: endButton
        objectName: "callEnd"
        x: screen.colX(1)
        y: screen.row2 - height / 2
        width: PhoneTokens.callButton
        height: PhoneTokens.callButton
        scale: endArea.pressed ? 0.92 : 1
        opacity: screen.ended ? 0.35 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Accessible.role: Accessible.Button
        Accessible.name: "End call"
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: KitTheme.red
        }
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.phone
            size: 32
            filled: true
            strokeWidth: 1.4
            rotation: 135
            color: PhoneTokens.callInk
        }
        MouseArea {
            id: endArea
            anchors.fill: parent
            enabled: !screen.ended
            onClicked: { KitHaptics.impact(KitHaptics.Light); screen.engine.hangup() }
            onDoubleClicked: screen.engine.hangup()
        }
    }
}
