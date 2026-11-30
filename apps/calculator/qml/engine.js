.pragma library
.import "big.js" as Big
// Calculator engine: exact decimal arithmetic on arbitrary-precision integers (big.js) plus the
// key-by-key state machine of a phone calculator (chained operations with precedence, percent,
// repeat-equals, parentheses). No QML, no I/O: tested through CalcEngine / tst_engine.qml.
//
// A Decimal is { s: Big, e: int } and means s * 10^-e, always normalised (no trailing zero
// in s unless s is 0). + - * and integer powers are exact; division and roots carry 40
// significant digits; transcendental functions go through doubles and keep 15 digits.

var DIV_DIGITS = 40
var MAX_DIGITS = 120        // exact results are rounded beyond this
var ENTRY_DIGITS = 15
var RESULT_DIGITS = 12

function CalcError(msg) { this.message = msg }

function digits(x) { return Big.digits(x.s) }

var BZERO = Big.fromNumber(0)
var BONE = Big.fromNumber(1)
var BTWO = Big.fromNumber(2)

function mk(s, e) {
    if (Big.isZero(s))
        return { s: BZERO, e: 0 }
    if (Big.lastDigit(s) === 0) {               // strip trailing zeros
        const str = Big.toString(s)
        const stripped = str.replace(/0+$/, "")
        e -= str.length - stripped.length
        s = Big.fromString(stripped)
    }
    return { s: s, e: e }
}

function parse(str) {
    const m = /^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$/.exec(String(str).trim())
    if (!m)
        return null
    const ip = m[2] || "", fp = m[3] || ""
    if (ip.length + fp.length === 0)
        return null
    return mk(Big.fromString((m[1] === "-" ? "-" : "") + ip + fp), fp.length - (m[4] ? parseInt(m[4], 10) : 0))
}

var ZERO = mk(BZERO, 0)
var ONE = mk(BONE, 0)
var TEN = parse("10")
var PI = parse("3.14159265358979323846264338327950288")
var E = parse("2.71828182845904523536028747135266250")

function fromNumber(v) {
    if (!isFinite(v))
        throw new CalcError("range")
    if (v === 0)
        return ZERO
    return parse(v.toPrecision(15))
}

function toNumber(x) { return Number(Big.toString(x.s) + "e" + (-x.e)) }

function isZero(x) { return Big.isZero(x.s) }
function sign(x) { return Big.sign(x.s) }
function neg(x) { return mk(Big.neg(x.s), x.e) }
// decimal exponent of the leading digit (1234 -> 3, 0.05 -> -2)
function magnitude(x) { return digits(x) - x.e - 1 }

function roundSig(x, n) {
    const d = digits(x)
    if (isZero(x) || d <= n)
        return x
    const drop = d - n
    const p = Big.pow10(drop)
    const t = Big.divMod(x.s, p)
    let q = t.q
    if (Big.cmp(Big.mul(Big.abs(t.r), BTWO), p) >= 0)
        q = Big.add(q, Big.fromNumber(sign(x)))
    return mk(q, x.e - drop)
}

function cap(x) { return roundSig(x, MAX_DIGITS) }

function align(a, b) {
    const e = Math.max(a.e, b.e)
    return { a: Big.mulPow10(a.s, e - a.e), b: Big.mulPow10(b.s, e - b.e), e: e }
}

function add(a, b) { const t = align(a, b); return mk(Big.add(t.a, t.b), t.e) }
function sub(a, b) { const t = align(a, b); return mk(Big.sub(t.a, t.b), t.e) }
function mul(a, b) { return cap(mk(Big.mul(a.s, b.s), a.e + b.e)) }

function cmp(a, b) {
    const t = align(a, b)
    return Big.cmp(t.a, t.b)
}

function div(a, b) {
    if (isZero(b))
        throw new CalcError("divide by zero")
    if (isZero(a))
        return ZERO
    const k = Math.max(0, DIV_DIGITS + digits(b) - digits(a) + 2)
    const q = Big.divMod(Big.mulPow10(a.s, k), b.s).q
    return roundSig(mk(q, a.e - b.e + k), DIV_DIGITS)
}

function isInteger(x) { return x.e <= 0 }

function intValue(x) {          // Number for integers below 1e15, else NaN
    if (!isInteger(x) || digits(x) - x.e > 15)
        return NaN
    return Big.toNumber(Big.mulPow10(x.s, -x.e))
}

function checked(v) {
    if (isNaN(v) || !isFinite(v))
        throw new CalcError("range")
    return v
}

function pow(a, b) {
    const n = intValue(b)
    if (!isNaN(n)) {
        if (n === 0)
            return ONE
        const m = Math.abs(n)
        if (m <= 4000 && digits(a) * m <= 20000) {
            let result = ONE, base = a, k = m
            while (k > 0) {
                if (k % 2 === 1)
                    result = mul(result, base)
                k = Math.floor(k / 2)
                if (k > 0)
                    base = mul(base, base)
            }
            return n < 0 ? div(ONE, result) : result
        }
    }
    if (isZero(a) && sign(b) < 0)
        throw new CalcError("divide by zero")
    return fromNumber(checked(Math.pow(toNumber(a), toNumber(b))))
}

function isqrt(n) {             // floor(sqrt(n)) for a non-negative Big
    if (Big.cmp(n, BTWO) < 0)
        return n
    let x = Big.pow10(Math.ceil(Big.digits(n) / 2))     // an upper bound
    for (;;) {
        const y = Big.divMod(Big.add(x, Big.divMod(n, x).q), BTWO).q
        if (Big.cmp(y, x) >= 0)
            return x
        x = y
    }
}

function sqrt(x) {
    if (sign(x) < 0)
        throw new CalcError("domain")
    if (isZero(x))
        return ZERO
    let s = x.s, e = x.e
    if (((e % 2) + 2) % 2 === 1) {
        s = Big.mulPow10(s, 1)
        e += 1
    }
    const k = Math.max(0, Math.ceil((2 * (DIV_DIGITS + 5) - Big.digits(s)) / 2))
    return roundSig(mk(isqrt(Big.mulPow10(s, 2 * k)), (e + 2 * k) / 2), DIV_DIGITS)
}

function cbrt(x) { return fromNumber(Math.cbrt(toNumber(x))) }

function root(x, y) {           // y-th root of x
    if (isZero(y))
        throw new CalcError("divide by zero")
    if (sign(x) < 0) {
        const n = intValue(y)
        if (isNaN(n) || Math.abs(n) % 2 !== 1)
            throw new CalcError("domain")
        return neg(root(neg(x), y))
    }
    if (isZero(x))
        return ZERO
    return fromNumber(checked(Math.pow(toNumber(x), 1 / toNumber(y))))
}

function factorial(x) {
    const n = intValue(x)
    if (isNaN(n) || n < 0 || n > 170)
        throw new CalcError("domain")
    let r = BONE
    for (let i = 2; i <= n; ++i)
        r = Big.mul(r, Big.fromNumber(i))
    return mk(r, 0)
}

function mod(x, m) {            // non-negative remainder
    const t = align(x, m)
    let r = Big.divMod(t.a, t.b).r
    if (Big.sign(r) < 0)
        r = Big.add(r, t.b)
    return mk(r, t.e)
}

function snap(v) { return Math.abs(v) < 1e-15 ? 0 : v }

var D90 = parse("90"), D180 = parse("180"), D360 = parse("360")

function trig(fn, x, deg) {
    if (deg) {
        const q = div(mod(x, D360), D90)
        if (isInteger(q)) {
            const k = Big.toNumber(Big.mulPow10(q.s, -q.e))     // quarter turns, 0..3
            const v = { sin: [0, 1, 0, -1], cos: [1, 0, -1, 0], tan: [0, null, 0, null] }[fn][k]
            if (v === null)
                throw new CalcError("domain")
            return fromNumber(v)
        }
        x = mul(x, div(PI, D180))
    }
    return fromNumber(snap(Math[fn](toNumber(x))))
}

function invTrig(fn, x, deg) {
    const v = toNumber(x)
    if ((fn === "asin" || fn === "acos") && Math.abs(v) > 1)
        throw new CalcError("domain")
    let r = Math[fn](v)
    if (deg)
        r = r * 180 / Math.PI
    return fromNumber(snap(r))
}

// ----------------------------------------------------------------- formatting

function plain(x) {
    if (isZero(x))
        return "0"
    const sg = sign(x) < 0 ? "-" : ""
    let d = Big.toString(Big.abs(x.s))
    if (x.e <= 0)
        return sg + d + "0".repeat(-x.e)
    if (d.length <= x.e)
        d = "0".repeat(x.e - d.length + 1) + d
    return sg + d.slice(0, d.length - x.e) + "." + d.slice(d.length - x.e)
}

function group(intPart) { return intPart.replace(/\B(?=(\d{3})+(?!\d))/g, ",") }

function groupText(t) {
    const negative = t[0] === "-"
    const body = negative ? t.slice(1) : t
    const dot = body.indexOf(".")
    const ip = dot < 0 ? body : body.slice(0, dot)
    return (negative ? "-" : "") + group(ip) + (dot < 0 ? "" : body.slice(dot))
}

function fmt(x, sig) {
    const whole = isInteger(x) && magnitude(x) < ENTRY_DIGITS      // whole numbers keep every digit
    const r = whole ? x : roundSig(x, sig || RESULT_DIGITS)
    if (isZero(r))
        return "0"
    const mag = magnitude(r)
    if (mag >= ENTRY_DIGITS || mag < -9) {
        const d = Big.toString(Big.abs(r.s))
        const mant = d[0] + (d.length > 1 ? "." + d.slice(1) : "")
        return (sign(r) < 0 ? "-" : "") + mant + "e" + mag
    }
    return groupText(plain(r))
}

// ------------------------------------------------------------------ state machine

var PREC = { "+": 1, "−": 1, "×": 2, "÷": 2, "^": 3, "root": 3 }

function isNum(v) { return typeof v === "object" }
function isBin(v) { return typeof v === "string" && PREC[v] !== undefined }

function applyBin(op, a, b) {
    switch (op) {
    case "+": return cap(add(a, b))
    case "−": return cap(sub(a, b))
    case "×": return mul(a, b)
    case "÷": return div(a, b)
    case "^": return pow(a, b)
    case "root": return root(a, b)
    }
    throw new CalcError("op")
}

function Calc() {
    this.deg = true
    this.second = false
    this.history = []
    this.reset()
}

Calc.prototype.reset = function () {
    this.st = []
    this.tape = []
    this.cur = ZERO
    this.curText = "0"
    this.entry = "0"
    this.awaiting = false
    this.snapshot = null
    this.justEval = false
    this.error = false
    this.lastRepeat = null
    this.lastBin = null
}

Calc.prototype._fresh = function () {       // start a new calculation after "=" or an error
    if (this.error) {
        this.reset()
    } else if (this.justEval) {
        this.st = []
        this.tape = []
        this.justEval = false
    }
}

Calc.prototype._fail = function () {
    this.error = true
    this.st = []
    this.tape = []
    this.entry = null
    this.awaiting = false
    this.snapshot = null
    this.justEval = false
}

Calc.prototype._guard = function (fn) {
    try {
        fn.call(this)
    } catch (e) {
        if (!(e instanceof CalcError))
            throw e
        this._fail()
    }
}

Calc.prototype.display = function () {
    if (this.error)
        return "Error"
    return this.entry !== null ? groupText(this.entry) : fmt(this.cur)
}

Calc.prototype.expression = function () { return this.tape.join(" ") }

Calc.prototype.clearLabel = function () {
    return this.entry !== null && this.entry !== "0" && !this.error ? "C" : "AC"
}

// the operator that should be drawn "selected": waiting for the next operand
Calc.prototype.pendingOp = function () {
    return this.awaiting && this.st.length ? this.st[this.st.length - 1] : ""
}

// the value as plain text for the clipboard (no grouping)
Calc.prototype.plainText = function () {
    if (this.error)
        return ""
    return this.entry !== null ? this.entry : plain(roundSig(this.cur, ENTRY_DIGITS))
}

Calc.prototype._countDigits = function () { return this.entry.replace(/[^0-9]/g, "").length }

Calc.prototype._syncEntry = function () {
    this.cur = parse(this.entry === "-" || this.entry === "" ? "0" : this.entry) || ZERO
    this.curText = groupText(this.entry === "" ? "0" : this.entry)
}

Calc.prototype._beginEntry = function (initial) {
    this._fresh()
    if (this.entry === null || this.awaiting) {
        this.entry = initial
        this.awaiting = false
        this.snapshot = null
    }
}

Calc.prototype.digit = function (d) {
    this._beginEntry("")
    if (this.entry === "0")
        this.entry = ""
    else if (this.entry === "-0")
        this.entry = "-"
    if (this._countDigits() >= ENTRY_DIGITS)
        return
    this.entry += d
    this._syncEntry()
}

Calc.prototype.dot = function () {
    this._beginEntry("0")
    if (this.entry.indexOf(".") >= 0 || this._countDigits() >= ENTRY_DIGITS)
        return
    this.entry = (this.entry === "" ? "0" : this.entry === "-" ? "-0" : this.entry) + "."
    this._syncEntry()
}

Calc.prototype.negate = function () {
    if (this.error)
        return
    if (this.entry !== null && !this.awaiting) {
        this.entry = this.entry[0] === "-" ? this.entry.slice(1) : "-" + this.entry
        this._syncEntry()
    } else {
        this.cur = neg(this.cur)
        this._afterUnary(fmt(this.cur))
    }
}

// swipe on the display: drop the last typed character. Returns true when something changed.
Calc.prototype.backspace = function () {
    if (this.error || this.entry === null || this.awaiting)
        return false
    if (this.entry === "0" || this.entry === "-0")
        return false
    let e = this.entry.slice(0, -1)
    if (e === "" || e === "-")
        e = "0"
    this.entry = e
    this._syncEntry()
    return true
}

Calc.prototype.clear = function () {
    if (this.clearLabel() === "C") {
        this.entry = "0"
        this.awaiting = false
        this._syncEntry()
        return
    }
    const deg = this.deg
    this.reset()
    this.deg = deg
}

Calc.prototype._reduce = function (minPrec, strict) {
    const st = this.st
    for (;;) {
        const n = st.length
        if (n < 3 || !isNum(st[n - 1]) || !isBin(st[n - 2]) || !isNum(st[n - 3]))
            return
        const p = PREC[st[n - 2]]
        if (strict ? p <= minPrec : p < minPrec)
            return
        const b = st.pop(), o = st.pop(), a = st.pop()
        st.push(applyBin(o, a, b))
        this.lastBin = { o: o, b: b }
    }
}

Calc.prototype.op = function (sym) {
    if (this.error)
        return
    this._fresh()
    if (this.awaiting && this.snapshot) {       // changed their mind: replace the operator
        this.st = this.snapshot.st.slice()
        this.tape = this.snapshot.tape.slice()
        this.cur = this.snapshot.cur
        this.curText = this.snapshot.curText
    }
    const snap = { st: this.st.slice(), tape: this.tape.slice(), cur: this.cur, curText: this.curText }
    this._guard(function () {
        this.st.push(this.cur)
        this.tape.push(this.curText)
        this._reduce(PREC[sym], PREC[sym] === 3)    // powers are right associative
        this.cur = this.st[this.st.length - 1]
        this.st.push(sym)
        this.tape.push(sym)
        this.curText = fmt(this.cur)
        this.entry = null
        this.awaiting = true
        this.snapshot = snap
    })
}

Calc.prototype.openParen = function () {
    if (this.error)
        return
    this._fresh()
    const top = this.st[this.st.length - 1]
    if (this.st.length ? !(this.awaiting || top === "(") : (this.entry !== null && this.entry !== "0"))
        return
    this.st.push("(")
    this.tape.push("(")
    this.cur = ZERO
    this.curText = "0"
    this.entry = "0"
    this.awaiting = false
    this.snapshot = null
}

Calc.prototype.closeParen = function () {
    if (this.error || this.st.indexOf("(") < 0)
        return
    this._guard(function () {
        this.st.push(this.cur)
        this.tape.push(this.curText)
        this._reduce(0, false)
        const v = this.st.pop()
        if (this.st[this.st.length - 1] !== "(") {
            this.st.push(v)
            throw new CalcError("syntax")
        }
        this.st.pop()
        this.cur = v
        this.curText = ")"
        this.entry = null
        this.awaiting = false
        this.snapshot = null
    })
}

Calc.prototype.equals = function () {
    if (this.error)
        return
    if (this.justEval) {                        // "=" again repeats the last operation
        if (!this.lastRepeat)
            return
        const rep = this.lastRepeat
        this._guard(function () {
            const before = this.cur
            this.cur = applyBin(rep.o, before, rep.b)
            this._record(fmt(before) + " " + rep.o + " " + fmt(rep.b), this.cur)
            this.curText = fmt(this.cur)
        })
        return
    }
    if (!this.st.length) {
        this.entry = null
        this.justEval = true
        this.lastRepeat = null
        this.curText = fmt(this.cur)
        return
    }
    this._guard(function () {
        this.st.push(this.cur)
        this.tape.push(this.curText)
        this.lastBin = null
        for (;;) {
            this._reduce(0, false)
            const n = this.st.length
            if (n >= 2 && this.st[n - 2] === "(") {    // unclosed parenthesis: close it
                const v = this.st.pop()
                this.st.pop()
                this.st.push(v)
                continue
            }
            break
        }
        if (this.st.length !== 1)
            throw new CalcError("syntax")
        const result = this.st[0]
        this._record(this.tape.join(" "), result)
        this.lastRepeat = this.lastBin
        this.st = []
        this.tape = []
        this.cur = result
        this.curText = fmt(result)
        this.entry = null
        this.awaiting = false
        this.snapshot = null
        this.justEval = true
    })
}

Calc.prototype._record = function (expr, value) {
    this.history.push({ expression: expr, result: fmt(value), plain: plain(roundSig(value, ENTRY_DIGITS)) })
    if (this.history.length > 200)
        this.history.shift()
}

// "x%": 10% -> 0.1; after "200 +" the percentage is of the left operand (200 + 10% = 220)
Calc.prototype.percent = function () {
    if (this.error)
        return
    this._guard(function () {
        const n = this.st.length
        const top = this.st[n - 1]
        const hundred = parse("100")
        if (n >= 2 && (top === "+" || top === "−") && isNum(this.st[n - 2]))
            this.cur = div(mul(this.st[n - 2], this.cur), hundred)
        else
            this.cur = div(this.cur, hundred)
        this._afterUnary(fmt(this.cur))
    })
}

Calc.prototype._afterUnary = function (text) {
    if (this.justEval) {
        this.st = []
        this.tape = []
        this.justEval = false
    }
    this.curText = text
    this.entry = null
    this.awaiting = false
    this.snapshot = null
}

Calc.prototype.constant = function (name) {
    this._fresh()
    if (name === "π")
        this.cur = PI
    else if (name === "e")
        this.cur = E
    else
        this.cur = fromNumber(Math.random())
    this._afterUnary(name)
}

function needPositive(x) {
    if (sign(x) <= 0)
        throw new CalcError("domain")
    return toNumber(x)
}

var UNARY = {
    sq: function (x) { return mul(x, x) },
    cube: function (x) { return mul(mul(x, x), x) },
    inv: function (x) { return div(ONE, x) },
    sqrt: sqrt,
    cbrt: cbrt,
    fact: factorial,
    ln: function (x) { return fromNumber(Math.log(needPositive(x))) },
    log: function (x) { return fromNumber(Math.log10(needPositive(x))) },
    exp: function (x) { return fromNumber(checked(Math.exp(toNumber(x)))) },
    tenpow: function (x) { return pow(TEN, x) }
}
var UNARY_TEXT = { sq: "sqr", cube: "cube", inv: "1/", sqrt: "√", cbrt: "∛", fact: "fact", ln: "ln", log: "log",
                   exp: "exp", tenpow: "10^" }

Calc.prototype.unary = function (name) {
    if (this.error)
        return
    this._guard(function () {
        const text = this.curText
        let r
        if (name === "sin" || name === "cos" || name === "tan")
            r = trig(name, this.cur, this.deg)
        else if (name === "asin" || name === "acos" || name === "atan")
            r = invTrig(name, this.cur, this.deg)
        else if (UNARY[name])
            r = UNARY[name](this.cur)
        else
            return
        this.cur = r
        this._afterUnary((UNARY_TEXT[name] || name) + "(" + text + ")")
    })
}

// paste: accepts "1,234.5", " 12 ", "-3". Returns false when it is not a plain number.
Calc.prototype.setText = function (str) {
    const t = String(str).replace(/[,\s]/g, "")
    if (!/^-?(\d+\.?\d*|\.\d+)$/.test(t))
        return false
    this._fresh()
    const negative = t[0] === "-"
    let body = negative ? t.slice(1) : t
    if (body[0] === ".")
        body = "0" + body
    let n = 0, cut = body.length
    for (let i = 0; i < body.length; ++i) {
        if (body[i] !== ".")
            ++n
        if (n > ENTRY_DIGITS) {
            cut = i
            break
        }
    }
    body = body.slice(0, cut).replace(/^0+(?=\d)/, "")
    this.awaiting = false
    this.snapshot = null
    this.entry = (negative ? "-" : "") + body
    this._syncEntry()
    return true
}

// history row tapped: use its value as the current number
Calc.prototype.useValue = function (plainValue) {
    const v = parse(plainValue)
    if (!v)
        return
    this._fresh()
    this.cur = v
    this._afterUnary(fmt(v))
}

Calc.prototype.setDeg = function (on) { this.deg = on }
Calc.prototype.setHistory = function (list) {
    this.history = (list || []).filter(h => h && typeof h.expression === "string"
        && typeof h.result === "string" && typeof h.plain === "string").slice(-200)
}
Calc.prototype.clearHistory = function () { this.history = [] }

function create() { return new Calc() }

// pure helpers exposed to the unit tests
function calc(op, a, b) {
    return plain(applyBin(op, parse(a), parse(b)))
}
