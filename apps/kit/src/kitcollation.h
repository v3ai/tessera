// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

// Natural, case-insensitive name order for lists apps show ("a2" before "a10", "File 9" before
// "file 10"), without QCollator's numeric mode: that needs ICU and a non-C locale, and the phone
// runs the apps with C.UTF-8 (a Qt built without ICU ignores numeric mode altogether and warns).
//
// Digit runs compare as numbers (leading zeros do not count, "007" == "7" until the final tie
// break); the text between them compares case-insensitively and locale-aware
// (QString::localeAwareCompare on the case-folded text). Equal keys fall back to an exact,
// case-sensitive comparison, so the order is total and stable across runs.
namespace KitCollation {

// < 0, 0, > 0 like QString::compare.
int naturalCompare(const QString &a, const QString &b);
inline bool naturalLess(const QString &a, const QString &b) { return naturalCompare(a, b) < 0; }

// Tests: compare text runs with plain QString::compare (what Qt's POSIX collation backend does
// in the C locale) instead of localeAwareCompare, to cover the build without ICU.
void setPlainTextCompareForTests(bool plain);

} // namespace KitCollation
