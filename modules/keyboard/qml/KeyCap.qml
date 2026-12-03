// KeyCap - one key of KeyboardView, drawn from a KeyboardEngine `keys` entry.
// objectName "key_<id>" (key_q, key_shift, key_delete, key_space, key_return, key_mode, ...).
import QtQuick
import Tessera.Core

Item {
    id: key
    // The engine `keys` entry this cap shows (KeyboardView keeps a pool of caps and
    // rebinds them when the layout changes).
    property var modelData
    property KeyboardEngine engine
    // Set by KeyboardView for the caps whose state changes (a binding here would be
    // evaluated by every cap on every touch).
    property bool pressed: false
    property var pressedKeys: null         // not used any more; kept for tools that look for it
    property real contentOpacity: 1        // trackpad mode fades labels and fills
    property string spaceText: "space"

    readonly property string type: modelData.type
    readonly property bool isReturn: type === "return"
    readonly property bool actionStyle: isReturn && engine.returnAction && engine.returnEnabled
    readonly property bool disabled: (isReturn && !engine.returnEnabled) || (type === "shift" && !engine.shiftEnabled)
    readonly property bool letterCase: type === "char" && engine.layer === "letters" && engine.shiftState !== "off"
    // What the key shows: the character (respecting shift), a function word, or a glyph.
    readonly property string text: {
        if (type === "char" || type === "pad")
            return letterCase ? modelData.text.toUpperCase() : modelData.text
        if (isReturn)
            return engine.returnLabel
        if (type === "space")
            return spaceText
        return modelData.label
    }
    readonly property string glyph: {
        if (type === "shift")
            return engine.shiftState === "capsLock" ? "capsLock" : engine.shiftState === "shifted" ? "shiftOn" : "shift"
        if (type === "delete")
            return pressed ? "deleteOn" : "delete"
        if (isReturn && engine.returnLabel === "")
            return "return"
        return ""
    }

    objectName: modelData.id !== "" ? "key_" + modelData.id : ""
    x: modelData.x
    y: modelData.y
    width: modelData.width
    height: modelData.height
    // The shift key exposes its state as an Item state ("off" | "shifted" | "capsLock").
    states: [ State { name: "off" }, State { name: "shifted" }, State { name: "capsLock" } ]
    state: type === "shift" ? engine.shiftState : ""

    Accessible.role: Accessible.Button
    Accessible.name: {
        switch (type) {
        case "char": case "pad": return text
        case "shift": return engine.shiftState === "capsLock" ? "Caps Lock" : "Shift"
        case "delete": return "Delete"
        case "space": return "Space"
        case "return": return engine.returnLabel !== "" ? engine.returnLabel : "Return"
        case "mode": return engine.layer === "letters" ? "Numbers" : "Letters"
        case "symbols": return engine.layer === "symbols" ? "Numbers" : "Symbols"
        case "phoneSwitch": return modelData.label
        default: return ""
        }
    }

    Rectangle {
        id: cap
        objectName: "cap"
        anchors.fill: parent
        radius: key.type === "pad" || key.type === "phoneSwitch" || (key.type === "delete" && !key.modelData.cap)
                ? KbStyle.padKeyRadius : KbStyle.keyRadius
        visible: key.modelData.cap || key.pressed
        opacity: key.contentOpacity
        color: key.actionStyle ? (key.pressed ? Qt.darker(KbStyle.actionFill, 1.15) : KbStyle.actionFill)
             : key.pressed ? KbStyle.keyFillPressed : KbStyle.keyFill
    }

    readonly property color labelColor: key.disabled ? KbStyle.disabledLabel
                                       : key.actionStyle ? KbStyle.actionLabel : KbStyle.keyLabel

    Text {
        id: label
        objectName: "label"
        visible: key.glyph === "" && key.text !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: key.type === "pad" && key.modelData.sub !== "" ? -6 : (key.type === "char" && !key.letterCase && key.engine.layer === "letters" ? -1.5 : 0)
        text: key.text
        opacity: key.contentOpacity
        color: key.labelColor
        font.family: Theme.fontFamily
        font.weight: KbStyle.labelWeight
        font.pixelSize: key.type === "pad" ? (key.modelData.text.length === 1 && /[0-9]/.test(key.modelData.text) ? KbStyle.padDigitSize : KbStyle.letterSize)
                      : (key.type === "char" && key.modelData.text.length === 1) ? KbStyle.letterSize
                      : KbStyle.functionSize
    }
    Text {
        visible: key.type === "pad" && key.modelData.sub !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: label.bottom
        anchors.topMargin: -4
        text: key.modelData.sub
        opacity: key.contentOpacity
        color: key.labelColor
        font.family: Theme.fontFamily
        font.weight: Font.DemiBold
        font.pixelSize: KbStyle.padLettersSize
        font.letterSpacing: KbStyle.padLettersSpacing
    }
    KbGlyph {
        anchors.centerIn: parent
        visible: key.glyph !== ""
        name: key.glyph
        // Both looks of the keys that change glyph while typing are built once.
        preload: key.type === "delete" ? ["delete", "deleteOn"]
               : key.type === "shift" ? ["shift", "shiftOn", "capsLock"] : []
        size: key.type === "delete" && !key.modelData.cap ? 28 : 24
        opacity: key.contentOpacity
        color: key.labelColor
        knockoutColor: cap.visible ? cap.color : KbStyle.panelFallback
    }
}
