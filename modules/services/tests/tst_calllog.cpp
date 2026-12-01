// SPDX-License-Identifier: GPL-3.0-or-later
// Shared call log (apps-comm S-2): every finished call lands in calls.json,
// rings nobody answered as "missed", with the mock telephony backend.
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>
#include <QTest>

#include "telephony.h"

class TestCallLog : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;
    QString path() const { return m_dir.filePath(QStringLiteral("sub/calls.json")); }
    static QVariantMap row(const QVariantList &l, int i) { return l.at(i).toMap(); }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        auto *t = Telephony::instance();
        QVERIFY(t->resetMock());
        QVERIFY2(t->callLogPath().isEmpty(), "mock / ephemeral sessions never write the real log");
    }
    void init()
    {
        QFile::remove(path());
        auto *t = Telephony::instance();
        t->resetMock();
        t->setCallLogPath(path());
    }
    void cleanup() { Telephony::instance()->setCallLogPath(QString()); }

    void outgoingAnsweredCall()
    {
        auto *t = Telephony::instance();
        t->dial(QStringLiteral("+1 555 0100"));
        QTRY_COMPARE(t->callState(), QStringLiteral("dialing"));
        QVERIFY(t->simulateRemoteAnswer());
        QTRY_COMPARE(t->callState(), QStringLiteral("active"));
        QVERIFY(t->advanceClock(65000));
        t->hangup();
        QTRY_COMPARE(t->callState(), QStringLiteral("idle"));
        const QVariantList log = t->callLog();
        QCOMPARE(log.size(), 1);
        QCOMPARE(row(log, 0).value(QStringLiteral("direction")).toString(), QStringLiteral("out"));
        QCOMPARE(row(log, 0).value(QStringLiteral("number")).toString(), QStringLiteral("+1 555 0100"));
        QCOMPARE(row(log, 0).value(QStringLiteral("duration")).toInt(), 65);
        QVERIFY(row(log, 0).value(QStringLiteral("time")).toLongLong() > 0);
        QVERIFY(!row(log, 0).value(QStringLiteral("id")).toString().isEmpty());
    }
    void missedAndAnsweredIncoming()
    {
        auto *t = Telephony::instance();
        QVERIFY(t->simulateIncomingCall(QStringLiteral("+1 555 0142"), QStringLiteral("Mira Okonkwo")));
        QTRY_COMPARE(t->callState(), QStringLiteral("ringing"));
        QVERIFY(t->simulateRemoteHangup());
        QTRY_COMPARE(t->callState(), QStringLiteral("idle"));

        QVERIFY(t->simulateIncomingCall(QStringLiteral("+1 555 0107")));
        QTRY_COMPARE(t->callState(), QStringLiteral("ringing"));
        t->accept();
        QTRY_COMPARE(t->callState(), QStringLiteral("active"));
        QVERIFY(t->advanceClock(12000));
        t->hangup();
        QTRY_COMPARE(t->callState(), QStringLiteral("idle"));

        const QVariantList log = t->callLog();
        QCOMPARE(log.size(), 2);                                     // newest last
        QCOMPARE(row(log, 0).value(QStringLiteral("direction")).toString(), QStringLiteral("missed"));
        QCOMPARE(row(log, 0).value(QStringLiteral("name")).toString(), QStringLiteral("Mira Okonkwo"));
        QCOMPARE(row(log, 0).value(QStringLiteral("duration")).toInt(), 0);
        QCOMPARE(row(log, 1).value(QStringLiteral("direction")).toString(), QStringLiteral("in"));
        QCOMPARE(row(log, 1).value(QStringLiteral("duration")).toInt(), 12);
        // ids are unique so the Phone app can merge without duplicates
        QVERIFY(row(log, 0).value(QStringLiteral("id")) != row(log, 1).value(QStringLiteral("id")));
    }
    void keepsExistingRowsAndCaps()
    {
        QJsonArray seed;
        for (int i = 0; i < Telephony::kCallLogMax; ++i)
            seed.append(QJsonObject{{QStringLiteral("id"), QString::number(i)}, {QStringLiteral("number"), QStringLiteral("1")},
                                    {QStringLiteral("direction"), QStringLiteral("out")}, {QStringLiteral("time"), i},
                                    {QStringLiteral("duration"), 1}});
        QDir().mkpath(QFileInfo(path()).absolutePath());
        QFile f(path());
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QJsonDocument(seed).toJson());
        f.close();

        auto *t = Telephony::instance();
        QVERIFY(t->simulateIncomingCall(QStringLiteral("+1 555 0199")));
        QTRY_COMPARE(t->callState(), QStringLiteral("ringing"));
        QVERIFY(t->simulateRemoteHangup());
        QTRY_COMPARE(t->callState(), QStringLiteral("idle"));
        const QVariantList log = t->callLog();
        QCOMPARE(log.size(), Telephony::kCallLogMax);
        QCOMPARE(row(log, 0).value(QStringLiteral("id")).toString(), QStringLiteral("1"));   // oldest dropped
        QCOMPARE(row(log, log.size() - 1).value(QStringLiteral("number")).toString(), QStringLiteral("+1 555 0199"));
    }
    void noPathWritesNothing()
    {
        auto *t = Telephony::instance();
        t->setCallLogPath(QString());
        QVERIFY(t->simulateIncomingCall(QStringLiteral("+1 555 0101")));
        QTRY_COMPARE(t->callState(), QStringLiteral("ringing"));
        QVERIFY(t->simulateRemoteHangup());
        QTRY_COMPARE(t->callState(), QStringLiteral("idle"));
        QVERIFY(!QFile::exists(path()));
        QVERIFY(t->callLog().isEmpty());
    }
};

QTEST_GUILESS_MAIN(TestCallLog)
#include "tst_calllog.moc"
