// SPDX-License-Identifier: GPL-3.0-or-later
// KitCollation::naturalCompare: numeric runs, case-insensitive text, a total order, and the same
// results with text runs compared the way Qt's POSIX collation backend does (no ICU, C locale).
#include <QLocale>
#include <QTest>

#include <algorithm>

#include "kitcollation.h"

class TestKitCollation : public QObject
{
    Q_OBJECT

    void checkOrder()
    {
        QFETCH(QStringList, expected);
        QStringList shuffled = expected;
        std::reverse(shuffled.begin(), shuffled.end());
        std::rotate(shuffled.begin(), shuffled.begin() + shuffled.size() / 2, shuffled.end());
        std::stable_sort(shuffled.begin(), shuffled.end(), KitCollation::naturalLess);
        QCOMPARE(shuffled, expected);
        // Antisymmetric and total: every pair compares the opposite way round.
        for (const QString &a : expected)
            for (const QString &b : expected)
                QCOMPARE(KitCollation::naturalCompare(a, b), -KitCollation::naturalCompare(b, a));
    }

private Q_SLOTS:
    void cleanup() { KitCollation::setPlainTextCompareForTests(false); }

    void naturalOrder_data()
    {
        QTest::addColumn<bool>("plain");
        QTest::addColumn<QStringList>("expected");
        const QStringList names{"a1.txt", "a2.txt", "a10.txt", "B3.txt", "b20.txt"};
        const QStringList files{"File 9.txt", "file 10.txt", "File 100.txt"};
        const QStringList zeros{"track 01", "track 1", "track 002", "track 10"};
        const QStringList mixed{"1 Intro", "2 Verse", "10 Outro", "Alpha", "alpha", "Beta"};
        const QStringList big{"v99999999999999999999", "v100000000000000000000"};
        for (const bool plain : {false, true}) {
            const char *tag = plain ? "plain" : "locale";
            QTest::addRow("%s names", tag) << plain << names;
            QTest::addRow("%s files", tag) << plain << files;
            QTest::addRow("%s zeros", tag) << plain << zeros;
            QTest::addRow("%s mixed", tag) << plain << mixed;
            QTest::addRow("%s big numbers", tag) << plain << big;
        }
    }
    void naturalOrder()
    {
        QFETCH(bool, plain);
        KitCollation::setPlainTextCompareForTests(plain);
        checkOrder();
    }

    // The phone runs the apps with C.UTF-8: the order must not depend on the locale.
    void cLocale()
    {
        const QLocale before;
        QLocale::setDefault(QLocale::c());
        KitCollation::setPlainTextCompareForTests(true);
        QVERIFY(KitCollation::naturalLess(QStringLiteral("a2"), QStringLiteral("a10")));
        QVERIFY(KitCollation::naturalLess(QStringLiteral("Photo 9"), QStringLiteral("photo 10")));
        QVERIFY(KitCollation::naturalLess(QStringLiteral("abc"), QStringLiteral("ABD")));
        QCOMPARE(KitCollation::naturalCompare(QStringLiteral("x"), QStringLiteral("x")), 0);
        QVERIFY(KitCollation::naturalCompare(QStringLiteral("X"), QStringLiteral("x")) != 0);
        QLocale::setDefault(before);
    }
};

QTEST_GUILESS_MAIN(TestKitCollation)
#include "tst_kitcollation.moc"
