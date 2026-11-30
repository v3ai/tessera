// SPDX-License-Identifier: GPL-3.0-or-later
#include "setupstore.h"

#include <QCryptographicHash>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

class TstSetupStore : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void persistsAndReloads()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("sub/settings.json");
        {
            SetupStore s;
            s.setPath(path);
            s.setLanguage("de");
            s.setRegion("DE");
            s.setAppearance("auto");
            s.setComplete(true);
        }
        SetupStore t;
        t.setPath(path);
        QCOMPARE(t.language(), QString("de"));
        QCOMPARE(t.region(), QString("DE"));
        QCOMPARE(t.appearance(), QString("auto"));
        QVERIFY(t.complete());
    }
    void passcodeIsHashedAndVerifies()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("settings.json");
        SetupStore s;
        s.setPath(path);
        QVERIFY(!s.passcodeSet());
        QVERIFY(!s.setPasscode("12345"));
        QVERIFY(!s.setPasscode("12345a"));
        QVERIFY(!s.setPasscode("1234567"));
        QVERIFY(!s.passcodeSet());
        QSignalSpy spy(&s, &SetupStore::passcodeSetChanged);
        QVERIFY(s.setPasscode("482913"));
        QCOMPARE(spy.count(), 1);
        QVERIFY(s.passcodeSet());
        QVERIFY(s.verifyPasscode("482913"));
        QVERIFY(!s.verifyPasscode("482914"));
        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QVERIFY(!f.readAll().contains("482913"));
        QVERIFY(SetupStore::verifyAt(path, "482913"));
        QVERIFY(!SetupStore::verifyAt(path, "000000"));
        QVERIFY(!SetupStore::verifyAt(dir.filePath("none.json"), "482913"));
        SetupStore t;
        t.setPath(path);
        QVERIFY(t.passcodeSet());
        QVERIFY(t.verifyPasscode("482913"));
        t.clearPasscode();
        QVERIFY(!SetupStore::verifyAt(path, "482913"));
    }
    void usesPbkdf2AndReadsLegacy()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("settings.json");
        SetupStore s;
        s.setPath(path);
        QVERIFY(s.setPasscode("135790"));
        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const auto pc = QJsonDocument::fromJson(f.readAll()).object()["passcode"].toObject();
        QCOMPARE(pc["algo"].toString(), QString("pbkdf2-sha256"));
        QVERIFY(pc["iterations"].toInt() >= 100000);
        // First-version file (iterated SHA-256, 20000 rounds) still verifies.
        const QByteArray salt = QByteArray::fromHex("00112233445566778899aabbccddeeff");
        QByteArray h = salt + QByteArray("246810");
        for (int i = 0; i < 20000; ++i)
            h = QCryptographicHash::hash(h + salt, QCryptographicHash::Sha256);
        const QString legacy = dir.filePath("legacy.json");
        QFile l(legacy);
        QVERIFY(l.open(QIODevice::WriteOnly));
        l.write(QJsonDocument(QJsonObject{{"passcode", QJsonObject{{"algo", "sha256-iter"}, {"iterations", 20000},
            {"salt", QString::fromLatin1(salt.toHex())}, {"hash", QString::fromLatin1(h.toHex())}}}}).toJson());
        l.close();
        QVERIFY(SetupStore::verifyAt(legacy, "246810"));
        QVERIFY(!SetupStore::verifyAt(legacy, "246811"));
    }
    void keepsForeignKeys()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("settings.json");
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(R"({"wallpaper":{"id":"aurora"}})");
        f.close();
        SetupStore s;
        s.setPath(path);
        s.setLanguage("fr");
        QVERIFY(f.open(QIODevice::ReadOnly));
        const auto o = QJsonDocument::fromJson(f.readAll()).object();
        QCOMPARE(o["wallpaper"].toObject()["id"].toString(), QString("aurora"));
        QCOMPARE(o["setup"].toObject()["language"].toString(), QString("fr"));
    }
    void memoryOnlyWithoutPath()
    {
        SetupStore s; // ephemeral test session: no file
        QVERIFY(s.path().isEmpty());
        s.setLanguage("it");
        QVERIFY(s.setPasscode("111222"));
        QVERIFY(s.verifyPasscode("111222"));
    }
};

QTEST_GUILESS_MAIN(TstSetupStore)
#include "tst_setupstore.moc"
