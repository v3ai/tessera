// SPDX-License-Identifier: GPL-3.0-or-later
#include "passcodestore.h"
#include "prefsstore.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QJsonObject>
#include <QPasswordDigestor>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

class TstPasscode : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;

private Q_SLOTS:
    void initTestCase()
    {
        PrefsStore::instance()->setMemoryOnly(false);
        PrefsStore::instance()->setConfigDir(m_dir.path());
    }
    void init() { PasscodeStore::instance()->clear(); }

    // The record must be exactly what modules/core Passcode writes and verifies.
    void recordFormatMatchesTheShell()
    {
        const QByteArray salt = QByteArray::fromHex("00112233445566778899aabbccddeeff");
        const QJsonObject r = PasscodeStore::makeRecord("123456", salt);
        QCOMPARE(r.value("algo").toString(), QString("pbkdf2-sha256"));
        QCOMPARE(r.value("iterations").toInt(), 100000);
        QCOMPARE(r.value("length").toInt(), 6);
        QCOMPARE(r.value("salt").toString(), QString("00112233445566778899aabbccddeeff"));
        const QByteArray expect = QPasswordDigestor::deriveKeyPbkdf2(QCryptographicHash::Sha256, "123456", salt, 100000, 32);
        QCOMPARE(r.value("hash").toString(), QString::fromLatin1(expect.toHex()));
        QCOMPARE(r.keys().size(), 5);
    }

    void freshSaltEveryTime()
    {
        const QJsonObject a = PasscodeStore::makeRecord("2468");
        const QJsonObject b = PasscodeStore::makeRecord("2468");
        QCOMPARE(a.value("salt").toString().size(), 32);
        QVERIFY(a.value("salt") != b.value("salt"));
        QVERIFY(a.value("hash") != b.value("hash"));
    }

    void checkRecord()
    {
        const QJsonObject r = PasscodeStore::makeRecord("8421");
        QVERIFY(PasscodeStore::checkRecord(r, "8421"));
        QVERIFY(!PasscodeStore::checkRecord(r, "8422"));
        QVERIFY(!PasscodeStore::checkRecord(r, ""));
        QVERIFY(!PasscodeStore::checkRecord(QJsonObject(), "8421"));
    }

    // Records written by the setup assistant before pbkdf2 still verify.
    void legacyRecordStillVerifies()
    {
        const QByteArray salt = QByteArray::fromHex("a1b2c3d4");
        QByteArray h = salt + QByteArray("5555");
        for (int i = 0; i < 10; ++i)
            h = QCryptographicHash::hash(h + salt, QCryptographicHash::Sha256);
        QJsonObject r{{"algo", "sha256-iter"}, {"iterations", 10}, {"salt", "a1b2c3d4"}, {"hash", QString::fromLatin1(h.toHex())}};
        QVERIFY(PasscodeStore::checkRecord(r, "5555"));
        QVERIFY(!PasscodeStore::checkRecord(r, "5556"));
    }

    void validCodes()
    {
        auto &p = *PasscodeStore::instance();
        QVERIFY(p.validCode("1234"));
        QVERIFY(p.validCode("123456789012"));
        QVERIFY(!p.validCode("123"));
        QVERIFY(!p.validCode("1234567890123"));
        QVERIFY(!p.validCode("12a4"));
        QVERIFY(!p.validCode(""));
    }

    void setWritesOnlyThePasscodeKey()
    {
        PrefsStore::instance()->setValue("keep.me", 42);
        auto *p = PasscodeStore::instance();
        QVERIFY(!p->isSet());
        QVERIFY(!p->set("12"));              // too short
        QVERIFY(p->set("246810"));
        QVERIFY(p->isSet());
        QCOMPARE(p->length(), 6);
        QCOMPARE(PrefsStore::instance()->value("keep.me").toInt(), 42);
        const QVariantMap rec = PrefsStore::instance()->value("passcode").toMap();
        QCOMPARE(rec.value("algo").toString(), QString("pbkdf2-sha256"));
        QVERIFY(PasscodeStore::checkRecord(PrefsStore::instance()->document().value("passcode").toObject(), "246810"));
        p->clear();
        QVERIFY(!p->isSet());
        QCOMPARE(PrefsStore::instance()->value("keep.me").toInt(), 42);
    }

    void asyncVerify()
    {
        auto *p = PasscodeStore::instance();
        QVERIFY(p->set("1357"));
        QSignalSpy spy(p, &PasscodeStore::verified);
        p->verify("0000");
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 1, 5000);
        QCOMPARE(spy.takeFirst().at(0).toBool(), false);
        QCOMPARE(p->failedAttempts(), 1);
        p->verify("1357");
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 1, 5000);
        QCOMPARE(spy.takeFirst().at(0).toBool(), true);
        QCOMPARE(p->failedAttempts(), 0);
    }

    void setAsyncDerivesOffTheMainThread()
    {
        auto *p = PasscodeStore::instance();
        QSignalSpy spy(p, &PasscodeStore::setFinished);
        p->setAsync("24680");
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 1, 5000);
        QVERIFY(spy.takeFirst().at(0).toBool());
        QVERIFY(p->verifySync("24680"));
        p->setAsync("12");                       // invalid
        QTRY_COMPARE(spy.count(), 1);
        QVERIFY(!spy.takeFirst().at(0).toBool());
    }

    // 5 wrong codes in a row lock attempts for 30 s, even for the right code.
    void backoff()
    {
        auto *p = PasscodeStore::instance();
        QVERIFY(p->set("9999"));
        for (int i = 0; i < 4; ++i)
            QVERIFY(!p->verifySync("1111"));
        QCOMPARE(p->retryAfter(), 0);
        QVERIFY(!p->verifySync("1111"));
        QCOMPARE(p->failedAttempts(), 5);
        QVERIFY(p->retryAfter() > 25 && p->retryAfter() <= 30);
        QVERIFY(!p->verifySync("9999"));
        // The deadline survives a relaunch: it is in settings.json, not only in memory.
        const QJsonObject b = PrefsStore::instance()->document().value("passcodeBackoff").toObject();
        QCOMPARE(b.value("failed").toInt(), 5);
        QVERIFY(qint64(b.value("until").toDouble()) > QDateTime::currentMSecsSinceEpoch());
        p->reloadBackoff();
        QCOMPARE(p->failedAttempts(), 5);
        QVERIFY(p->retryAfter() > 25 && p->retryAfter() <= 30);
        // Setting a new passcode resets the counters.
        QVERIFY(p->set("9999"));
        QCOMPARE(p->retryAfter(), 0);
        QVERIFY(p->verifySync("9999"));
    }
};

QTEST_GUILESS_MAIN(TstPasscode)
#include "tst_passcode.moc"
