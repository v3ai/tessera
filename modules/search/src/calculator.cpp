// SPDX-License-Identifier: GPL-3.0-or-later
#include "calculator.h"

#include <QHash>
#include <QRegularExpression>
#include <cmath>

namespace Calculator {
namespace {

constexpr int kMaxDepth = 48;
constexpr int kMaxLength = 160;

struct Parser {
    QString s;
    int pos = 0;
    int depth = 0;
    bool failed = false;
    bool sawOperation = false;

    void skip() { while (pos < s.size() && s[pos].isSpace()) ++pos; }
    bool eat(QChar c) { skip(); if (pos < s.size() && s[pos] == c) { ++pos; return true; } return false; }

    double fail() { failed = true; return 0; }

    double expr()
    {
        if (++depth > kMaxDepth) return fail();
        double v = term();
        for (;;) {
            if (failed) break;
            if (eat(u'+')) { sawOperation = true; v += term(); }
            else if (eat(u'-')) { sawOperation = true; v -= term(); }
            else break;
        }
        --depth;
        return v;
    }
    double term()
    {
        double v = power();
        for (;;) {
            if (failed) break;
            if (eat(u'*') || eat(QChar(0x00D7))) { sawOperation = true; v *= power(); }
            else if (eat(u'/') || eat(QChar(0x00F7))) {
                sawOperation = true;
                const double d = power();
                if (d == 0) return fail();
                v /= d;
            }
            else break;
        }
        return v;
    }
    double power()
    {
        double b = unary();
        if (!failed && eat(u'^')) {
            sawOperation = true;
            if (++depth > kMaxDepth) return fail();
            const double e = power(); // right associative
            --depth;
            b = std::pow(b, e);
        }
        return b;
    }
    double unary()
    {
        if (++depth > kMaxDepth) return fail();
        double v;
        if (eat(u'-')) { sawOperation = true; v = -unary(); }
        else if (eat(u'+')) v = unary();
        else v = postfix();
        --depth;
        return v;
    }
    double postfix()
    {
        double v = primary();
        while (!failed && eat(u'%')) { sawOperation = true; v /= 100.0; }
        return v;
    }
    double primary()
    {
        skip();
        if (pos >= s.size()) return fail();
        const QChar c = s[pos];
        if (c == u'(') {
            ++pos;
            const double v = expr();
            if (!eat(u')')) return fail();
            return v;
        }
        if (c.isDigit() || c == u'.') {
            const int start = pos;
            while (pos < s.size() && (s[pos].isDigit() || s[pos] == u'.')) ++pos;
            bool ok = false;
            const double v = s.mid(start, pos - start).toDouble(&ok);
            return ok ? v : fail();
        }
        if (c.isLetter()) {
            const int start = pos;
            while (pos < s.size() && s[pos].isLetter()) ++pos;
            const QString name = s.mid(start, pos - start).toLower();
            if (name == u"pi") { sawOperation = true; return M_PI; }
            if (name == u"e") { sawOperation = true; return M_E; }
            if (!eat(u'(')) return fail();
            sawOperation = true;
            const double a = expr();
            if (!eat(u')')) return fail();
            if (failed) return 0;
            using Fn = double (*)(double);
            static const QHash<QString, Fn> fns = {
                {QStringLiteral("sqrt"), [](double x) { return std::sqrt(x); }},
                {QStringLiteral("sin"), [](double x) { return std::sin(x); }},
                {QStringLiteral("cos"), [](double x) { return std::cos(x); }},
                {QStringLiteral("tan"), [](double x) { return std::tan(x); }},
                {QStringLiteral("ln"), [](double x) { return std::log(x); }},
                {QStringLiteral("log"), [](double x) { return std::log10(x); }},
                {QStringLiteral("abs"), [](double x) { return std::fabs(x); }},
                {QStringLiteral("round"), [](double x) { return std::round(x); }},
                {QStringLiteral("floor"), [](double x) { return std::floor(x); }},
                {QStringLiteral("ceil"), [](double x) { return std::ceil(x); }},
            };
            const auto it = fns.constFind(name);
            if (it == fns.constEnd()) return fail();
            return (*it)(a);
        }
        return fail();
    }
};

struct Unit {
    const char *dim;
    double factor; // to the base unit of the dimension
};

const QHash<QString, Unit> &units()
{
    static const QHash<QString, Unit> u = {
        {"mm", {"len", 0.001}}, {"cm", {"len", 0.01}}, {"m", {"len", 1}}, {"km", {"len", 1000}},
        {"in", {"len", 0.0254}}, {"inch", {"len", 0.0254}}, {"ft", {"len", 0.3048}}, {"feet", {"len", 0.3048}},
        {"yd", {"len", 0.9144}}, {"mi", {"len", 1609.344}}, {"mile", {"len", 1609.344}}, {"miles", {"len", 1609.344}},
        {"mg", {"mass", 1e-6}}, {"g", {"mass", 0.001}}, {"kg", {"mass", 1}}, {"t", {"mass", 1000}},
        {"oz", {"mass", 0.028349523125}}, {"lb", {"mass", 0.45359237}}, {"lbs", {"mass", 0.45359237}},
        {"ml", {"vol", 0.001}}, {"l", {"vol", 1}}, {"gal", {"vol", 3.785411784}}, {"floz", {"vol", 0.0295735295625}},
        {"s", {"time", 1}}, {"sec", {"time", 1}}, {"min", {"time", 60}}, {"h", {"time", 3600}}, {"hr", {"time", 3600}},
        {"day", {"time", 86400}}, {"days", {"time", 86400}},
        {"kmh", {"speed", 1.0 / 3.6}}, {"mph", {"speed", 0.44704}}, {"ms", {"speed", 1}}, {"kn", {"speed", 0.514444}},
        {"b", {"data", 1}}, {"kb", {"data", 1e3}}, {"mb", {"data", 1e6}}, {"gb", {"data", 1e9}}, {"tb", {"data", 1e12}},
    };
    return u;
}

} // namespace

QString format(double v)
{
    if (!std::isfinite(v)) return QString();
    if (v == 0) return QStringLiteral("0");
    QString t = QString::number(v, 'g', 10);
    if (t.contains(u'e') && std::fabs(v) < 1e15 && std::fabs(v) >= 1e-6)
        t = QString::number(v, 'f', 8);
    if (t.contains(u'.') && !t.contains(u'e')) {
        while (t.endsWith(u'0')) t.chop(1);
        if (t.endsWith(u'.')) t.chop(1);
    }
    return t;
}

Result evaluate(const QString &input)
{
    Result r;
    const QString in = input.trimmed();
    if (in.isEmpty() || in.size() > kMaxLength) return r;
    Parser p;
    p.s = in;
    const double v = p.expr();
    p.skip();
    if (p.failed || p.pos != p.s.size() || !p.sawOperation || !std::isfinite(v)) return r;
    r.ok = true;
    r.value = v;
    r.text = format(v);
    return r;
}

Result convert(const QString &input)
{
    Result r;
    static const QRegularExpression re(
        QStringLiteral("^\\s*(-?[0-9]*\\.?[0-9]+)\\s*\\x{00B0}?\\s*([a-zA-Z]+)\\s+(?:in|to|as)\\s+\\x{00B0}?\\s*([a-zA-Z]+)\\s*$"));
    const auto m = re.match(input);
    if (!m.hasMatch()) return r;
    const double v = m.captured(1).toDouble();
    const QString from = m.captured(2).toLower(), to = m.captured(3).toLower();
    auto isTemp = [](const QString &u) { return u == u"c" || u == u"f" || u == u"k"; };
    double out = 0;
    if (isTemp(from) && isTemp(to)) {
        const double c = from == u"c" ? v : from == u"f" ? (v - 32) * 5.0 / 9.0 : v - 273.15;
        out = to == u"c" ? c : to == u"f" ? c * 9.0 / 5.0 + 32 : c + 273.15;
    } else {
        const auto a = units().constFind(from), b = units().constFind(to);
        if (a == units().constEnd() || b == units().constEnd()) return r;
        if (qstrcmp(a->dim, b->dim) != 0) return r;
        out = v * a->factor / b->factor;
    }
    if (!std::isfinite(out)) return r;
    r.ok = true;
    r.value = out;
    r.text = format(out) + QLatin1Char(' ') + m.captured(3);
    return r;
}

} // namespace Calculator
