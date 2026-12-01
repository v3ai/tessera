import QtQuick
import QtTest
import "../qml/big.js" as Big

// The arbitrary-precision integer layer (Qt's JS has no BigInt): identities and known values.
TestCase {
    name: "Big"

    // deterministic pseudo random digits
    property int seed: 12345
    function rnd() {
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed / 2147483648
    }
    function randomBig(maxDigits) {
        const n = 1 + Math.floor(rnd() * maxDigits)
        let s = String(1 + Math.floor(rnd() * 9))
        for (let i = 1; i < n; ++i)
            s += String(Math.floor(rnd() * 10))
        return Big.fromString((rnd() < 0.3 ? "-" : "") + s)
    }

    function test_stringRoundTrip() {
        const cases = ["0", "7", "-7", "9999999", "10000000", "123456789012345678901234567890", "-100000000000000"]
        for (const c of cases)
            compare(Big.toString(Big.fromString(c)), c)
        compare(Big.toString(Big.fromString("-0")), "0")
        compare(Big.toString(Big.fromNumber(-4503599627370495)), "-4503599627370495")
    }

    function test_addSubKnown() {
        const a = Big.fromString("99999999999999999999")
        compare(Big.toString(Big.add(a, Big.fromNumber(1))), "100000000000000000000")
        compare(Big.toString(Big.sub(Big.fromNumber(5), Big.fromNumber(8))), "-3")
        compare(Big.toString(Big.sub(a, a)), "0")
        compare(Big.toString(Big.add(Big.fromString("-10000000"), Big.fromNumber(1))), "-9999999")
    }

    function test_mulKnown() {
        compare(Big.toString(Big.mul(Big.fromString("123456789"), Big.fromString("987654321"))), "121932631112635269")
        compare(Big.toString(Big.mul(Big.fromString("-99999999999"), Big.fromString("99999999999"))), "-9999999999800000000001")
        compare(Big.toString(Big.mul(Big.fromNumber(0), Big.fromString("5"))), "0")
    }

    function test_factorial30() {
        let r = Big.fromNumber(1)
        for (let i = 2; i <= 30; ++i)
            r = Big.mul(r, Big.fromNumber(i))
        compare(Big.toString(r), "265252859812191058636308480000000")
    }

    function test_divModKnown() {
        let t = Big.divMod(Big.fromString("1000000000000000000000"), Big.fromString("7"))
        compare(Big.toString(t.q), "142857142857142857142")
        compare(Big.toString(t.r), "6")
        t = Big.divMod(Big.fromString("-17"), Big.fromString("5"))
        compare(Big.toString(t.q), "-3")
        compare(Big.toString(t.r), "-2")
        t = Big.divMod(Big.fromString("121932631112635269"), Big.fromString("987654321"))
        compare(Big.toString(t.q), "123456789")
        compare(Big.toString(t.r), "0")
        t = Big.divMod(Big.fromString("5"), Big.fromString("1000000000000"))
        compare(Big.toString(t.q), "0")
        compare(Big.toString(t.r), "5")
    }

    function test_divModIdentity() {
        for (let i = 0; i < 400; ++i) {
            const a = randomBig(60)
            const b = randomBig(1 + (i % 30))
            const t = Big.divMod(a, b)
            // a == q * b + r and |r| < |b|
            compare(Big.toString(Big.add(Big.mul(t.q, b), t.r)), Big.toString(a))
            compare(Big.cmp(Big.abs(t.r), Big.abs(b)), -1)
        }
    }

    function test_divModEdgeLimbs() {
        // divisors and dividends made of 9999999 limbs hit the qhat correction paths
        const nines = n => Big.fromString("9".repeat(n))
        for (let n = 8; n <= 40; n += 3) {
            const a = Big.mul(nines(n + 7), nines(n))
            const t = Big.divMod(a, nines(n))
            compare(Big.toString(t.q), Big.toString(nines(n + 7)))
            compare(Big.toString(t.r), "0")
            const u = Big.divMod(Big.sub(a, Big.fromNumber(1)), nines(n))
            compare(Big.toString(Big.add(Big.mul(u.q, nines(n)), u.r)), Big.toString(Big.sub(a, Big.fromNumber(1))))
        }
        const p = Big.pow10(21)
        const t = Big.divMod(Big.sub(Big.pow10(40), Big.fromNumber(1)), p)
        compare(Big.toString(t.q), "9".repeat(19))
        compare(Big.toString(t.r), "9".repeat(21))
    }

    function test_digitsAndPow10() {
        compare(Big.digits(Big.fromString("12345678")), 8)
        compare(Big.digits(Big.fromString("-1")), 1)
        compare(Big.toString(Big.pow10(0)), "1")
        compare(Big.toString(Big.pow10(15)), "1000000000000000")
        compare(Big.toString(Big.mulPow10(Big.fromNumber(-3), 9)), "-3000000000")
    }

    function test_compare() {
        verify(Big.cmp(Big.fromNumber(-5), Big.fromNumber(3)) < 0)
        verify(Big.cmp(Big.fromString("100000000"), Big.fromString("99999999")) > 0)
        verify(Big.cmp(Big.fromString("-100000000"), Big.fromString("-99999999")) < 0)
        compare(Big.cmp(Big.fromString("42"), Big.fromNumber(42)), 0)
    }
}
