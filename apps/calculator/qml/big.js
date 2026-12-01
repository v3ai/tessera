.pragma library
// Arbitrary-precision integers for the calculator (Qt's JS engine has no BigInt).
// A Big is { neg: bool, m: [limbs] }: base 10^7, little endian, no leading zero limbs,
// zero is { neg: false, m: [] }. Values are immutable; every function returns a new Big.

var BASE = 10000000
var BASE_DIGITS = 7

var ZERO = { neg: false, m: [] }

function norm(neg, m) {
    while (m.length && m[m.length - 1] === 0)
        m.pop()
    return m.length ? { neg: neg, m: m } : ZERO
}

function fromNumber(n) {          // safe integers only
    const neg = n < 0
    n = Math.abs(n)
    const m = []
    while (n > 0) {
        m.push(n % BASE)
        n = Math.floor(n / BASE)
    }
    return norm(neg, m)
}

function fromString(str) {        // optional "-", then decimal digits
    const neg = str[0] === "-"
    if (neg)
        str = str.slice(1)
    const m = []
    for (let i = str.length; i > 0; i -= BASE_DIGITS)
        m.push(parseInt(str.slice(Math.max(0, i - BASE_DIGITS), i), 10))
    return norm(neg, m)
}

function toString(a) {
    if (!a.m.length)
        return "0"
    let s = String(a.m[a.m.length - 1])
    for (let i = a.m.length - 2; i >= 0; --i)
        s += ("000000" + a.m[i]).slice(-BASE_DIGITS)
    return (a.neg ? "-" : "") + s
}

function isZero(a) { return a.m.length === 0 }
function sign(a) { return a.m.length === 0 ? 0 : (a.neg ? -1 : 1) }
function neg(a) { return norm(!a.neg, a.m) }
function abs(a) { return a.neg ? norm(false, a.m) : a }
function digits(a) {
    return a.m.length === 0 ? 1 : (a.m.length - 1) * BASE_DIGITS + String(a.m[a.m.length - 1]).length
}
function lastDigit(a) { return a.m.length ? a.m[0] % 10 : 0 }

function cmpMag(a, b) {
    if (a.length !== b.length)
        return a.length < b.length ? -1 : 1
    for (let i = a.length - 1; i >= 0; --i)
        if (a[i] !== b[i])
            return a[i] < b[i] ? -1 : 1
    return 0
}

function addMag(a, b) {
    const r = []
    let carry = 0
    for (let i = 0; i < Math.max(a.length, b.length) || carry; ++i) {
        const s = (a[i] || 0) + (b[i] || 0) + carry
        carry = s >= BASE ? 1 : 0
        r.push(carry ? s - BASE : s)
    }
    return r
}

function subMag(a, b) {           // |a| >= |b|
    const r = []
    let borrow = 0
    for (let i = 0; i < a.length; ++i) {
        let s = a[i] - (b[i] || 0) - borrow
        borrow = s < 0 ? 1 : 0
        r.push(borrow ? s + BASE : s)
    }
    return r
}

function cmp(x, y) {
    if (x.neg !== y.neg)
        return x.neg ? -1 : 1
    const c = cmpMag(x.m, y.m)
    return x.neg ? -c : c
}

function add(x, y) {
    if (x.neg === y.neg)
        return norm(x.neg, addMag(x.m, y.m))
    const c = cmpMag(x.m, y.m)
    if (c === 0)
        return ZERO
    return c > 0 ? norm(x.neg, subMag(x.m, y.m)) : norm(y.neg, subMag(y.m, x.m))
}

function sub(x, y) { return add(x, neg(y)) }

function mul(x, y) {
    if (!x.m.length || !y.m.length)
        return ZERO
    const a = x.m, b = y.m
    const r = new Array(a.length + b.length).fill(0)
    for (let i = 0; i < a.length; ++i) {
        let carry = 0
        for (let j = 0; j < b.length; ++j) {
            const cur = r[i + j] + a[i] * b[j] + carry
            carry = Math.floor(cur / BASE)
            r[i + j] = cur - carry * BASE
        }
        r[i + b.length] += carry
    }
    return norm(x.neg !== y.neg, r)
}

function mulSmall(a, d) {
    const r = []
    let carry = 0
    for (let i = 0; i < a.length; ++i) {
        const cur = a[i] * d + carry
        carry = Math.floor(cur / BASE)
        r.push(cur - carry * BASE)
    }
    r.push(carry)
    return r
}

function trim(m) {
    while (m.length && m[m.length - 1] === 0)
        m.pop()
    return m
}

// |a| / |b| (Knuth algorithm D); returns { q, r } as limb arrays
function divModMag(a, b) {
    if (cmpMag(a, b) < 0)
        return { q: [], r: a.slice() }
    if (b.length === 1) {
        const q = new Array(a.length)
        let r = 0
        for (let i = a.length - 1; i >= 0; --i) {
            const cur = r * BASE + a[i]
            q[i] = Math.floor(cur / b[0])
            r = cur - q[i] * b[0]
        }
        return { q: trim(q), r: trim([r]) }
    }
    const d = Math.floor(BASE / (b[b.length - 1] + 1))
    const u = mulSmall(a, d)                // a.length + 1 limbs (top may be 0)
    const v = trim(mulSmall(b, d))
    const n = v.length
    const m = a.length - n
    const q = new Array(m + 1).fill(0)
    for (let j = m; j >= 0; --j) {
        const num = u[j + n] * BASE + u[j + n - 1]
        let qhat = Math.floor(num / v[n - 1])
        let rhat = num - qhat * v[n - 1]
        while (qhat >= BASE || qhat * v[n - 2] > rhat * BASE + u[j + n - 2]) {
            qhat--
            rhat += v[n - 1]
            if (rhat >= BASE)
                break
        }
        let borrow = 0, carry = 0
        for (let i = 0; i < n; ++i) {
            const p = qhat * v[i] + carry
            carry = Math.floor(p / BASE)
            let s = u[i + j] - (p - carry * BASE) - borrow
            borrow = s < 0 ? 1 : 0
            u[i + j] = borrow ? s + BASE : s
        }
        let s = u[j + n] - carry - borrow
        borrow = s < 0 ? 1 : 0
        u[j + n] = borrow ? s + BASE : s
        if (borrow) {                       // qhat was one too large: add the divisor back
            qhat--
            carry = 0
            for (let i = 0; i < n; ++i) {
                let t = u[i + j] + v[i] + carry
                carry = t >= BASE ? 1 : 0
                u[i + j] = carry ? t - BASE : t
            }
            u[j + n] = (u[j + n] + carry) % BASE
        }
        q[j] = qhat
    }
    // remainder = u[0..n) / d
    const rem = new Array(n)
    let r = 0
    for (let i = n - 1; i >= 0; --i) {
        const cur = r * BASE + u[i]
        rem[i] = Math.floor(cur / d)
        r = cur - rem[i] * d
    }
    return { q: trim(q), r: trim(rem) }
}

// truncated division: x = q * y + r, r has the sign of x
function divMod(x, y) {
    if (!y.m.length)
        throw new Error("division by zero")
    const t = divModMag(x.m, y.m)
    return { q: norm(x.neg !== y.neg, t.q), r: norm(x.neg, t.r) }
}

function pow10(k) {
    const m = new Array(Math.floor(k / BASE_DIGITS)).fill(0)
    m.push(Math.pow(10, k % BASE_DIGITS))
    return { neg: false, m: m }
}

function mulPow10(x, k) { return k === 0 ? x : mul(x, pow10(k)) }
function toNumber(x) { return Number(toString(x)) }
