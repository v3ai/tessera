import QtQuick
import QtCore
import Tessera.Kit

// The whole calculator: display, keypad, scientific panel and history sheet.
Item {
    id: root
    readonly property alias engine: engine
    property bool sciOpen: false

    readonly property real gap: KitTheme.spacing.m
    readonly property real keyW: (width - 2 * KitTheme.margin - 3 * gap) / 4
    // the keys shrink from circles to stadiums when the scientific panel opens
    readonly property real keyH: sciOpen ? compactKeyH : keyW
    readonly property real compactKeyH: 54
    readonly property real touchMin: 44                 // minimum touch target
    readonly property real sciKeyH: touchMin
    readonly property real displayHeight: 140
    readonly property real valueHeight: 96
    readonly property real valueSize: sciOpen ? 68 : 88
    readonly property real valueSizeMin: 30
    readonly property real toastHeight: 32
    readonly property color accent: KitTheme.orange
    readonly property real sciGap: KitTheme.spacing.s
    readonly property real sciFullH: 4 * sciKeyH + 3 * sciGap
    property real kh: keyH
    property real sh: sciOpen ? sciFullH : 0
    Behavior on kh { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.05 } }
    Behavior on sh { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.05 } }
    readonly property real sciProgress: sciFullH > 0 ? sh / sciFullH : 0
    readonly property real keypadBottom: height - KitTheme.safeBottom - KitTheme.spacing.s
    readonly property real keypadTop: keypadBottom - (5 * kh + 4 * gap)
    readonly property real sciTop: keypadTop - sh - gap * sciProgress

    CalcEngine { id: engine }

    // Original glyphs (24 x 24): delete-left (a tag with an x) and the mode key (a calculator).
    readonly property string deleteGlyph: "M9 5h10.5A1.5 1.5 0 0 1 21 6.5v11a1.5 1.5 0 0 1-1.5 1.5H9l-6-7zM11.5 9.5l5 5M16.5 9.5l-5 5"
    readonly property string modeGlyph: "M7 3h10a1.5 1.5 0 0 1 1.5 1.5v15A1.5 1.5 0 0 1 17 21H7a1.5 1.5 0 0 1-1.5-1.5v-15A1.5 1.5 0 0 1 7 3zM8.5 6.5h7v3h-7zM9 13h.01M12 13h.01M15 13h.01M9 17h.01M12 17h.01M15 17h.01"
    // Screen reader names of the keys.
    readonly property var spokenNames: ({
        "negate": "plus minus", "percent": "percent", "div": "divide", "mul": "multiply",
        "sub": "minus", "add": "plus", "equals": "equals", "dot": "decimal point", "mode": "mode",
        "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four", "5": "five",
        "6": "six", "7": "seven", "8": "eight", "9": "nine"
    })

    // History survives restarts: a small ini under AppDataLocation (tests point it at a temp file).
    // Mock mode (screenshots, TESSERA_MOCK=1) never touches the real file and starts clean: it uses a
    // temp file with a name of its own, so two instances (or users) never share or fight over one.
    readonly property string _mockName: "/tessera-calculator-mock-" + Date.now().toString(36) + Math.random().toString(36).slice(2, 8) + ".ini"
    property string historyFile: KitSettings.mock
        ? StandardPaths.writableLocation(StandardPaths.TempLocation) + _mockName
        : StandardPaths.writableLocation(StandardPaths.AppDataLocation) + "/calculator-history.ini"
    property bool freshStart: false
    property bool _restored: false
    Settings {
        id: store
        location: "file://" + root.historyFile.toString().replace(/^file:\/\//, "")
        property string history: "[]"
        property bool scientific: false
    }
    function _restoreHistory() {
        try {
            engine.setHistory(JSON.parse(store.history))
        } catch (e) {
            engine.setHistory([])
        }
        _restored = true
    }
    Component.onCompleted: {
        if (freshStart) {
            store.history = "[]"
            store.scientific = false
            store.sync()
        }
        _restoreHistory()
        sciOpen = store.scientific
    }
    onSciOpenChanged: {
        if (_restored && store.scientific !== sciOpen) {
            store.scientific = sciOpen
            store.sync()
        }
    }
    function setMode(scientific) {
        if (scientific === sciOpen)
            return
        KitHaptics.selection()
        sciOpen = scientific
    }
    Connections {
        target: engine
        function onHistoryChanged() {
            if (root._restored) {
                store.setValue("history", JSON.stringify(engine.history))
                store.sync()
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        z: -1
        color: KitTheme.groupedBackground
    }

    // ------------------------------------------------------------ clipboard
    TextEdit {
        id: clip
        visible: false
        objectName: "clipboard"
    }
    function copyValue() {
        const t = engine.plainText()
        if (t === "")
            return
        clip.text = t
        clip.selectAll()
        clip.copy()
        KitHaptics.notification(KitHaptics.Success)
        toast.show("Copied")
    }
    function pasteValue() {
        clip.text = ""
        clip.paste()
        if (engine.setText(clip.text)) {
            KitHaptics.impact(KitHaptics.Light)
        } else {
            KitHaptics.notification(KitHaptics.Warning)
            toast.show("Not a number")
        }
    }

    // ------------------------------------------------------------ top controls
    // History: a list glyph at the top-left (the mode key on the keypad switches Basic /
    // Scientific).
    Item {
        id: historyButton
        objectName: "historyButton"
        x: KitTheme.margin - (width - 24) / 2
        y: KitTheme.safeTop + KitTheme.spacing.m
        width: root.touchMin
        height: root.touchMin
        Accessible.role: Accessible.Button
        Accessible.name: "History"
        Accessible.onPressAction: historySheet.present("medium")
        KitIcon {
            anchors.centerIn: parent
            name: "list"
            size: 24
            color: root.accent
            opacity: historyArea.pressed ? 0.45 : 1
        }
        MouseArea {
            id: historyArea
            anchors.fill: parent
            onClicked: {
                KitHaptics.selection()
                historySheet.present("medium")
            }
        }
    }

    // ------------------------------------------------------------ display
    Item {
        id: displayArea
        objectName: "displayArea"
        x: KitTheme.margin
        width: parent.width - 2 * KitTheme.margin
        height: root.displayHeight
        y: root.sciTop - KitTheme.spacing.s - height

        KitSpring { id: dragSpring; preset: KitMotion.interactive }
        KitSpring { id: shake; response: 0.28; dampingFraction: 0.3 }

        Connections {
            target: engine
            function onErrorChanged() {
                if (engine.error) {
                    KitHaptics.notification(KitHaptics.Error)
                    shake.snapTo(0)
                    shake.velocity = 900
                    shake.animateTo(0)
                }
            }
        }

        Item {
            id: texts
            anchors.fill: parent
            transform: Translate { x: dragSpring.value + shake.value }

            KitText {
                objectName: "angleMode"
                anchors.left: parent.left
                anchors.verticalCenter: exprText.verticalCenter
                visible: root.sciOpen
                text: engine.deg ? "Deg" : "Rad"
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
            KitText {
                id: exprText
                objectName: "expression"
                anchors.left: parent.left
                anchors.leftMargin: root.sciOpen ? 48 : 0
                anchors.right: parent.right
                anchors.bottom: valueText.top
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                text: engine.expression
                font: KitTheme.callout
                color: KitTheme.secondaryLabel
            }
            Text {
                id: valueText
                objectName: "display"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: root.valueHeight
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignBottom
                text: engine.display
                color: KitTheme.label
                font.family: KitTheme.displayFontFamily
                font.pixelSize: root.valueSize
                font.weight: Font.Light
                fontSizeMode: Text.Fit
                minimumPixelSize: root.valueSizeMin
                maximumLineCount: 1
                wrapMode: Text.NoWrap
                textFormat: Text.PlainText
            }
        }

        // Swipe sideways (either direction) to delete ONE digit per gesture: recognised once the
        // finger moved 24 pt mostly horizontally (|dx| > 2|dy|); the number only nudges (<= 8 pt)
        // and springs back. Hold for the Copy / Paste callout.
        MouseArea {
            id: displayTouch
            objectName: "displayTouch"
            anchors.fill: parent
            property real originX: 0
            property real originY: 0
            property bool swiped: false
            property bool moved: false
            readonly property real threshold: 24
            readonly property real nudge: 8
            onPressed: mouse => {
                originX = mouse.x
                originY = mouse.y
                swiped = false
                moved = false
                dragSpring.snapTo(0)
            }
            onPositionChanged: mouse => {
                const dx = mouse.x - originX
                const dy = mouse.y - originY
                if (Math.abs(dx) > 10 || Math.abs(dy) > 10)
                    moved = true
                if (engine.clearLabel === "C" || swiped)
                    dragSpring.snapTo(nudge * Math.tanh(dx / (4 * nudge)))
                if (!swiped && Math.abs(dx) >= threshold && Math.abs(dx) > 2 * Math.abs(dy)) {
                    swiped = true
                    if (engine.backspace())
                        KitHaptics.selection()
                }
            }
            onReleased: dragSpring.animateTo(0)
            onCanceled: dragSpring.animateTo(0)
            onPressAndHold: mouse => {
                if (swiped || moved)
                    return
                callout.openAt(mouse.x)
            }
        }

        // "Copied" confirmation
        Rectangle {
            id: toast
            objectName: "toast"
            property string text
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: toastLabel.implicitWidth + 2 * KitTheme.spacing.l
            height: root.toastHeight
            radius: height / 2
            color: KitTheme.fill
            opacity: shown ? 1 : 0
            property bool shown: false
            Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
            function show(t) {
                text = t
                shown = true
                hideTimer.restart()
            }
            Timer { id: hideTimer; interval: 1200; onTriggered: toast.shown = false }
            KitText {
                id: toastLabel
                anchors.centerIn: parent
                text: toast.text
                font: KitTheme.subheadline
                color: KitTheme.label
            }
        }
    }

    // ------------------------------------------------------------ scientific panel
    Item {
        id: sciPanel
        objectName: "sciPanel"
        x: KitTheme.margin
        y: root.sciTop
        width: parent.width - 2 * KitTheme.margin
        height: root.sh
        clip: true
        visible: root.sh > 0.5
        opacity: root.sciProgress

        readonly property real colW: (width - 4 * root.sciGap) / 5
        readonly property bool second: engine.second
        readonly property var keys: [
            [ { l: "(", k: "(" }, { l: ")", k: ")" }, { l: "x²", k: "sq" }, { l: "x³", k: "cube" }, { l: "x^y", k: "^" } ],
            [ { l: "1/x", k: "inv" }, { l: "√x", k: "sqrt" }, { l: "3√x", k: "cbrt" }, { l: "y√x", k: "root" }, { l: "x!", k: "fact" } ],
            [ { l: second ? "asin" : "sin", k: second ? "asin" : "sin" }, { l: second ? "acos" : "cos", k: second ? "acos" : "cos" },
              { l: second ? "atan" : "tan", k: second ? "atan" : "tan" }, { l: second ? "e^x" : "ℓn", k: second ? "exp" : "ln" },
              { l: second ? "10^x" : "log", k: second ? "tenpow" : "log" } ],
            [ { l: "2nd", k: "second" }, { l: "π", k: "π" }, { l: "e", k: "e" }, { l: "Rand", k: "rand" }, { l: engine.deg ? "Deg" : "Rad", k: "angle" } ]
        ]

        Repeater {
            model: 20
            delegate: CalcKey {
                required property int index
                readonly property int row: Math.floor(index / 5)
                readonly property int col: index % 5
                readonly property var def: sciPanel.keys[row][col]
                objectName: "sci_" + def.k
                x: col * (sciPanel.colW + root.sciGap)
                y: row * (root.sciKeyH + root.sciGap)
                width: sciPanel.colW
                height: root.sciKeyH
                kind: (def.k === "second" && engine.second) ? "op" : "sci"
                accent: root.accent
                fontScale: 0.42
                label: def.l
                onActivated: {
                    if (def.k === "second")
                        engine.second = !engine.second
                    else if (def.k === "angle")
                        engine.setDeg(!engine.deg)
                    else
                        engine.press(def.k)
                }
            }
        }
    }

    // ------------------------------------------------------------ keypad
    readonly property var padKeys: [
        { id: "clear", kind: "func", col: 0, row: 0 }, { id: "negate", l: "±", kind: "func", col: 1, row: 0 },
        { id: "percent", l: "%", kind: "func", col: 2, row: 0 }, { id: "div", l: "÷", k: "÷", kind: "op", col: 3, row: 0 },
        { id: "7", l: "7", k: "7", col: 0, row: 1 }, { id: "8", l: "8", k: "8", col: 1, row: 1 },
        { id: "9", l: "9", k: "9", col: 2, row: 1 }, { id: "mul", l: "×", k: "×", kind: "op", col: 3, row: 1 },
        { id: "4", l: "4", k: "4", col: 0, row: 2 }, { id: "5", l: "5", k: "5", col: 1, row: 2 },
        { id: "6", l: "6", k: "6", col: 2, row: 2 }, { id: "sub", l: "−", k: "−", kind: "op", col: 3, row: 2 },
        { id: "1", l: "1", k: "1", col: 0, row: 3 }, { id: "2", l: "2", k: "2", col: 1, row: 3 },
        { id: "3", l: "3", k: "3", col: 2, row: 3 }, { id: "add", l: "+", k: "+", kind: "op", col: 3, row: 3 },
        { id: "mode", kind: "digit", col: 0, row: 4 }, { id: "0", l: "0", k: "0", col: 1, row: 4 },
        { id: "dot", l: ".", k: ".", col: 2, row: 4 },
        { id: "equals", l: "=", k: "=", kind: "op", col: 3, row: 4 }
    ]

    Repeater {
        model: root.padKeys
        delegate: CalcKey {
            id: padKey
            required property var modelData
            objectName: "key_" + modelData.id
            readonly property bool deletes: modelData.id === "clear" && engine.clearLabel === "C"
            x: KitTheme.margin + modelData.col * (root.keyW + root.gap)
            y: root.keypadTop + modelData.row * (root.kh + root.gap)
            width: root.keyW
            height: root.kh
            kind: modelData.kind || "digit"
            accent: root.accent
            // the clear key is a delete-left key while a number is being typed
            label: modelData.id === "clear" ? (deletes ? "Delete" : "AC")
                 : modelData.id === "mode" ? "Mode" : modelData.l
            glyph: deletes ? root.deleteGlyph : modelData.id === "mode" ? root.modeGlyph : ""
            Accessible.name: modelData.id === "clear" ? (deletes ? "delete" : "all clear")
                             : (root.spokenNames[modelData.id] || label)
            selected: kind === "op" && modelData.k !== "=" && engine.pendingOp === modelData.k
            onActivated: {
                switch (modelData.id) {
                case "clear":
                    if (!deletes || !engine.backspace())
                        engine.clear()
                    break
                case "mode": modeMenu.popupFrom(padKey, padKey.width / 2, 0, [
                        root.sciOpen ? { text: "Basic" } : { text: "Basic", icon: "check" },
                        root.sciOpen ? { text: "Scientific", icon: "check" } : { text: "Scientific" } ]); break
                case "negate": engine.negate(); break
                case "percent": engine.percent(); break
                case "equals": engine.press("="); break
                default: engine.press(modelData.k)
                }
            }
        }
    }

    // ------------------------------------------------------------ overlays
    ContextMenu {
        id: modeMenu
        objectName: "modeMenu"
        anchors.fill: parent
        onTriggered: index => root.setMode(index === 1)
    }

    // Small Copy / Paste callout above the number (Paste only with a number on the clipboard).
    MouseArea {
        objectName: "calloutDismiss"
        anchors.fill: parent
        visible: callout.shown
        z: 9
        onPressed: callout.shown = false
    }
    Rectangle {
        id: callout
        objectName: "editCallout"
        property bool shown: false
        property bool canPaste: false
        z: 10
        visible: opacity > 0
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        width: calloutRow.width
        height: 38
        radius: KitTheme.radius.small
        color: KitTheme.label
        y: displayArea.y + displayArea.height - root.valueHeight - height - KitTheme.spacing.xs
        x: KitTheme.margin
        function openAt(px) {
            clip.text = ""
            clip.paste()
            canPaste = /^\s*-?([0-9][0-9,]*)?(\.[0-9]+)?\s*$/.test(clip.text) && /[0-9]/.test(clip.text)
            const want = displayArea.x + px - width / 2
            x = Math.max(KitTheme.margin, Math.min(root.width - KitTheme.margin - width, want))
            shown = true
            KitHaptics.impact(KitHaptics.Medium)
        }
        Row {
            id: calloutRow
            height: parent.height
            Repeater {
                model: callout.canPaste ? ["Copy", "Paste"] : ["Copy"]
                delegate: Item {
                    required property string modelData
                    required property int index
                    objectName: "callout" + modelData
                    width: calloutText.implicitWidth + 2 * KitTheme.spacing.l
                    height: callout.height
                    Rectangle {
                        visible: index > 0
                        width: KitTheme.hairline
                        height: parent.height - 2 * KitTheme.spacing.s
                        anchors.verticalCenter: parent.verticalCenter
                        color: KitTheme.secondaryLabel
                    }
                    KitText {
                        id: calloutText
                        anchors.centerIn: parent
                        text: modelData
                        font: KitTheme.subheadline
                        color: KitTheme.background
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            callout.shown = false
                            if (modelData === "Copy")
                                root.copyValue()
                            else
                                root.pasteValue()
                        }
                    }
                }
            }
        }
    }

    Sheet {
        id: historySheet
        objectName: "historySheet"
        anchors.fill: parent
        title: "History"
        leading: NavButton {
            objectName: "historyClear"
            text: "Clear"
            destructive: true
            enabled: engine.history.length > 0
            onClicked: engine.clearHistory()
        }
        trailing: NavButton {
            objectName: "historyDone"
            text: "Done"
            bold: true
            onClicked: historySheet.dismiss()
        }

        GroupedListView {
            id: historyList
            objectName: "historyList"
            anchors.fill: parent
            visible: engine.history.length > 0
            model: engine.history.slice().reverse()
            rowDelegate: Component {
                ListRow {
                    required property var model
                    required property int index
                    objectName: "historyRow" + index
                    title: model.modelData.result
                    subtitle: model.modelData.expression
                    onClicked: {
                        engine.useValue(model.modelData.plain)
                        historySheet.dismiss()
                    }
                }
            }
        }
        EmptyState {
            objectName: "historyEmpty"
            anchors.fill: parent
            visible: engine.history.length === 0
            iconName: "clock"
            title: "No history yet"
            message: "Results you calculate show up here."
        }
    }
}
