import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// The dial pad (spec 3.2): number display (grouped as typed, shrinks to fit, keeps the last
// digits visible), a subline (contact + label, "Add Number", or "No cellular service"), 12 round
// keys, call button, delete (hold to repeat, faster after ten).
Item {
    id: page
    property var app: null
    property string number: ""
    readonly property var match: app && number.length > 0 ? app.lookup(number) : ({})
    readonly property string contactName: match.name !== undefined ? match.name : ""
    readonly property bool offline: app !== null && !app.engine.available
    readonly property bool showAddNumber: contactName === "" && Fmt.digits(number).length >= 3
    readonly property alias display: display
    // The number stays on screen until the call screen covers it.
    property bool clearWhenCovered: false

    // Digit and delete ticks follow Settings > Keyboard > Keyboard Haptics (default off).
    function _keyTick() {
        if (KitSettings.keyboardHaptics)
            KitHaptics.selection()
    }
    function type(d) {
        page.number += d
    }
    function backspace() {
        if (page.number.length > 0) {
            page.number = page.number.slice(0, -1)
            page._keyTick()
        }
    }
    function press(d) {
        if (app)
            app.engine.playTone(d)       // the local tone hook; the keypad tab never sends DTMF
        _keyTick()
        type(d)
    }
    function paste(text) {
        const t = Fmt.pasteFilter(text)
        if (t !== "")
            page.number += t
    }
    function shake() {
        shakeSpring.snapTo(0)
        // A kick of velocity: the bouncy spring swings out ~6 pt and settles back.
        shakeSpring.animateTo(0, PhoneTokens.shakeAmplitude * 27)
    }

    Rectangle {
        anchors.fill: parent
        color: KitTheme.background
    }

    // ----- geometry: the call row's bottom sits 28 pt above the tab bar
    readonly property real keySize: PhoneTokens.keySize
    readonly property real gridHeight: 5 * keySize + 4 * PhoneTokens.keyGapY
    readonly property real gridTop: Math.max(0, page.height - PhoneTokens.keypadBottom - gridHeight)
    readonly property var layout: [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["*", "0", "#"]]

    // ----- number display
    KitSpring {
        id: shakeSpring
        preset: KitMotion.bouncy
        epsilon: 0.05
    }
    KitText {
        id: display
        objectName: "numberDisplay"
        x: KitTheme.spacing.xxl + shakeSpring.value
        width: parent.width - 2 * KitTheme.spacing.xxl
        y: page.gridTop * 0.55 - height / 2
        height: PhoneTokens.numberFont.pixelSize * 1.3
        text: Fmt.formatNumber(page.number)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font: PhoneTokens.numberFont
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: PhoneTokens.numberMinSize
        wrapMode: Text.NoWrap
        elide: Text.ElideLeft            // still too long: keep the last digits
        Accessible.role: Accessible.StaticText
        Accessible.name: page.number === "" ? "Number" : page.number.split("").join(" ")
        MouseArea {
            anchors.fill: parent
            pressAndHoldInterval: 500
            onPressAndHold: (m) => editMenu.popupFrom(display, m.x, m.y,
                page.number !== "" ? [{ text: "Copy", icon: "copy" }, { text: "Paste" }] : [{ text: "Paste" }])
        }
    }

    // ----- subline, 20 pt below the number's baseline
    Item {
        id: subline
        objectName: "subline"
        x: 0
        width: parent.width
        y: display.y + display.baselineOffset + 20 - KitTheme.subheadline.pixelSize
        height: 28
        KitText {
            objectName: "numberName"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            width: Math.min(implicitWidth, page.width - 2 * KitTheme.spacing.xxl)
            visible: page.contactName !== ""
            text: page.contactName + (page.match.label ? "  " + page.match.label : "")
            font: KitTheme.subheadline
            color: KitTheme.secondaryLabel
        }
        KitText {
            id: addNumber
            objectName: "addNumberButton"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: -2
            visible: page.contactName === "" && page.showAddNumber && !page.offline
            text: "Add Number"
            font: KitTheme.body
            color: addArea.pressed ? Qt.darker(KitTheme.accent, 1.3) : KitTheme.accent
            Accessible.role: Accessible.Button
            Accessible.name: text
            MouseArea {
                id: addArea
                anchors.fill: parent
                anchors.margins: -KitTheme.spacing.m
                onClicked: addSheet.present()
            }
        }
        KitText {
            objectName: "noServiceLabel"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            visible: page.contactName === "" && page.offline
            text: KitDevice.hasModem ? "No cellular service" : "Calls are not available on this phone"
            font: KitTheme.footnote
            color: KitTheme.red
        }
    }

    // ----- keys
    Column {
        id: grid
        objectName: "keyGrid"
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.gridTop
        spacing: PhoneTokens.keyGapY
        Repeater {
            model: page.layout
            delegate: Row {
                id: keyRow
                required property var modelData
                spacing: PhoneTokens.keyGapX
                Repeater {
                    model: keyRow.modelData
                    delegate: DialKey {
                        required property string modelData
                        digit: modelData
                        size: page.keySize
                        showVoicemail: modelData === "1" && page.app !== null && page.app.settings.voicemailNumber !== ""
                        longPressMs: modelData === "1" ? 800 : (modelData === "0" || modelData === "*" || modelData === "#") ? 500 : 0
                        property bool startedEmpty: false
                        onPressedDown: {
                            startedEmpty = page.number === ""
                            page.press(modelData)
                        }
                        onLongPressed: page.longPress(modelData, startedEmpty)
                    }
                }
            }
        }
    }

    // A long press replaces the character its touch-down typed.
    function longPress(d, startedEmpty) {
        const alt = { "0": "+", "*": ",", "#": ";" }
        if (alt[d] !== undefined) {
            if (page.number.endsWith(d))
                page.number = page.number.slice(0, -1) + alt[d]
            KitHaptics.impact(KitHaptics.Light)
            return
        }
        if (d === "1" && startedEmpty && page.number === "1") {
            page.number = ""
            const vm = app ? app.settings.voicemailNumber : ""
            if (vm !== "")
                app.call(vm)
            else
                noVoicemail.present()
        }
    }

    // ----- call button + delete
    Item {
        id: actions
        anchors.horizontalCenter: parent.horizontalCenter
        y: grid.y + grid.height + PhoneTokens.keyGapY
        width: grid.width
        height: page.keySize

        Item {
            id: callButton
            objectName: "callButton"
            anchors.horizontalCenter: parent.horizontalCenter
            width: page.keySize
            height: page.keySize
            scale: callArea.pressed ? 0.94 : 1
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
            Accessible.role: Accessible.Button
            Accessible.name: "Call"
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: KitTheme.green
            }
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: KitTheme.pressedFill
                opacity: callArea.pressed ? 1 : 0
            }
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.phone
                size: 32
                filled: true
                strokeWidth: 1.4
                color: PhoneTokens.callInk
            }
            MouseArea {
                id: callArea
                anchors.fill: parent
                onClicked: page.dial()
                onDoubleClicked: page.dial()
            }
        }

        Item {
            id: deleteButton
            objectName: "deleteButton"
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width - page.keySize
            width: page.keySize
            height: page.keySize
            opacity: deleteFade.value
            visible: opacity > 0.01
            Accessible.role: Accessible.Button
            Accessible.name: "Delete digit"
            KitSpring {
                id: deleteFade
                preset: KitMotion.snappy
                epsilon: 0.0005
            }
            readonly property bool wanted: page.number.length > 0
            onWantedChanged: deleteFade.animateTo(wanted ? 1 : 0)
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.backspace
                size: 26
                color: deleteArea.pressed ? KitTheme.secondaryLabel : KitTheme.label
            }
            MouseArea {
                id: deleteArea
                anchors.fill: parent
                enabled: deleteButton.wanted
                onPressed: { page.backspace(); repeatDelay.start() }
                onReleased: { repeatDelay.stop(); repeat.stop() }
                onCanceled: { repeatDelay.stop(); repeat.stop() }
            }
            // Hold: after 0.5 s delete every 100 ms, after ten deletions every 50 ms.
            Timer {
                id: repeatDelay
                interval: 500
                onTriggered: { repeat.ticks = 0; repeat.interval = 100; repeat.start() }
            }
            Timer {
                id: repeat
                property int ticks: 0
                interval: 100
                repeat: true
                onTriggered: {
                    ++ticks
                    page.backspace()
                    if (ticks >= 10)
                        interval = 50
                    if (page.number.length === 0)
                        stop()
                }
            }
        }
    }

    // Current delete repeat step in ms (0 when not repeating); tests read it.
    readonly property int deleteRepeatMs: repeat.running ? repeat.interval : 0

    function dial() {
        if (!app)
            return
        if (page.number === "") {
            // Recall: fill in the last number dialled (a second tap places the call).
            const last = app.callLog.lastOutgoing()
            if (last !== "") {
                page.number = last
                KitHaptics.selection()
            } else {
                KitHaptics.notification(KitHaptics.Warning)
                page.shake()
            }
            return
        }
        if (Fmt.isServiceCode(page.number)) {
            KitHaptics.notification(KitHaptics.Error)
            serviceAlert.present()
            return
        }
        if (app.call(page.number))
            page.clearWhenCovered = true
    }
    // Clear once the call screen is up (or right away when the shell draws the call).
    Connections {
        target: page.app
        function onCallCoveredChanged() {
            if (page.app.callCovered && page.clearWhenCovered) {
                page.number = ""
                page.clearWhenCovered = false
            }
        }
    }
    Timer {
        running: page.clearWhenCovered && page.app !== null && page.app.engine.shellCallUi
        interval: 400
        onTriggered: { page.number = ""; page.clearWhenCovered = false }
    }

    // ----- overlays
    ContextMenu {
        id: editMenu
        objectName: "numberMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const rows = editMenu._active
            if (rows[i].text === "Copy")
                page.app.links.copy(page.number)
            else
                page.paste(page.app.links.clipboard)
        }
    }
    ActionSheet {
        id: addSheet
        objectName: "addNumberSheet"
        anchors.fill: parent
        actions: [{ text: "Create New Contact" }, { text: "Add to Existing Contact" }]
        onTriggered: (i) => page.app.links.open(page.app.links.contactUri(i === 0 ? "new" : "add", page.number))
    }
    Alert {
        id: noVoicemail
        objectName: "noVoicemailAlert"
        anchors.fill: parent
        title: "No voicemail number"
        message: "Set your carrier's voicemail number to call it with a long press on 1."
        actions: [{ text: "Cancel" }, { text: "Set Number", bold: true }]
        onTriggered: (i) => { if (i === 1) page.app.openVoicemailSetup() }
    }
    Alert {
        id: serviceAlert
        objectName: "serviceCodeAlert"
        anchors.fill: parent
        title: "Service codes are not supported yet"
        message: "Codes like " + page.number + " talk to the network, which Phone cannot do yet."
        actions: [{ text: "OK", bold: true }]
    }
}
