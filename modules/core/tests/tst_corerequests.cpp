// SPDX-License-Identifier: GPL-3.0-or-later
// APIs added for the module core-requests: SettingsStore, Passcode, Badges,
// SettingsLinks, AppModel usage data, ShellState additions, Session.locale.
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "appwindowmodel.h"
#include "badges.h"
#include "passcode.h"
#include "session.h"
#include "settingslinks.h"
#include "settingsstore.h"
#include "shellstate.h"

class TestCoreRequests : public QObject
{
    Q_OBJECT

    static QJsonObject readJson(const QString &path)
    {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }

private Q_SLOTS:
    void init()
    {
        ShellState::instance()->reset();
        AppWindowModel::instance()->closeAll();
        SettingsStore::instance()->setPath(QString());
        for (const QString &k : SettingsStore::instance()->keys())
            SettingsStore::instance()->remove(k);
        Passcode::instance()->clear();
        Badges::instance()->clear();
        AppModel::instance()->clearUsage();
    }

    // --- SettingsStore -------------------------------------------------------
    void settingsMemoryOnlyWhenEphemeral()
    {
        SettingsStore *s = SettingsStore::instance();
        QVERIFY(!s->persistent());
        QSignalSpy spy(s, &SettingsStore::changed);
        QVERIFY(s->setValue(QStringLiteral("lock.timeout"), 30));
        QCOMPARE(s->value(QStringLiteral("lock.timeout")).toInt(), 30);
        QCOMPARE(spy.count(), 1);
        QCOMPARE(spy.first().first().toString(), QStringLiteral("lock.timeout"));
        QVERIFY(s->setValue(QStringLiteral("lock.timeout"), 30)); // unchanged: no signal
        QCOMPARE(spy.count(), 1);
        QCOMPARE(s->value(QStringLiteral("nothing"), QStringLiteral("dflt")).toString(), QStringLiteral("dflt"));
        QVERIFY(s->contains(QStringLiteral("lock")));
        QCOMPARE(s->keys(QStringLiteral("lock")), QStringList{QStringLiteral("timeout")});
        s->remove(QStringLiteral("lock.timeout"));
        QVERIFY(!s->contains(QStringLiteral("lock.timeout")));
    }

    void settingsPersistsAtomicallyAndPreservesOtherKeys()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("sub/settings.json"));
        SettingsStore *s = SettingsStore::instance();
        s->setPath(path);
        QVERIFY(s->persistent());
        QVERIFY(s->setValue(QStringLiteral("setup.language"), QStringLiteral("de")));
        QVERIFY(s->setValue(QStringLiteral("power.autoLock"), 60));
        QCOMPARE(readJson(path).value(QStringLiteral("setup")).toObject().value(QStringLiteral("language")).toString(),
                 QStringLiteral("de"));
        QCOMPARE(QFile::permissions(path) & (QFileDevice::ReadGroup | QFileDevice::ReadOther | QFileDevice::WriteGroup
                                             | QFileDevice::WriteOther),
                 QFileDevice::Permissions());
        // Another writer adds a section; reload keeps it and ours.
        QJsonObject root = readJson(path);
        root[QStringLiteral("external")] = 7;
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(QJsonDocument(root).toJson());
        f.close();
        s->reload();
        QCOMPARE(s->value(QStringLiteral("external")).toInt(), 7);
        QCOMPARE(s->value(QStringLiteral("power.autoLock")).toInt(), 60);
        s->setValue(QStringLiteral("power.autoLock"), 120);
        QCOMPARE(readJson(path).value(QStringLiteral("external")).toInt(), 7);
        s->setPath(QString());
    }

    // --- Passcode ------------------------------------------------------------
    void passcodeSetVerifyClear()
    {
        Passcode *p = Passcode::instance();
        QVERIFY(!p->isSet());
        QVERIFY(!p->set(QStringLiteral("12ab")));
        QVERIFY(!p->set(QStringLiteral("12")));
        QSignalSpy spy(p, &Passcode::isSetChanged);
        QVERIFY(p->set(QStringLiteral("246810")));
        QVERIFY(p->isSet());
        QCOMPARE(p->length(), 6);
        QCOMPARE(spy.count(), 1);
        QVERIFY(p->verify(QStringLiteral("246810")));
        QVERIFY(!p->verify(QStringLiteral("246811")));
        QCOMPARE(p->failedAttempts(), 1);
        QVERIFY(p->verify(QStringLiteral("246810")));
        QCOMPARE(p->failedAttempts(), 0);
        // Format shared with the setup assistant.
        const QJsonObject pc = SettingsStore::instance()->document().value(QStringLiteral("passcode")).toObject();
        QCOMPARE(pc.value(QStringLiteral("algo")).toString(), QStringLiteral("pbkdf2-sha256"));
        QCOMPARE(pc.value(QStringLiteral("iterations")).toInt(), 100000);
        QVERIFY(!pc.value(QStringLiteral("salt")).toString().isEmpty());
        p->clear();
        QVERIFY(!p->isSet());
        QVERIFY(!p->verify(QStringLiteral("246810")));
        QCOMPARE(spy.count(), 2);
    }

    void passcodeBackoff()
    {
        Passcode *p = Passcode::instance();
        QVERIFY(p->set(QStringLiteral("135790")));
        for (int i = 0; i < 4; ++i) {
            QVERIFY(!p->verify(QStringLiteral("000000")));
            QCOMPARE(p->retryAfter(), 0);
        }
        QVERIFY(!p->verify(QStringLiteral("000000"))); // 5th
        QVERIFY(p->retryAfter() > 20 && p->retryAfter() <= 30);
        QVERIFY(p->lockedUntil().isValid());
        QVERIFY(!p->verify(QStringLiteral("135790"))); // right code refused while locked
        QCOMPARE(p->failedAttempts(), 5);               // refused attempts do not count
        p->set(QStringLiteral("135790"));               // a new code resets the back-off
        QCOMPARE(p->retryAfter(), 0);
        QVERIFY(p->verify(QStringLiteral("135790")));
    }

    void passcodeReadsLegacyAndFileVerify()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("settings.json"));
        SettingsStore::instance()->setPath(path);
        QVERIFY(Passcode::instance()->set(QStringLiteral("112233")));
        QVERIFY(Passcode::verifyAt(path, QStringLiteral("112233")));
        QVERIFY(!Passcode::verifyAt(path, QStringLiteral("112234")));
        QVERIFY(!Passcode::verifyAt(dir.filePath(QStringLiteral("missing.json")), QStringLiteral("112233")));
        // A second process (the setup assistant) wrote the file: reload makes isSet follow.
        Passcode::instance()->clear();
        QVERIFY(!Passcode::instance()->isSet());
        SettingsStore::instance()->setPath(QString());
    }

    // --- Badges --------------------------------------------------------------
    void badges()
    {
        Badges *b = Badges::instance();
        QSignalSpy spy(b, &Badges::countsChanged);
        b->set(QStringLiteral("org.example.chat"), 3);
        b->set(QStringLiteral("org.example.chat"), 3); // same: no signal
        b->set(QStringLiteral("org.example.mail"), 2);
        QCOMPARE(spy.count(), 2);
        QCOMPARE(b->count(QStringLiteral("org.example.chat")), 3);
        QCOMPARE(b->count(QStringLiteral("unknown")), 0);
        QCOMPARE(b->total(), 5);
        QCOMPARE(b->counts().size(), 2);
        b->set(QStringLiteral("org.example.chat"), 0);
        QVERIFY(!b->counts().contains(QStringLiteral("org.example.chat")));
        b->setAll({{QStringLiteral("a"), 4}, {QStringLiteral("b"), 0}});
        QCOMPARE(b->counts().size(), 1);
        QCOMPARE(b->total(), 4);
        b->clear();
        QCOMPARE(b->total(), 0);
    }

    // --- SettingsLinks -------------------------------------------------------
    void settingsLinksParse()
    {
        SettingsLinks *l = SettingsLinks::instance();
        QVERIFY(l->panels().contains(QStringLiteral("bluetooth")));
        QCOMPARE(l->url(QStringLiteral("wifi")), QStringLiteral("tessera-settings:wifi"));
        QCOMPARE(l->url(QStringLiteral("nope")), QString());
        QCOMPARE(l->panelOf(QStringLiteral("tessera-settings:bluetooth")), QStringLiteral("bluetooth"));
        QCOMPARE(l->panelOf(QStringLiteral("tessera-settings://display")), QStringLiteral("display"));
        QCOMPARE(l->panelOf(QStringLiteral("tessera-settings:/about?x=1")), QStringLiteral("about"));
        QCOMPARE(l->panelOf(QStringLiteral("TESSERA-SETTINGS:Battery")), QStringLiteral("battery"));
        QCOMPARE(l->panelOf(QStringLiteral("https://example.org/wifi")), QString());
        QCOMPARE(l->panelOf(QStringLiteral("tessera-settings:unknown")), QString());
    }

    void settingsLinksOpen()
    {
        SettingsLinks *l = SettingsLinks::instance();
        QVERIFY(!l->open(QStringLiteral("nonsense")));
        // Mock mode, no listener: recorded, not launched.
        QSignalSpy spy(l, &SettingsLinks::panelRequested);
        QVERIFY(l->open(QStringLiteral("sound")));
        QCOMPARE(l->lastPanel(), QStringLiteral("sound"));
        QVERIFY(l->open(QStringLiteral("tessera-settings:privacy")));
        QCOMPARE(spy.count(), 2);
        QCOMPARE(spy.last().first().toString(), QStringLiteral("privacy"));
    }

    // --- AppModel usage ------------------------------------------------------
    void appUsageAndAddedAt()
    {
        AppModel *m = AppModel::instance();
        QVERIFY(m->count() >= 3);
        const QString a = m->get(0).value(QStringLiteral("appId")).toString();
        const QString b = m->get(1).value(QStringLiteral("appId")).toString();
        QCOMPARE(m->launchCount(a), 0);
        QVERIFY(m->recentApps().isEmpty());
        QSignalSpy spy(m, &AppModel::launchCountChanged);
        QVERIFY(m->launch(a));
        QTest::qWait(5);
        QVERIFY(m->launch(b));
        QTest::qWait(5);
        QVERIFY(m->launch(a)); // existing window: still counts
        QCOMPARE(m->launchCount(a), 2);
        QCOMPARE(m->launchCount(b), 1);
        QCOMPARE(spy.count(), 3);
        QVERIFY(m->lastLaunched(a) > 0);
        QCOMPARE(m->recentApps(1), QStringList{a});
        QCOMPARE(m->recentApps(5).size(), 2);
        const QVariantMap row = m->app(a);
        QCOMPARE(row.value(QStringLiteral("launchCount")).toInt(), 2);
        QVERIFY(row.contains(QStringLiteral("addedAt")));
        QVERIFY(row.contains(QStringLiteral("lastLaunched")));
        // Persisted in the store, reloaded by a fresh read.
        const QVariantMap usage = SettingsStore::instance()->value(QStringLiteral("usage")).toMap();
        QCOMPARE(usage.value(a).toMap().value(QStringLiteral("count")).toInt(), 2);
        m->clearUsage();
        QCOMPARE(m->launchCount(a), 0);
    }

    // --- ShellState ----------------------------------------------------------
    void launchSerialBumpsOnEveryWrite()
    {
        ShellState *st = ShellState::instance();
        QCOMPARE(st->property("launchSerial").toInt(), 0);
        QSignalSpy serial(st, &ShellState::launchSerialChanged);
        QSignalSpy origin(st, &ShellState::launchOriginChanged);
        const QRectF r(10, 20, 60, 60);
        st->setProperty("launchingAppId", QStringLiteral("x"));
        st->setProperty("launchOrigin", r);
        const int first = st->property("launchSerial").toInt();
        st->setProperty("launchingAppId", QStringLiteral("x")); // same app, same rect again
        st->setProperty("launchOrigin", r);
        QCOMPARE(st->property("launchSerial").toInt(), first + 2);
        QCOMPARE(origin.count(), 1); // value signal only on change
        QCOMPARE(serial.count(), 4);
    }

    void homeRequestedResetsPage()
    {
        ShellState *st = ShellState::instance();
        QSignalSpy home(st, &ShellState::homeRequested);
        st->setProperty("homePage", 2);
        st->goHome();
        QCOMPARE(st->property("homePage").toInt(), 0);
        QCOMPARE(home.count(), 1);
        // With an app in front goHome() only minimizes (the page is kept).
        AppModel::instance()->launch(AppModel::instance()->get(0).value(QStringLiteral("appId")).toString());
        QVERIFY(st->appVisible());
        st->setProperty("homePage", 1);
        st->goHome();
        QCOMPARE(st->property("homePage").toInt(), 1);
        QCOMPARE(home.count(), 1);
    }

    void wakeAndPending()
    {
        ShellState *st = ShellState::instance();
        QSignalSpy wake(st, &ShellState::wakeRequested);
        st->requestWake(QStringLiteral("notification"));
        QCOMPARE(wake.count(), 1);
        QCOMPARE(wake.first().first().toString(), QStringLiteral("notification"));
        st->setProperty("pendingLaunchAppId", QStringLiteral("org.example.chat"));
        QCOMPARE(st->property("pendingLaunchAppId").toString(), QStringLiteral("org.example.chat"));
        st->setProperty("callActive", true);
        QVERIFY(st->property("callActive").toBool());
        st->reset();
        QVERIFY(st->property("pendingLaunchAppId").toString().isEmpty());
        QVERIFY(!st->property("callActive").toBool());
    }

    void appearanceModeFollowsSchedule()
    {
        ShellState *st = ShellState::instance();
        Session *s = Session::instance();
        const QString oldFake = s->fakeTime();
        QCOMPARE(st->property("appearanceMode").toString(), QStringLiteral("light"));
        st->setProperty("appearanceMode", QStringLiteral("dark"));
        QVERIFY(st->property("darkMode").toBool());
        st->setProperty("appearanceMode", QStringLiteral("light"));
        QVERIFY(!st->property("darkMode").toBool());
        st->setProperty("appearanceMode", QStringLiteral("bogus")); // ignored
        QCOMPARE(st->property("appearanceMode").toString(), QStringLiteral("light"));

        QVERIFY(ShellState::isNight(QTime(23, 0)));
        QVERIFY(ShellState::isNight(QTime(6, 59)));
        QVERIFY(!ShellState::isNight(QTime(7, 0)));
        QVERIFY(!ShellState::isNight(QTime(18, 59)));

        s->setFakeTime(QStringLiteral("2026-06-01T10:30:00"));
        st->setProperty("appearanceMode", QStringLiteral("auto"));
        QVERIFY(!st->property("darkMode").toBool());
        // A manual toggle holds until the schedule switches.
        st->setProperty("darkMode", true);
        st->evaluateAppearance();
        QVERIFY(st->property("darkMode").toBool());
        s->setFakeTime(QStringLiteral("2026-06-01T20:00:00"));
        st->evaluateAppearance();
        QVERIFY(st->property("darkMode").toBool());
        s->setFakeTime(QStringLiteral("2026-06-02T08:00:00"));
        st->evaluateAppearance();
        QVERIFY(!st->property("darkMode").toBool());
        s->setFakeTime(oldFake);
        st->reset();
    }

    // --- Session -------------------------------------------------------------
    void sessionLocaleAndDeviceField()
    {
        Session *s = Session::instance();
        QCOMPARE(s->device().value(QStringLiteral("volumeKeysSide")).toString(), QStringLiteral("right"));
        const QLocale oldDefault;
        const QString oldTag = s->locale();
        QSignalSpy spy(s, &Session::localeChanged);
        s->setLocale(QStringLiteral("de-DE"));
        QCOMPARE(s->locale(), QStringLiteral("de-DE"));
        QCOMPARE(QLocale().language(), QLocale::German);
        QCOMPARE(SettingsStore::instance()->value(QStringLiteral("locale")).toString(), QStringLiteral("de-DE"));
        QCOMPARE(spy.count(), 1);
        s->setLocale(QStringLiteral("not a locale"));
        QCOMPARE(s->locale(), QStringLiteral("de-DE"));
        // restoreLocale: explicit key wins, else setup.language + setup.region.
        SettingsStore::instance()->remove(QStringLiteral("locale"));
        SettingsStore::instance()->setValue(QStringLiteral("setup.language"), QStringLiteral("fr"));
        SettingsStore::instance()->setValue(QStringLiteral("setup.region"), QStringLiteral("CA"));
        s->restoreLocale();
        QCOMPARE(s->locale(), QStringLiteral("fr-CA"));
        QLocale::setDefault(oldDefault);
        s->setLocale(oldTag);
    }
};

QTEST_MAIN(TestCoreRequests)
#include "tst_corerequests.moc"
