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
    readonly property color accent: KitTheme.indigo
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

    // History survives restarts: a small ini under AppDataLocation (tests point it at a temp file).
    property string historyFile: StandardPaths.writableLocation(StandardPaths.AppDataLocation) + "/calculator-history.ini"
    property bool _restored: false
    Settings {
        id: store
        location: "file://" + root.historyFile.toString().replace(/^file:\/\//, "")
        property string history: "[]"
    }
    function _restoreHistory() {
        try {
            engine.setHistory(JSON.parse(store.history))
        } catch (e) {
            engine.setHistory([])
        }
        _restored = true
    }
    Component.onCompleted: _restoreHistory()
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
    Row {
        id: controls
        x: KitTheme.margin
        y: KitTheme.spacing.m
        spacing: KitTheme.spacing.s
        Rectangle {
            objectName: "sciToggle"
            width: root.touchMin
            height: root.touchMin
            radius: root.touchMin / 2
            color: root.sciOpen ? root.accent : KitTheme.fill
            Behavior on color { ColorAnimation { duration: KitMotion.fast } }
            KitText {
                anchors.centerIn: parent
                text: "fx"
                font.family: KitTheme.headline.family
                font.pixelSize: KitTheme.headline.pixelSize
                font.weight: KitTheme.headline.weight
                font.italic: true
                color: root.sciOpen ? KitTheme.background : KitTheme.label
            }
            MouseArea {
                anchors.fill: parent
                onPressed: {
                    KitHaptics.selection()
                    root.sciOpen = !root.sciOpen
                }
            }
        }
        KitText {
            objectName: "angleMode"
            anchors.verticalCenter: parent.verticalCenter
            visible: root.sciOpen
            text: engine.deg ? "Deg" : "Rad"
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }

    Rectangle {
        id: historyButton
        objectName: "historyButton"
        x: parent.width - KitTheme.margin - width
        y: KitTheme.spacing.m
        width: root.touchMin
        height: root.touchMin
        radius: root.touchMin / 2
        color: KitTheme.fill
        KitIcon {
            anchors.centerIn: parent
            name: "clock"
            size: KitTheme.iconTile - 7
            color: KitTheme.label
        }
        MouseArea {
            anchors.fill: parent
            onPressed: {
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
                id: exprText
                objectName: "expression"
                anchors.left: parent.left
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

        // swipe sideways to delete the last digit; hold for Copy / Paste
        MouseArea {
            id: displayTouch
            objectName: "displayTouch"
            anchors.fill: parent
            property real originX: 0
            property bool swiped: false
            readonly property real step: 36
            onPressed: mouse => {
                originX = mouse.x
                swiped = false
                dragSpring.snapTo(0)
            }
            onPositionChanged: mouse => {
                const dx = mouse.x - originX
                dragSpring.snapTo(KitMotion.rubberBand(dx, 160, 0.6))
                if (Math.abs(dx) >= step) {
                    swiped = true
                    originX = mouse.x
                    if (engine.backspace())
                        KitHaptics.selection()
                }
            }
            onReleased: dragSpring.animateTo(0)
            onCanceled: dragSpring.animateTo(0)
            onPressAndHold: mouse => {
                if (swiped || Math.abs(mouse.x - originX) > 10)
                    return
                displayMenu.popupFrom(displayTouch, mouse.x, mouse.y)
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
        { id: "0", l: "0", k: "0", col: 0, row: 4, span: 2 }, { id: "dot", l: ".", k: ".", col: 2, row: 4 },
        { id: "equals", l: "=", k: "=", kind: "op", col: 3, row: 4 }
    ]

    Repeater {
        model: root.padKeys
        delegate: CalcKey {
            required property var modelData
            objectName: "key_" + modelData.id
            readonly property int span: modelData.span || 1
            x: KitTheme.margin + modelData.col * (root.keyW + root.gap)
            y: root.keypadTop + modelData.row * (root.kh + root.gap)
            width: span * root.keyW + (span - 1) * root.gap
            height: root.kh
            kind: modelData.kind || "digit"
            accent: root.accent
            alignLeft: span > 1
            label: modelData.id === "clear" ? engine.clearLabel : modelData.l
            selected: kind === "op" && modelData.k !== "=" && engine.pendingOp === modelData.k
            onActivated: {
                switch (modelData.id) {
                case "clear": engine.clear(); break
                case "negate": engine.negate(); break
                case "percent": engine.percent(); break
                case "equals": KitHaptics.impact(KitHaptics.Light); engine.press("="); break
                default: engine.press(modelData.k)
                }
            }
        }
    }

    // ------------------------------------------------------------ overlays
    ContextMenu {
        id: displayMenu
        objectName: "displayMenu"
        anchors.fill: parent
        items: [ { text: "Copy", icon: "copy" }, { text: "Paste", icon: "tray" } ]
        onTriggered: index => {
            if (index === 0)
                root.copyValue()
            else
                root.pasteValue()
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
