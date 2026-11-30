#pragma once
#include <QString>
#include <QtGlobal>

// Small helpers shared by the stores. Numbers are compared by their digits only, from the right,
// so "+49 151 2345678", "0151 2345678" and "01512345678" are the same person.
namespace phone {

inline QString digitsOnly(const QString &s)
{
    QString out;
    for (const QChar c : s)
        if (c.isDigit())
            out += c;
    return out;
}

inline bool sameNumber(const QString &a, const QString &b)
{
    const QString da = digitsOnly(a), db = digitsOnly(b);
    if (da.isEmpty() || db.isEmpty())
        return false;
    // Short numbers (emergency, service codes) must match exactly; from 7 digits on the country
    // or trunk prefix may differ, so only the tail is compared.
    const int shortest = int(qMin(da.size(), db.size()));
    if (shortest < 7)
        return da == db;
    const int tail = qMin(shortest, 9);
    return da.right(tail) == db.right(tail);
}

} // namespace phone
