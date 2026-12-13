// SPDX-License-Identifier: GPL-3.0-or-later
#include "prefsstore.h"

#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

// Slow runners (QEMU user emulation in a package build's check) set TESSERA_TEST_TIMEOUT_SCALE.
static int tstScale()
{
    const int n = qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE");
    return n > 0 ? n : 1;
}

class TstPrefsStore : public QObject
{
    Q_OBJECT

    static QJsonObject readJson(const QString &path)
    {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }

private Q_SLOTS:
    void dottedKeysAreNested()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        QVERIFY(p.setValue("display.autoLock", 120));
        QVERIFY(p.setValue("display.textSize", 4));
        const QJsonObject root = readJson(p.settingsPath());
        QCOMPARE(root.value("display").toObject().value("autoLock").toInt(), 120);
        QCOMPARE(p.value("display.textSize").toInt(), 4);
        QCOMPARE(p.value("display.missing", 7).toInt(), 7);
        p.remove("display.autoLock");
        QVERIFY(!p.value("display.autoLock").isValid());
        QCOMPARE(p.value("display.textSize").toInt(), 4);
    }

    void fileIsPrivate()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        p.setValue("a.b", true);
        const auto perms = QFile::permissions(p.settingsPath());
        QVERIFY(perms & QFileDevice::ReadOwner);
        QVERIFY(perms & QFileDevice::WriteOwner);
        QVERIFY(!(perms & (QFileDevice::ReadGroup | QFileDevice::ReadOther | QFileDevice::WriteGroup | QFileDevice::WriteOther)));
    }

    // The shell and the setup assistant write the same file: our write must re-read it and keep their keys.
    void writesPatchOnlyOurKey()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        p.setValue("sound.volume", 0.5);
        // Another process adds a section behind our back.
        QJsonObject root = readJson(p.settingsPath());
        root["setup"] = QJsonObject{{"language", "nl"}, {"complete", true}};
        root["usage"] = QJsonObject{{"org.tessera.Phone", 3}};
        QFile f(p.settingsPath());
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(QJsonDocument(root).toJson());
        f.close();

        p.setValue("sound.haptics", false);
        const QJsonObject after = readJson(p.settingsPath());
        QCOMPARE(after.value("setup").toObject().value("language").toString(), QString("nl"));
        QCOMPARE(after.value("usage").toObject().value("org.tessera.Phone").toInt(), 3);
        QCOMPARE(after.value("sound").toObject().value("volume").toDouble(), 0.5);
        QCOMPARE(after.value("sound").toObject().value("haptics").toBool(), false);
    }

    void externalEditsBumpRevision()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        p.setValue("x.y", 1);
        QSignalSpy spy(&p, &PrefsStore::changed);
        QJsonObject root = readJson(p.settingsPath());
        root["x"] = QJsonObject{{"y", 2}};
        QFile f(p.settingsPath());
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(QJsonDocument(root).toJson());
        f.close();
        QTRY_VERIFY_WITH_TIMEOUT(spy.count() > 0, 3000 * tstScale());
        QCOMPARE(p.value("x.y").toInt(), 2);
    }

    // The shell (Control Center toggles, the auto appearance schedule) rewrites shell.conf while Settings is
    // open: the revision bumps and the rows show the new truth.
    void shellConfEditsBumpRevisionAndShowInValues()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        p.setShellValue("doNotDisturb", false);
        QVERIFY(!p.shellBool("doNotDisturb"));
        QSignalSpy spy(&p, &PrefsStore::changed);
        {
            QSettings shell(p.shellConfPath(), QSettings::IniFormat); // what ShellState does
            shell.setValue("doNotDisturb", true);
            shell.setValue("darkMode", true);
            shell.sync();
        }
        QTRY_VERIFY_WITH_TIMEOUT(spy.count() > 0, 3000 * tstScale());
        QTRY_VERIFY_WITH_TIMEOUT(p.shellBool("doNotDisturb"), 3000 * tstScale());
        QVERIFY(p.shellBool("darkMode"));
    }

    // notifications.previews used to be a bool; it is now "always" | "unlocked" | "never".
    void previewsMigrateFromTheBoolKey()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        QCOMPARE(p.previewsMode(), QString("always"));          // missing: default
        QFile f(p.settingsPath());
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(R"({"notifications": {"previews": false, "apps": {"a.b": {"allow": true}}}})");
        f.close();
        QTRY_COMPARE_WITH_TIMEOUT(p.previewsMode(), QString("never"), 3000 * tstScale());
        QCOMPARE(PrefsStore::previewsModeFrom(true), QString("always"));
        QCOMPARE(PrefsStore::previewsModeFrom(QString("unlocked")), QString("unlocked"));
        QCOMPARE(PrefsStore::previewsModeFrom(QString("bogus")), QString("always"));
        QVERIFY(!p.setPreviewsMode("sometimes"));
        QVERIFY(p.setPreviewsMode("unlocked"));
        const QJsonObject root = readJson(p.settingsPath());
        const QJsonObject n = root.value("notifications").toObject();
        QCOMPARE(n.value("previews").toString(), QString("unlocked"));
        QVERIFY(n.value("apps").toObject().contains("a.b"));     // the rest of the group is untouched
        QCOMPARE(p.previewsMode(), QString("unlocked"));
    }

    void memoryOnlyNeverTouchesDisk()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setConfigDir(dir.path());
        p.setMemoryOnly(true);
        p.setValue("a.b", 1);
        p.setShellValue("darkMode", true);
        p.setWallpaper("both", "tides");
        QCOMPARE(p.value("a.b").toInt(), 1);
        QVERIFY(p.shellBool("darkMode"));
        QCOMPARE(p.wallpaperId("lock"), QString("tides"));
        QVERIFY(QDir(dir.path()).isEmpty());
    }

    void shellConfIsPlainIni()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        p.setShellValue("appearanceMode", "auto");
        p.setShellValue("reduceMotion", true);
        p.setShellValue("doNotDisturb", false);
        QSettings s(p.shellConfPath(), QSettings::IniFormat);
        QCOMPARE(s.value("appearanceMode").toString(), QString("auto"));
        QCOMPARE(s.value("reduceMotion").toString(), QString("true"));
        QVERIFY(p.shellBool("reduceMotion"));
        QVERIFY(!p.shellBool("doNotDisturb", true));
        QVERIFY(p.shellBool("neverWritten", true));
    }

    // Wallpaper selection reaches both the shell's wallpaper.ini and the shared store.
    void wallpaperSelection()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        QCOMPARE(p.wallpaperId("home"), QString("dusk")); // default
        p.setWallpaper("home", "orchid");
        QCOMPARE(p.wallpaperId("home"), QString("orchid"));
        QCOMPARE(p.wallpaperId("lock"), QString("dusk"));
        p.setWallpaper("both", "glow");
        QSettings ini(p.wallpaperIniPath(), QSettings::IniFormat);
        QCOMPARE(ini.value("home").toString(), QString("glow"));
        QCOMPARE(ini.value("lock").toString(), QString("glow"));
        QCOMPARE(p.value("wallpaper.lock").toString(), QString("glow"));
    }

    // A file that exists but does not parse (partial write, other writer's bug) must be left alone:
    // it holds the passcode record.
    void corruptFileIsNeverOverwritten()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        QByteArray bytes = R"({"passcode":{"hash":"ab"},"setup":{"complete":true}})";
        bytes.append('\x01');
        {
            QFile f(p.settingsPath());
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(bytes);
        }
        const auto warns = [] { QTest::ignoreMessage(QtWarningMsg, QRegularExpression("settings.json")); };
        warns();
        QVERIFY(!p.setValue("sound.volume", 0.3));
        warns();
        QVERIFY(!p.writeTopLevel("passcode", QJsonObject{}));
        warns();
        QVERIFY(!p.removeTopLevel("passcode"));
        warns();
        p.remove("setup.complete");
        QFile f(p.settingsPath());
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), bytes);
    }

    void nonObjectTopLevelIsRefused()
    {
        QTemporaryDir dir;
        PrefsStore p{PrefsStore::Standalone{}};
        p.setMemoryOnly(false);
        p.setConfigDir(dir.path());
        QFile f(p.settingsPath());
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("[1,2]");
        f.close();
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression("settings.json"));
        QVERIFY(!p.setValue("a", 1));
    }
};

QTEST_GUILESS_MAIN(TstPrefsStore)
#include "tst_prefsstore.moc"
