// SPDX-License-Identifier: GPL-3.0-or-later
// WordPredictor: corrections, completions and how long a lookup takes with a
// system-sized dictionary (suggest() runs on the GUI thread on every key press).
#include <QBuffer>
#include <QElapsedTimer>
#include <QTest>

#include <limits>

#include "wordpredictor.h"

namespace {

// ~80k pseudo words (a system hunspell dictionary has 50-80k), deterministic.
QByteArray syntheticDictionary(int count)
{
    QByteArray out = QByteArray::number(count) + '\n';
    quint32 x = 12345;
    const char *letters = "etaoinshrdlcumwfgypbvkjxqz";
    for (int i = 0; i < count; ++i) {
        x = x * 1103515245u + 12345u;
        const int len = 3 + int((x >> 16) % 10);
        for (int j = 0; j < len; ++j) {
            x = x * 1103515245u + 12345u;
            // skewed towards the common letters
            const quint32 r = (x >> 16) % 676;
            out += letters[int(r / 26 < 13 ? r % 13 : r % 26)];
        }
        if (i % 3 == 0)
            out += "/SM";
        out += '\n';
    }
    return out;
}

// Best of `runs` (robust against a loaded machine), in microseconds.
template<typename F>
qint64 bestOf(int runs, F f)
{
    qint64 best = std::numeric_limits<qint64>::max();
    for (int i = 0; i < runs; ++i) {
        QElapsedTimer t;
        t.start();
        f();
        best = std::min(best, t.nsecsElapsed() / 1000);
    }
    return best;
}

void addSynthetic(WordPredictor &p)
{
    QByteArray dic = syntheticDictionary(80000);
    QBuffer buf(&dic);
    buf.open(QIODevice::ReadOnly);
    p.addDictionary(buf, true);
}

} // namespace

class TestWordPredictor : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase()
    {
        m_small.load(QStringLiteral("en_US"), false);
        QVERIFY(m_small.loaded());
        m_big.load(QStringLiteral("en_US"), false);
        addSynthetic(m_big);
    }

    void distance_data()
    {
        QTest::addColumn<QString>("a");
        QTest::addColumn<QString>("b");
        QTest::addColumn<int>("limit");
        QTest::addColumn<int>("expected");
        QTest::newRow("same") << "word" << "word" << 2 << 0;
        QTest::newRow("swap") << "teh" << "the" << 2 << 1;
        QTest::newRow("sub") << "cat" << "cut" << 2 << 1;
        QTest::newRow("insert") << "helo" << "hello" << 2 << 1;
        QTest::newRow("swap2") << "recieve" << "receive" << 2 << 1;
        QTest::newRow("two") << "wrod" << "wool" << 2 << 2;
        QTest::newRow("far") << "abc" << "xyz" << 2 << 3;
        QTest::newRow("length") << "a" << "abcdef" << 2 << 3;
        QTest::newRow("empty") << "" << "ab" << 2 << 2;
        QTest::newRow("long") << QString(80, QLatin1Char('a')) << QString(79, QLatin1Char('a')) + QLatin1Char('b') << 2 << 1;
    }
    void distance()
    {
        QFETCH(QString, a);
        QFETCH(QString, b);
        QFETCH(int, limit);
        QFETCH(int, expected);
        QCOMPARE(WordPredictor::distance(a, b, limit), expected);
        QCOMPARE(WordPredictor::distance(b, a, limit), expected);
    }

    void suggestions()
    {
        auto s = m_small.suggest(QStringLiteral("teh"));
        QCOMPARE(s.correction, QStringLiteral("the"));
        s = m_small.suggest(QStringLiteral("Teh"));
        QCOMPARE(s.correction, QStringLiteral("The"));
        s = m_small.suggest(QStringLiteral("th"));
        QVERIFY(s.correction.isEmpty());   // a prefix of common words is completed, not corrected
        QVERIFY(s.others.contains(QStringLiteral("the")));
        QVERIFY(s.others.size() <= 3);
        s = m_small.suggest(QStringLiteral("the"));
        QVERIFY(s.correction.isEmpty());
    }

    // The answers with a big dictionary, recorded from the plain full scan: a faster
    // lookup must not change them.
    void bigDictionaryAnswers()
    {
        const QStringList typed { QStringLiteral("teh"), QStringLiteral("th"), QStringLiteral("helo"),
                                  QStringLiteral("recieve"), QStringLiteral("abd"), QStringLiteral("Wor"),
                                  QStringLiteral("a"), QStringLiteral("wonderfull"), QStringLiteral("tsa") };
        QStringList got;
        for (const QString &t : typed) {
            const auto s = m_big.suggest(t, 3);
            QVERIFY2(s.others.size() <= 3, qPrintable(t));
            got.append(t + QLatin1String(": ") + s.correction + QLatin1String(" | ") + s.others.join(QLatin1Char(',')));
        }
        const QStringList expected {
            QStringLiteral("teh:  | tehevi,tehrw,tehnbcehiae"),   // "teh" is a word of the synthetic list
            QStringLiteral("th:  | the,that,this"),
            QStringLiteral("helo:  | "),
            QStringLiteral("recieve: receive | believe"),
            QStringLiteral("abd: and | abdbvecucb,abdcpovhdu,abddfngh"),
            QStringLiteral("Wor:  | Work,World,Word"),
            QStringLiteral("a:  | and,as,at"),
            QStringLiteral("wonderfull: wonderful | "),
            QStringLiteral("tsa: tea | tsadhonuo,tsamfe,tsajw"),
        };
        QCOMPARE(got, expected);
    }

    // Performance guard: the lookups of a typed word with an 80k word dictionary stay
    // well inside a frame on the host (best of several runs, so a busy machine does not
    // fail it). The phone's cores are several times slower, hence the margin.
    void lookupIsFast()
    {
        if (qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE") > 1)
            QSKIP("speed budget for real hardware; this run is emulated or slowed (TESSERA_TEST_TIMEOUT_SCALE)");
        const QStringList typed { QStringLiteral("teh"), QStringLiteral("helo"), QStringLiteral("recieve"),
                                  QStringLiteral("wonderfull"), QStringLiteral("a"), QStringLiteral("th") };
        qint64 total = 0;
        for (const QString &t : typed) {
            const qint64 us = bestOf(7, [&] { (void)m_big.suggest(t, 3); });
            qInfo("suggest(%s): %lld us", qPrintable(t), us);
            total += us;
        }
        qInfo("all lookups: %lld us", total);
        QVERIFY2(total < 12000, qPrintable(QStringLiteral("%1 us").arg(total)));
    }

    void loadIsFast()
    {
        if (qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE") > 1)
            QSKIP("speed budget for real hardware; this run is emulated or slowed (TESSERA_TEST_TIMEOUT_SCALE)");
        const qint64 us = bestOf(3, [] {
            WordPredictor p;
            p.load(QStringLiteral("en_US"), false);
            addSynthetic(p);
        });
        qInfo("load 80k words: %lld us", us);
        QVERIFY2(us < 400000, qPrintable(QStringLiteral("%1 us").arg(us)));
    }

private:
    WordPredictor m_small;
    WordPredictor m_big;
};

QTEST_GUILESS_MAIN(TestWordPredictor)
#include "tst_wordpredictor.moc"
