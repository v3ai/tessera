import QtQuick
import QtTest
import TesseraApp.Calculator

// Engine behaviour: exact decimals, precedence, percent, repeat-equals, scientific functions.
TestCase {
    id: tc
    name: "CalcEngine"

    Component { id: engineComp; CalcEngine { } }

    function run(keys) {
        const e = createTemporaryObject(engineComp, tc)
        verify(e)
        e.type(keys)
        return e
    }
    function shows(keys, expected) {
        const e = run(keys)
        compare(e.display, expected, keys)
    }

    function test_exactDecimals_data() {
        return [
            { keys: "0.1+0.2=", out: "0.3" },
            { keys: "0.3-0.1=", out: "0.2" },
            { keys: "1.1*1.1=", out: "1.21" },
            { keys: "0.1*3=", out: "0.3" },
            { keys: "4.35*100=", out: "435" },
            { keys: "1.005*1000=", out: "1,005" },
            { keys: "0.7+0.1=", out: "0.8" },
            { keys: "9.95-0.05=", out: "9.9" },
            { keys: "1/4=", out: "0.25" },
            { keys: "1/3=", out: "0.333333333333" },
            { keys: "2/3=", out: "0.666666666667" },
            { keys: "10/4=", out: "2.5" },
            { keys: "123456789*987654321=", out: "1.21932631113e17" },
            { keys: "999999999999*10=", out: "9,999,999,999,990" },
            { keys: "0.000001*0.001=", out: "0.000000001" }
        ]
    }
    function test_exactDecimals(d) { shows(d.keys, d.out) }

    function test_precedence_data() {
        return [
            { keys: "2+3*4=", out: "14" },
            { keys: "2*3+4=", out: "10" },
            { keys: "2+3*4-5=", out: "9" },
            { keys: "10-2-3=", out: "5" },
            { keys: "100/10/5=", out: "2" },
            { keys: "2+3*4/6=", out: "4" },
            { keys: "2^3^2=", out: "512" },
            { keys: "2*3^2=", out: "18" },
            { keys: "2^3*2=", out: "16" },
            { keys: "1-2*3+4=", out: "-1" }
        ]
    }
    function test_precedence(d) { shows(d.keys, d.out) }

    function test_displayAfterOperator() {
        // like the reference behaviour: the running value shows once the operator binds left
        shows("2+3*", "3")
        shows("2*3+", "6")
        shows("2+3+", "5")
    }

    function test_operatorReplace() {
        shows("2+*3=", "6")
        shows("2+3*+4=", "9")
        shows("2+3*4+*2=", "26")
        const e = run("2+*")
        compare(e.pendingOp, "×")
        compare(e.expression, "2 ×")
    }

    function test_repeatEquals() {
        shows("2+3==", "8")
        shows("2+3===", "11")
        shows("2*3==", "18")
        shows("5-1==", "3")
    }

    function test_afterEquals() {
        shows("2+3=*4=", "20")
        shows("2+3=7", "7")
        shows("2+3=7+1=", "8")
    }

    function test_percent() {
        shows("50%", "0.5")
        shows("200+10%=", "220")
        shows("200-10%=", "180")
        shows("200*10%=", "20")
        shows("80/50%=", "160")
    }

    function test_negateAndEntry() {
        shows("5+/-", "-5")
        shows("5+/-+/-", "5")
        shows("5+/-+2=", "-3")
        shows("0+/-", "-0")
        shows("1234.5", "1,234.5")
        shows("007", "7")
        shows("..5", "0.5")
        shows("1.2.3", "1.23")
        shows("123456789012345678", "123,456,789,012,345")
    }

    function test_backspace() {
        const e = run("123")
        verify(e.backspace())
        compare(e.display, "12")
        e.backspace(); e.backspace()
        compare(e.display, "0")
        verify(!e.backspace())
        e.type("5+")
        verify(!e.backspace())
        compare(e.display, "5")
        e.type("1.5")
        e.backspace(); e.backspace()
        compare(e.display, "1")
    }

    function test_clear() {
        const e = run("2+3")
        compare(e.clearLabel, "C")
        e.press("C")
        compare(e.display, "0")
        compare(e.clearLabel, "AC")
        compare(e.expression, "2 +")      // C keeps the pending expression
        e.press("=")
        compare(e.display, "2")
        e.press("AC")
        compare(e.expression, "")
    }

    function test_errors() {
        shows("1/0=", "Error")
        const e = run("1/0=")
        compare(e.error, true)
        e.press("5")                       // typing recovers
        compare(e.display, "5")
        compare(e.error, false)
        shows("1-2=√", "Error")
        shows("0/0=", "Error")
    }

    function test_parentheses() {
        shows("(2+3)*4=", "20")
        shows("2*(3+4)=", "14")
        shows("2*(3+4*(1+1))=", "22")
        shows("(2+3", "3")
        shows("2*(3+4=", "14")
        shows("(2+3)", "5")
        shows(")5", "5")
    }

    function test_history() {
        const e = run("2+3=4*5=")
        compare(e.history.length, 2)
        compare(e.history[0].expression, "2 + 3")
        compare(e.history[0].result, "5")
        compare(e.history[1].result, "20")
        e.useValue(e.history[0].plain)
        compare(e.display, "5")
        e.clearHistory()
        compare(e.history.length, 0)
    }

    function test_paste() {
        const e = run("")
        verify(e.setText("1,234.50"))
        compare(e.display, "1,234.50")
        verify(!e.setText("abc"))
        verify(!e.setText("1+2"))
        verify(e.setText("-0.5"))
        compare(e.display, "-0.5")
        e.type("+1=")
        compare(e.display, "0.5")
        verify(e.setText(".5"))
        compare(e.display, "0.5")
    }

    function test_scientific_data() {
        return [
            { keys: "9√", out: "3" },
            { keys: "2√", out: "1.41421356237" },
            { keys: "0.25√", out: "0.5" },
            { keys: "144√", out: "12" },
            { keys: "5sq", out: "25" },
            { keys: "3cube", out: "27" },
            { keys: "4inv", out: "0.25" },
            { keys: "27cbrt", out: "3" },
            { keys: "5fact", out: "120" },
            { keys: "0fact", out: "1" },
            { keys: "20fact", out: "2.43290200818e18" },
            { keys: "2.5fact", out: "Error" },
            { keys: "100log", out: "2" },
            { keys: "0ln", out: "Error" },
            { keys: "1exp", out: "2.71828182846" },
            { keys: "3tenpow", out: "1,000" },
            { keys: "2^10=", out: "1,024" },
            { keys: "2^0.5=", out: "1.41421356237" },
            { keys: "2^1+/-=", out: "0.5" },
            { keys: "2+/-^2=", out: "4" },
            { keys: "27root3=", out: "3" },
            { keys: "16root4=", out: "2" },
            { keys: "0^0=", out: "1" },
            { keys: "0^1+/-=", out: "Error" },
            { keys: "π*2=", out: "6.28318530718" },
            { keys: "e", out: "2.71828182846" }
        ]
    }
    function test_scientific(d) { shows(d.keys, d.out) }

    function test_trigDegrees_data() {
        return [
            { keys: "30sin", out: "0.5" },
            { keys: "90sin", out: "1" },
            { keys: "180sin", out: "0" },
            { keys: "270sin", out: "-1" },
            { keys: "60cos", out: "0.5" },
            { keys: "90cos", out: "0" },
            { keys: "180cos", out: "-1" },
            { keys: "45tan", out: "1" },
            { keys: "90tan", out: "Error" },
            { keys: "0.5asin", out: "30" },
            { keys: "1atan", out: "45" },
            { keys: "2asin", out: "Error" },
            { keys: "720sin", out: "0" },
            { keys: "360+/-cos", out: "1" }
        ]
    }
    function test_trigDegrees(d) { shows(d.keys, d.out) }

    function test_trigRadians() {
        const e = run("")
        e.setDeg(false)
        e.type("π")
        e.press("sin")
        compare(e.display, "0")
        e.press("AC")
        e.type("0")
        e.press("cos")
        compare(e.display, "1")
        e.press("AC")
        e.type("1")
        e.press("asin")
        compare(e.display, "1.57079632679")
    }

    function test_largeNumbers() {
        shows("9999999999*9999999999=", "9.999999998e19")
    }

    function test_smallNumbers() {
        shows("0.0000000001*1=", "1e-10")
        shows("1/3*3=", "1")
    }

    function test_chainingAfterUnary() {
        shows("9√+1=", "4")
        shows("2+9√=", "5")
        shows("3sq+4sq=", "25")
    }

    function test_plainTextForCopy() {
        const e = run("1234.5")
        compare(e.plainText(), "1234.5")
        e.type("*2=")
        compare(e.plainText(), "2469")
        e.press("inv")
        compare(e.plainText(), "0.000405022276225192")
    }
}
