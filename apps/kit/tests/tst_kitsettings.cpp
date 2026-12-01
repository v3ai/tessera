// SPDX-License-Identifier: GPL-3.0-or-later
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "kithaptics.h"
#include "kitsettings.h"
#include "kitspring.h"

// Slow runners (QEMU user emulation in the pmOS package check) set TESSERA_TEST_TIMEOUT_SCALE.
static int tstScale()
{
    const int n = qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE");
    return n > 0 ? n : 1;
}

class TestKitSettings : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;

    void writeConf(bool dark, bool reduceMotion = false)
    {
        QSettings s(m_dir.path() + QStringLiteral("/tessera/shell.conf"), QSettings::IniFormat);
        s.setValue(QStringLiteral("darkMode"), dark);
        s.setValue(QStringLiteral("reduceMotion"), reduceMotion);
        s.sync();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        QVERIFY(QDir().mkpath(m_dir.path() + QStringLiteral("/tessera")));
        qputenv("XDG_CONFIG_HOME", m_dir.path().toUtf8());
        qunsetenv("TESSERA_KIT_DARK");
    }

    void followsShellConfAndReloads()
    {
        writeConf(true, true);
        KitSettings s;
        QCOMPARE(s.configFile(), m_dir.path() + QStringLiteral("/tessera/shell.conf"));
        QVERIFY(s.dark());
        QVERIFY(s.reduceMotion());
        QVERIFY(s.mock()); // TESSERA_MOCK=1 in the test environment

        QSignalSpy darkSpy(&s, &KitSettings::darkChanged);
        writeConf(false);
        s.reload();
        QVERIFY(!s.dark());
        QVERIFY(!s.reduceMotion());
        QVERIFY(darkSpy.count() >= 1);
    }

    void watchesTheFileForLiveChanges()
    {
        writeConf(false);
        KitSettings s;
        QVERIFY(!s.dark());
        QSignalSpy darkSpy(&s, &KitSettings::darkChanged);
        writeConf(true);
        QTRY_VERIFY_WITH_TIMEOUT(s.dark(), 3000);
        QVERIFY(darkSpy.count() >= 1);
    }

    void overrideBeatsFile()
    {
        writeConf(true);
        KitSettings s;
        QVERIFY(s.dark());
        s.setDarkOverride(0);
        QVERIFY(!s.dark());
        s.setDarkOverride(1);
        QVERIFY(s.dark());
        s.setDarkOverride(-1);
        QVERIFY(s.dark());
    }

    void environmentOverride()
    {
        writeConf(false);
        qputenv("TESSERA_KIT_DARK", "1");
        KitSettings s;
        QVERIFY(s.dark());
        qputenv("TESSERA_KIT_DARK", "0");
        writeConf(true);
        KitSettings s2;
        QVERIFY(!s2.dark());
        qunsetenv("TESSERA_KIT_DARK");
    }

    void missingConfIsLight()
    {
        QTemporaryDir empty;
        qputenv("XDG_CONFIG_HOME", empty.path().toUtf8());
        KitSettings s;
        QVERIFY(!s.dark());
        qputenv("XDG_CONFIG_HOME", m_dir.path().toUtf8());
    }

    void hapticsAreRecordedAndNoOpInMock()
    {
        KitHaptics h;
        QSignalSpy spy(&h, &KitHaptics::triggered);
        h.selection();
        QCOMPARE(h.lastEvent(), QStringLiteral("selection"));
        h.impact(KitHaptics::Heavy);
        QCOMPARE(h.lastEvent(), QStringLiteral("impact-heavy"));
        h.impact(99); // out of range falls back to medium
        QCOMPARE(h.lastEvent(), QStringLiteral("impact-medium"));
        h.notification(KitHaptics::Error);
        QCOMPARE(h.lastEvent(), QStringLiteral("notification-error"));
        QCOMPARE(h.eventCount(), 4);
        QCOMPARE(spy.count(), 4);
        h.setEnabled(false);
        h.selection();
        QCOMPARE(h.eventCount(), 4);
        h.setEnabled(true);
        h.reset();
        QCOMPARE(h.eventCount(), 0);
    }

    // Selection ticks are rate limited per source (35 ms): a fast wheel spin must not buzz.
    void selectionIsRateLimited()
    {
        KitHaptics h;
        QElapsedTimer t;
        t.start();
        for (int i = 0; i < 10; ++i)
            h.selection();
        QVERIFY(t.elapsed() < 30);
        QCOMPARE(h.eventCount(), 1);
        // other sources have their own budget; impacts are never limited
        QObject a, b;
        h.selection(&a);
        h.selection(&b);
        h.selection(&a);
        QCOMPARE(h.eventCount(), 3);
        h.impact(KitHaptics::Light);
        h.impact(KitHaptics::Light);
        QCOMPARE(h.eventCount(), 5);
        QTest::qWait(KitHaptics::selectionInterval + 10);
        h.selection();
        h.selection(&a);
        QCOMPARE(h.eventCount(), 7);
        h.reset(); // reset forgets the budget too
        h.selection();
        QCOMPARE(h.eventCount(), 1);
    }

    // The Settings app writes text size, bold text and haptics into settings.json: running apps follow.
    void followsSettingsJsonLive()
    {
        auto writeJson = [this](int textSize, bool bold, bool haptics) {
            QFile f(m_dir.path() + QStringLiteral("/tessera/settings.json"));
            QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
            f.write(QJsonDocument(QJsonObject{
                {QStringLiteral("display"), QJsonObject{{QStringLiteral("textSize"), textSize}}},
                {QStringLiteral("accessibility"), QJsonObject{{QStringLiteral("boldText"), bold}}},
                {QStringLiteral("sound"), QJsonObject{{QStringLiteral("haptics"), haptics}}}}).toJson());
        };
        writeConf(false);
        KitSettings s;
        QCOMPARE(s.textScale(), 1.0);
        QVERIFY(!s.boldText());
        QVERIFY(s.hapticsEnabled());
        QSignalSpy text(&s, &KitSettings::textChanged);
        writeJson(6, true, false);
        QTRY_VERIFY_WITH_TIMEOUT(s.textScale() > 1.3, 3000 * tstScale());
        QVERIFY(s.boldText());
        QVERIFY(!s.hapticsEnabled());
        QVERIFY(!KitSettings::systemHaptics());
        QVERIFY(text.count() >= 1);
        KitHaptics h;
        h.selection();
        QCOMPARE(h.eventCount(), 0); // silenced
        writeJson(3, false, true);
        QTRY_VERIFY_WITH_TIMEOUT(s.textScale() == 1.0, 3000 * tstScale());
        QTRY_VERIFY_WITH_TIMEOUT(s.hapticsEnabled(), 3000 * tstScale());
        h.selection();
        QCOMPARE(h.eventCount(), 1);
        QFile::remove(m_dir.path() + QStringLiteral("/tessera/settings.json"));
    }

    void springIntegratesAndSettles()
    {
        KitSpring sp;
        sp.setPreset(QVariantMap{{QStringLiteral("response"), 0.4}, {QStringLiteral("dampingFraction"), 1.0}});
        QCOMPARE(sp.response(), 0.4);
        sp.snapTo(0);
        QSignalSpy settled(&sp, &KitSpring::settled);
        sp.animateTo(10, 0);
        QVERIFY(sp.running());
        qreal prev = 0;
        for (int i = 0; i < 600 && settled.isEmpty(); ++i) {
            sp.advance(1.0 / 120);
            QVERIFY2(sp.value() >= prev - 1e-9, "critically damped spring is monotonic");
            QVERIFY(sp.value() <= 10.0001);
            prev = sp.value();
        }
        QCOMPARE(sp.value(), 10.0);
        QCOMPARE(settled.count(), 1);
        // already at the target: settles immediately
        sp.animateTo(10);
        QCOMPARE(settled.count(), 2);
    }

    void springFinalSnapIsInvisibleWithSmallEpsilon()
    {
        // 0..1 values (navigation slide): the last jump must stay below 0.5 pt on a 393 pt screen.
        KitSpring sp;
        sp.setPreset(QVariantMap{{QStringLiteral("response"), 0.42}, {QStringLiteral("dampingFraction"), 1.0}});
        sp.setEpsilon(0.0005);
        sp.snapTo(0);
        QSignalSpy settled(&sp, &KitSpring::settled);
        sp.animateTo(1, 0);
        qreal prev = 0;
        for (int i = 0; i < 600 && settled.isEmpty(); ++i) {
            prev = sp.value();
            sp.advance(1.0 / 120);
        }
        QCOMPARE(sp.value(), 1.0);
        QVERIFY2((1.0 - prev) * 393 < 0.5, qPrintable(QString::number((1.0 - prev) * 393)));
    }

    void springKeepsReleaseVelocity()
    {
        KitSpring sp;
        sp.setPreset(QVariantMap{{QStringLiteral("response"), 0.5}, {QStringLiteral("dampingFraction"), 1.0}});
        sp.snapTo(0);
        sp.animateTo(0, 800); // flung away from rest: goes out before returning
        sp.advance(0.05);
        QVERIFY(sp.value() > 10);
    }
};

QTEST_MAIN(TestKitSettings)
#include "tst_kitsettings.moc"
