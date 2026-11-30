// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

// Safe expression evaluator: a hand-written recursive-descent parser over a
// closed grammar (numbers, + - * / ^ %, parentheses, a few math functions and
// constants). No script engine, no eval, bounded nesting depth and length.
namespace Calculator {

struct Result {
    bool ok = false;
    double value = 0;
    QString text; // formatted value
};

// True only for input that really is an expression (has an operator, a function
// call or a constant); a bare number is not a calculation.
Result evaluate(const QString &input);

// "5 km in mi", "20c to f": returns ok with formatted "3.10686 mi".
Result convert(const QString &input);

QString format(double v);

} // namespace Calculator
