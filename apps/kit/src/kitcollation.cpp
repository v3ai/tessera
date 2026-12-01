// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitcollation.h"

#include <atomic>

namespace {

std::atomic<bool> g_plainText{false};

// Next run of digits or of non-digits starting at `pos`.
QStringView nextRun(QStringView s, qsizetype &pos)
{
    const qsizetype start = pos;
    const bool digits = s.at(pos).isDigit();
    while (pos < s.size() && s.at(pos).isDigit() == digits)
        ++pos;
    return s.mid(start, pos - start);
}

int compareNumbers(QStringView a, QStringView b)
{
    // Any length, no overflow: drop leading zeros, then the longer number is larger.
    while (a.size() > 1 && a.front() == QLatin1Char('0'))
        a = a.mid(1);
    while (b.size() > 1 && b.front() == QLatin1Char('0'))
        b = b.mid(1);
    if (a.size() != b.size())
        return a.size() < b.size() ? -1 : 1;
    for (qsizetype i = 0; i < a.size(); ++i) {
        const int da = a.at(i).digitValue(), db = b.at(i).digitValue();
        if (da != db)
            return da < db ? -1 : 1;
    }
    return 0;
}

int compareText(QStringView a, QStringView b)
{
    const QString fa = a.toString().toCaseFolded();
    const QString fb = b.toString().toCaseFolded();
    if (g_plainText.load(std::memory_order_relaxed))
        return QString::compare(fa, fb);
    return QString::localeAwareCompare(fa, fb);
}

} // namespace

namespace KitCollation {

int naturalCompare(const QString &a, const QString &b)
{
    const QStringView va(a), vb(b);
    qsizetype pa = 0, pb = 0;
    while (pa < va.size() && pb < vb.size()) {
        const QStringView ra = nextRun(va, pa);
        const QStringView rb = nextRun(vb, pb);
        const bool na = ra.front().isDigit(), nb = rb.front().isDigit();
        int c;
        if (na && nb)
            c = compareNumbers(ra, rb);
        else if (na != nb)
            c = na ? -1 : 1; // a number sorts before text at the same place ("1a" < "a1")
        else
            c = compareText(ra, rb);
        if (c != 0)
            return c < 0 ? -1 : 1;
    }
    if (pa < va.size() || pb < vb.size())
        return pa < va.size() ? 1 : -1; // a prefix first
    const int exact = QString::compare(a, b, Qt::CaseSensitive);
    return exact < 0 ? -1 : (exact > 0 ? 1 : 0);
}

void setPlainTextCompareForTests(bool plain)
{
    g_plainText.store(plain, std::memory_order_relaxed);
}

} // namespace KitCollation
