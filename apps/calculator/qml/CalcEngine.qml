import QtQml
import "engine.js" as Core

// QML face of the calculator state machine (engine.js). Every key is a method; the properties
// mirror the engine after each key so bindings update.
QtObject {
    id: root

    property var _calc: Core.create()

    property string display: "0"
    property string expression: ""
    property string clearLabel: "AC"
    property string pendingOp: ""
    property bool error: false
    property bool deg: true
    property bool second: false
    property var history: []
    // bumps on every key: the UI uses it to restart the display's pop animation
    property int revision: 0

    function _sync() {
        display = _calc.display()
        expression = _calc.expression()
        clearLabel = _calc.clearLabel()
        pendingOp = _calc.pendingOp()
        error = _calc.error
        history = _calc.history.slice()
        revision++
    }

    function digit(d) { _calc.digit(String(d)); _sync() }
    function dot() { _calc.dot(); _sync() }
    function negate() { _calc.negate(); _sync() }
    function percent() { _calc.percent(); _sync() }
    function clear() { _calc.clear(); _sync() }
    function op(sym) { _calc.op(sym); _sync() }
    function openParen() { _calc.openParen(); _sync() }
    function closeParen() { _calc.closeParen(); _sync() }
    function equals() { _calc.equals(); _sync() }
    function unary(name) { _calc.unary(name); _sync() }
    function constant(name) { _calc.constant(name); _sync() }
    function backspace() { const r = _calc.backspace(); _sync(); return r }
    function setText(t) { const r = _calc.setText(t); _sync(); return r }
    function useValue(v) { _calc.useValue(v); _sync() }
    function setHistory(list) { _calc.setHistory(list); _sync() }
    function clearHistory() { _calc.clearHistory(); _sync() }
    function setDeg(on) { _calc.setDeg(on); deg = on }
    function plainText() { return _calc.plainText() }

    // Keys by name, for tests, scripts and the keypad: "7", ".", "+", "=", "C", "sin" ...
    function press(key) {
        if (/^[0-9]$/.test(key)) digit(key)
        else if (key === ".") dot()
        else if (key === "+/-") negate()
        else if (key === "%") percent()
        else if (key === "AC" || key === "C") clear()
        else if (key === "=") equals()
        else if (key === "(") openParen()
        else if (key === ")") closeParen()
        else if (["+", "−", "×", "÷", "^", "root"].indexOf(key) >= 0) op(key)
        else if (["π", "e", "rand"].indexOf(key) >= 0) constant(key)
        else unary(key)
    }
    // "12+3*4=" style input for tests (ASCII - * / are accepted)
    function type(text) {
        const map = { "-": "−", "*": "×", "/": "÷" }
        const tokens = text.match(/asin|acos|atan|sin|cos|tan|ln|log|exp|tenpow|cbrt|fact|sqrt|sq|cube|inv|rand|\+\/-|AC|root|\S/g) || []
        for (const t of tokens)
            press(map[t] || (t === "√" ? "sqrt" : t))
    }

    Component.onCompleted: _sync()
}
