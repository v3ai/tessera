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

#include "kitdevice.h"
#include "kithaptics.h"
#include "kitsettings.h"
#include "kitspring.h"

// Slow runners (QEMU user emulation in a package build's check) set TESSERA_TEST_TIMEOUT_SCALE.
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

    // Apps follow the phone's performance tier (TESSERA_TIER from the shell) for keys nobody set;
    // a value in the files wins.
    void tierDefaultsForUnsetKeys()
    {
        KitDevice *dev = KitDevice::instance();
        QCOMPARE(dev->tier(), QStringLiteral("full")); // no TESSERA_TIER in the test environment
        QVERIFY(dev->hasCamera() && dev->hasModem() && dev->hasHaptics()); // unknown = present
        QCOMPARE(KitDevice::tierDefault(QStringLiteral("reduceMotion")).toBool(), false);
        {
            QSettings conf(m_dir.path() + QStringLiteral("/tessera/shell.conf"), QSettings::IniFormat);
            conf.clear(); // nobody chose reduce motion
            conf.setValue(QStringLiteral("darkMode"), false);
            conf.sync();
        }
        dev->setTier(QStringLiteral("minimal"));
        {
            KitSettings s;
            QVERIFY(s.reduceMotion());       // tier default
            QVERIFY(s.reduceTransparency()); // tier default
            QCOMPARE(s.blurQuality(), QStringLiteral("efficient"));
        }
        writeConf(false, false); // the user turned reduce motion off
        {
            KitSettings s;
            QVERIFY(!s.reduceMotion());
        }
        dev->setTier(QStringLiteral("full"));
        KitSettings s;
        QVERIFY(!s.reduceTransparency());
        const QVariantMap caps = KitDevice::parseCaps(QStringLiteral("tier=lite,camera=0,modem=no,haptics=1"));
        QCOMPARE(caps.value(QStringLiteral("camera")).toBool(), false);
        QCOMPARE(caps.value(QStringLiteral("modem")).toBool(), false);
        QCOMPARE(caps.value(QStringLiteral("haptics")).toBool(), true);
        QCOMPARE(caps.value(QStringLiteral("tier")).toString(), QStringLiteral("lite"));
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

    // Edge to edge: the insets the shell hands a Kit app (TESSERA_SAFE_AREA at launch, live
    // updates over D-Bus), overridden by tests and screenshots.
    void safeAreaInsets()
    {
        qreal v[4] = {-1, -1, -1, -1};
        QVERIFY(KitSettings::parseInsets(QStringLiteral("41,0,32,0"), v));
        QCOMPARE(v[0], 41.0);
        QCOMPARE(v[2], 32.0);
        QVERIFY(KitSettings::parseInsets(QStringLiteral(" 44.5, 0 ,34,0 "), v));
        QCOMPARE(v[0], 44.5);
        QVERIFY(!KitSettings::parseInsets(QString(), v));
        QVERIFY(!KitSettings::parseInsets(QStringLiteral("44,0,34"), v));
        QVERIFY(!KitSettings::parseInsets(QStringLiteral("44,0,x,0"), v));
        QVERIFY(!KitSettings::parseInsets(QStringLiteral("-4,0,34,0"), v));

        // A plain window (no shell): nothing on top, the home indicator at the bottom.
        qunsetenv("TESSERA_SAFE_AREA");
        {
            KitSettings s;
            QVERIFY(!s.edgeToEdge());
            QCOMPARE(s.safeArea().value(QStringLiteral("top")).toReal(), 0.0);
            QCOMPARE(s.safeArea().value(QStringLiteral("bottom")).toReal(), 34.0);
            // Live updates only apply to an app the shell runs edge to edge.
            s.applyShellSafeArea(QStringLiteral("44,0,0,0"));
            QVERIFY(!s.edgeToEdge());
            // Override (tests, screenshots).
            QSignalSpy changed(&s, &KitSettings::safeAreaChanged);
            s.setOverride(QStringLiteral("safeArea"), QStringLiteral("44,0,34,0"));
            QVERIFY(s.edgeToEdge());
            QCOMPARE(s.safeArea().value(QStringLiteral("top")).toReal(), 44.0);
            QCOMPARE(changed.count(), 1);
            s.clearOverrides();
            QVERIFY(!s.edgeToEdge());
            QCOMPARE(changed.count(), 2);
        }
        // Started by the shell.
        qputenv("TESSERA_SAFE_AREA", "41,0,32,0");
        {
            KitSettings s;
            QVERIFY(s.edgeToEdge());
            QCOMPARE(s.safeArea().value(QStringLiteral("top")).toReal(), 41.0);
            QCOMPARE(s.safeArea().value(QStringLiteral("bottom")).toReal(), 32.0);
            // The keyboard comes up: the bottom inset goes away, and comes back.
            QSignalSpy changed(&s, &KitSettings::safeAreaChanged);
            s.applyShellSafeArea(QStringLiteral("41,0,0,0"));
            QCOMPARE(changed.count(), 1);
            QCOMPARE(s.safeArea().value(QStringLiteral("bottom")).toReal(), 0.0);
            s.applyShellSafeArea(QStringLiteral("garbage"));
            QCOMPARE(changed.count(), 1);
            s.applyShellSafeArea(QStringLiteral("41,0,32,0"));
            QCOMPARE(changed.count(), 2);
            QCOMPARE(s.safeArea().value(QStringLiteral("bottom")).toReal(), 32.0);
            // Status bar style: remembered; nothing goes on the bus in mock mode.
            QSignalSpy style(&s, &KitSettings::statusBarStyleChanged);
            s.reportStatusBarStyle(QStringLiteral("light"));
            QCOMPARE(s.statusBarStyle(), QStringLiteral("light"));
            s.reportStatusBarStyle(QStringLiteral("light"));
            QCOMPARE(style.count(), 1);
            s.reportStatusBarStyle(QStringLiteral("sideways"));
            QCOMPARE(s.statusBarStyle(), QString());
            QCOMPARE(s.statusBarReports(), 0);
        }
        qunsetenv("TESSERA_SAFE_AREA");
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
        // other sources have their own budget; impacts of different styles are not limited
        // (the same style within 50 ms is: hapticsAreRateLimited)
        QObject a, b;
        h.selection(&a);
        h.selection(&b);
        h.selection(&a);
        QCOMPARE(h.eventCount(), 3);
        h.impact(KitHaptics::Light);
        h.impact(KitHaptics::Medium);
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

    // Foundations spec 3.4: the per-style table, its 11 pt floor and the accessibility steps.
    void textSizeTable()
    {
        QCOMPARE(KitSettings::tableSize(QStringLiteral("caption2"), 0), 11);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("caption1"), 0), 11);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("body"), 3), 17);
        QCOMPARE(KitSettings::tableLeading(QStringLiteral("body"), 3), 22);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("body"), 6), 23);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("body"), 11), 53);
        QCOMPARE(KitSettings::tableLeading(QStringLiteral("body"), 11), 62);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("largeTitle"), 11), 60);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("caption2"), 11), 40);
        QCOMPARE(KitSettings::tableSize(QStringLiteral("nonsense"), 3), 17); // unknown = body
        for (const char *style : {"largeTitle", "title1", "title2", "title3", "headline", "body", "callout",
                                  "subheadline", "footnote", "caption1", "caption2"}) {
            for (int step = 0; step < 12; ++step) {
                QVERIFY(KitSettings::tableSize(QLatin1String(style), step) >= 11);
                QVERIFY(KitSettings::tableLeading(QLatin1String(style), step) >= KitSettings::tableSize(QLatin1String(style), step));
                if (step > 0)
                    QVERIFY(KitSettings::tableSize(QLatin1String(style), step) >= KitSettings::tableSize(QLatin1String(style), step - 1));
            }
        }
    }

    void largerTextUnlocksAccessibilitySteps()
    {
        auto writeJson = [this](int textSize, bool larger) {
            QFile f(m_dir.path() + QStringLiteral("/tessera/settings.json"));
            QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
            f.write(QJsonDocument(QJsonObject{
                {QStringLiteral("display"), QJsonObject{{QStringLiteral("textSize"), textSize}}},
                {QStringLiteral("accessibility"), QJsonObject{{QStringLiteral("largerText"), larger}}}}).toJson());
        };
        writeConf(false);
        writeJson(11, false);
        KitSettings s;
        QCOMPARE(s.textStep(), 6); // clamped without "Larger accessibility sizes"
        QCOMPARE(s.styleSize(QStringLiteral("body")), 23);
        writeJson(11, true);
        s.reload();
        QCOMPARE(s.textStep(), 11);
        QVERIFY(s.largerText());
        QCOMPARE(s.styleSize(QStringLiteral("body")), 53);
        QCOMPARE(s.styleLeading(QStringLiteral("body")), 62);
        QCOMPARE(s.styleSize(QStringLiteral("largeTitle")), 60);
        QCOMPARE(s.textScale(), 53 / 17.0);
        writeJson(0, false);
        s.reload();
        QCOMPARE(s.textStep(), 0);
        QCOMPARE(s.styleSize(QStringLiteral("caption2")), 11);
        QFile::remove(m_dir.path() + QStringLiteral("/tessera/settings.json"));
    }

    void readsAccessibilityDisplayOptions()
    {
        QFile f(m_dir.path() + QStringLiteral("/tessera/settings.json"));
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(QJsonDocument(QJsonObject{{QStringLiteral("accessibility"),
                                           QJsonObject{{QStringLiteral("reduceTransparency"), true},
                                                       {QStringLiteral("increaseContrast"), true},
                                                       {QStringLiteral("buttonShapes"), true},
                                                       {QStringLiteral("onOffLabels"), true},
                                                       {QStringLiteral("differentiateWithoutColor"), true}}}})
                    .toJson());
        f.close();
        writeConf(false);
        KitSettings s;
        QVERIFY(s.reduceTransparency());
        QVERIFY(s.increaseContrast());
        QVERIFY(s.buttonShapes());
        QVERIFY(s.onOffLabels());
        QVERIFY(s.differentiateWithoutColor());
        // Test overrides beat the file and go away again.
        QSignalSpy a11y(&s, &KitSettings::accessibilityChanged);
        s.setOverride(QStringLiteral("accessibility.reduceTransparency"), false);
        QVERIFY(!s.reduceTransparency());
        QCOMPARE(a11y.count(), 1);
        s.clearOverrides();
        QVERIFY(s.reduceTransparency());
        QFile::remove(f.fileName());
        s.reload();
        QVERIFY(!s.reduceTransparency());
        QVERIFY(!s.increaseContrast());
    }

    void blurQualityDefaultsToEfficient()
    {
        QFile f(m_dir.path() + QStringLiteral("/tessera/settings.json"));
        QFile::remove(f.fileName());
        writeConf(false);
        KitSettings s;
        QCOMPARE(s.blurQuality(), QStringLiteral("efficient"));
        QSignalSpy spy(&s, &KitSettings::blurQualityChanged);
        s.setOverride(QStringLiteral("display.blurQuality"), QStringLiteral("full"));
        QCOMPARE(s.blurQuality(), QStringLiteral("full"));
        QCOMPARE(spy.count(), 1);
        s.setOverride(QStringLiteral("display.blurQuality"), QStringLiteral("nonsense"));
        QCOMPARE(s.blurQuality(), QStringLiteral("efficient"));
        s.clearOverrides();

        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(QJsonDocument(QJsonObject{{QStringLiteral("display"),
                                           QJsonObject{{QStringLiteral("blurQuality"), QStringLiteral("full")}}}}).toJson());
        f.close();
        s.reload();
        QCOMPARE(s.blurQuality(), QStringLiteral("full"));
        QFile::remove(f.fileName());
        s.reload();
        QCOMPARE(s.blurQuality(), QStringLiteral("efficient"));
    }

    void environmentSettingsForScreenshots()
    {
        writeConf(false);
        qputenv("TESSERA_KIT_SETTINGS", R"({"display":{"textSize":9},"accessibility":{"largerText":true,"boldText":true}})");
        KitSettings s;
        qunsetenv("TESSERA_KIT_SETTINGS");
        QCOMPARE(s.textStep(), 9);
        QVERIFY(s.boldText());
    }

    void instantAnimationsMakeSpringsJump()
    {
        KitSettings s;
        s.setInstantAnimations(true);
        KitSpring sp;
        sp.snapTo(0);
        sp.animateTo(100, 0);
        QCOMPARE(sp.value(), 100.0);
        QVERIFY(!sp.running());
        s.setInstantAnimations(false);
        sp.animateTo(0, 0);
        QVERIFY(sp.running());
    }

    // Motion spec 2.4: a finger that rests before lifting hands over no velocity.
    void springReleaseVelocityRestRule()
    {
        KitSpring sp;
        sp.setPreset(QVariantMap{{QStringLiteral("response"), 0.4}, {QStringLiteral("dampingFraction"), 1.0}});
        for (int i = 0; i <= 5; ++i) {
            sp.snapTo(i * 10);
            QTest::qWait(10);
        }
        QVERIFY(sp.releaseVelocity() > 300); // ~1000 units/s while moving
        QTest::qWait(120);
        QCOMPARE(sp.releaseVelocity(), 0.0);
        sp.animateTo(0);
        QCOMPARE(sp.velocity(), 0.0);
        // A moving finger does fling.
        for (int i = 0; i <= 5; ++i) {
            sp.snapTo(i * 10);
            QTest::qWait(10);
        }
        sp.animateTo(100);
        QVERIFY(sp.velocity() > 300);
    }

    void hapticsAreRateLimited()
    {
        KitHaptics h;
        for (int i = 0; i < 10; ++i) {
            h.selection();
            QTest::qWait(5);
        }
        QVERIFY2(h.eventCount() >= 1 && h.eventCount() <= 2, qPrintable(QString::number(h.eventCount())));
        h.reset();
        h.impact(KitHaptics::Light);
        h.impact(KitHaptics::Light); // same style within 50 ms: dropped
        h.impact(KitHaptics::Medium);
        QCOMPARE(h.eventCount(), 2);
        h.notification(KitHaptics::Error); // never dropped
        h.notification(KitHaptics::Error);
        QCOMPARE(h.eventCount(), 4);
        h.reset();
        h.trigger(QStringLiteral("long-press"));
        QCOMPARE(h.lastEvent(), QStringLiteral("impact-medium"));
    }
};

QTEST_MAIN(TestKitSettings)
#include "tst_kitsettings.moc"
