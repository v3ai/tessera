// SPDX-License-Identifier: GPL-3.0-or-later
#include "setupstore.h"
#include "registry.h"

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
    // Legacy API, memory only: the pbkdf2 record is no longer written (biometrics SU-1).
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
        s.setLanguage("de"); // writes the file
        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray text = f.readAll();
        QVERIFY(!text.contains("482913"));
        QVERIFY(!QJsonDocument::fromJson(text).object().contains("passcode"));
        QVERIFY(!SetupStore::verifyAt(path, "482913"));
        SetupStore t;
        t.setPath(path);
        QVERIFY(!t.passcodeSet());
        s.clearPasscode();
        QVERIFY(!s.passcodeSet());
    }
    // A record written before (Settings, an older setup) stays for the migration (spec 4.8).
    void keepsLegacyRecord()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("settings.json");
        const QByteArray salt = QByteArray::fromHex("00112233445566778899aabbccddeeff");
        QByteArray h = salt + QByteArray("246810");
        for (int i = 0; i < 20000; ++i)
            h = QCryptographicHash::hash(h + salt, QCryptographicHash::Sha256);
        QFile l(path);
        QVERIFY(l.open(QIODevice::WriteOnly));
        l.write(QJsonDocument(QJsonObject{{"passcode", QJsonObject{{"algo", "sha256-iter"}, {"iterations", 20000},
            {"salt", QString::fromLatin1(salt.toHex())}, {"hash", QString::fromLatin1(h.toHex())}}}}).toJson());
        l.close();
        QVERIFY(SetupStore::verifyAt(path, "246810"));
        QVERIFY(!SetupStore::verifyAt(path, "246811"));
        SetupStore s;
        s.setPath(path);
        QVERIFY(s.passcodeSet());
        QVERIFY(s.verifyPasscode("246810"));
        s.clearPasscode();
        s.setComplete(true);
        QVERIFY(SetupStore::verifyAt(path, "246810"));
    }
    // passcodeAuth: injected fake, else the Registry entry, else null.
    void passcodeAuthResolution()
    {
        SetupStore s;
        QVERIFY(!s.passcodeAuth());
        QObject reg;
        Registry::instance()->registerObject(QStringLiteral("PasscodeAuth"), &reg);
        QCOMPARE(s.passcodeAuth(), &reg);
        QObject fake;
        QSignalSpy spy(&s, &SetupStore::passcodeAuthChanged);
        s.setPasscodeAuth(&fake);
        QCOMPARE(spy.count(), 1);
        QCOMPARE(s.passcodeAuth(), &fake);
        s.setPasscodeAuth(nullptr);
        QCOMPARE(s.passcodeAuth(), &reg);
        Registry::instance()->unregisterObject(QStringLiteral("PasscodeAuth"));
        QVERIFY(!s.passcodeAuth());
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
