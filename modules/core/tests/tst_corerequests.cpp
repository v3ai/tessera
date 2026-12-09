// SPDX-License-Identifier: GPL-3.0-or-later
// APIs added for the module core-requests: SettingsStore, Passcode, Badges,
// SettingsLinks, AppModel usage data, ShellState additions, Session.locale.
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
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
#include "livesettings.h"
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

    static void writeJson(const QString &path, const QJsonObject &o)
    {
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(QJsonDocument(o).toJson());
    }

    static QJsonObject legacyRecord(const QString &code, int iterations)
    {
        const QByteArray salt = QByteArray::fromHex("0102030405060708090a0b0c0d0e0f10");
        QByteArray h = salt + code.toUtf8();
        for (int i = 0; i < iterations; ++i)
            h = QCryptographicHash::hash(h + salt, QCryptographicHash::Sha256);
        return QJsonObject{{"algo", "sha256-iter"},
                           {"iterations", iterations},
                           {"salt", QString::fromLatin1(salt.toHex())},
                           {"hash", QString::fromLatin1(h.toHex())},
                           {"length", int(code.size())}};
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

        // A legacy sha256-iter record (written by an old setup assistant) verifies.
        const QString legacyPath = dir.filePath(QStringLiteral("legacy.json"));
        writeJson(legacyPath, QJsonObject{{"passcode", legacyRecord(QStringLiteral("482915"), 50)}});
        QVERIFY(Passcode::verifyAt(legacyPath, QStringLiteral("482915")));
        QVERIFY(!Passcode::verifyAt(legacyPath, QStringLiteral("482916")));
        SettingsStore::instance()->setPath(legacyPath);
        QVERIFY(Passcode::instance()->isSet());
        QVERIFY(Passcode::instance()->verify(QStringLiteral("482915")));
        SettingsStore::instance()->setPath(QString());
    }

    void passcodeFollowsExternalWriter()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("settings.json"));
        SettingsStore::instance()->setPath(path);
        Passcode *p = Passcode::instance();
        QVERIFY(!p->isSet());
        QSignalSpy isSet(p, &Passcode::isSetChanged);
        QSignalSpy len(p, &Passcode::lengthChanged);
        // The setup assistant writes the file behind our back (explicit reload).
        writeJson(path, QJsonObject{{"passcode", legacyRecord(QStringLiteral("123456"), 10)}});
        SettingsStore::instance()->reload();
        QVERIFY(p->isSet());
        QCOMPARE(isSet.count(), 1);
        // And once more, picked up by the file watcher alone.
        writeJson(path, QJsonObject{});
        // File-watcher round trips: generous under a loaded parallel ctest run (inotify instances
        // are a per-user limit shared with every other process).
        QTRY_VERIFY_WITH_TIMEOUT(!p->isSet(), 15000);
        QCOMPARE(isSet.count(), 2);
        writeJson(path, QJsonObject{{"passcode", legacyRecord(QStringLiteral("12345678"), 10)}});
        QTRY_VERIFY_WITH_TIMEOUT(p->isSet(), 15000);
        QCOMPARE(p->length(), 8);
        QVERIFY(len.count() >= 1);
        SettingsStore::instance()->setPath(QString());
    }

    void passcodeLengthAndRetryNotify()
    {
        Passcode *p = Passcode::instance();
        QSignalSpy len(p, &Passcode::lengthChanged);
        QVERIFY(p->set(QStringLiteral("1234")));
        QCOMPARE(p->length(), 4);
        QVERIFY(p->set(QStringLiteral("12345678"))); // already set, different length
        QCOMPARE(p->length(), 8);
        QVERIFY(len.count() >= 2);
        QSignalSpy retry(p, &Passcode::retryAfterChanged);
        for (int i = 0; i < 5; ++i)
            p->verify(QStringLiteral("00000000"));
        QVERIFY(p->retryAfter() > 0);
        QVERIFY(retry.count() >= 1);
        const int before = retry.count();
        QTRY_VERIFY_WITH_TIMEOUT(retry.count() > before, 2500); // ticks while locked
        QVERIFY(p->lockedUntil().isValid());
        p->clear();
        QCOMPARE(p->retryAfter(), 0);
    }

    void passcodeVerifyAsync()
    {
        Passcode *p = Passcode::instance();
        QVERIFY(p->set(QStringLiteral("246810")));
        QSignalSpy done(p, &Passcode::verified);
        p->verifyAsync(QStringLiteral("246810"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, 5000);
        QVERIFY(done.last().first().toBool());
        p->verifyAsync(QStringLiteral("000000"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 2, 5000);
        QVERIFY(!done.last().first().toBool());
        QCOMPARE(p->failedAttempts(), 1);
    }

    // --- SettingsStore with other writers -----------------------------------
    void settingsKeepsOtherWritersSections()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("settings.json"));
        SettingsStore *s = SettingsStore::instance();
        s->setPath(path);
        QVERIFY(s->setValue(QStringLiteral("locale"), QStringLiteral("fr")));
        // SetupStore-style read-merge-write of its own sections.
        QJsonObject doc = readJson(path);
        doc[QStringLiteral("passcode")] = legacyRecord(QStringLiteral("123456"), 10);
        doc[QStringLiteral("setup")] = QJsonObject{{"complete", true}};
        writeJson(path, doc);
        // Our next write must not drop them, even before the watcher has fired.
        QVERIFY(s->setValue(QStringLiteral("usage"), QVariantMap{{"a", 1}}));
        const QJsonObject after = readJson(path);
        QVERIFY(after.contains(QStringLiteral("passcode")));
        QVERIFY(after.value(QStringLiteral("setup")).toObject().value(QStringLiteral("complete")).toBool());
        QCOMPARE(after.value(QStringLiteral("locale")).toString(), QStringLiteral("fr"));
        QVERIFY(after.contains(QStringLiteral("usage")));
        QVERIFY(Passcode::verifyAt(path, QStringLiteral("123456")));
        QVERIFY(Passcode::instance()->isSet());
        s->setPath(QString());
    }

    void settingsCorruptFileIsNotOverwritten()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("settings.json"));
        const QByteArray bad = "{\"passcode\":{\"hash\":\"ab\"}, oops";
        {
            QFile f(path);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(bad);
        }
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("does not parse")));
        SettingsStore *s = SettingsStore::instance();
        s->setPath(path); // warns once; later failed saves stay quiet
        s->setValue(QStringLiteral("usage.x"), 1);
        QCOMPARE(s->value(QStringLiteral("usage.x")).toInt(), 1); // memory-only
        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), bad);
        f.close();
        // Once the file is fixed, the next write lands and keeps the fixed content.
        writeJson(path, QJsonObject{{"setup", QJsonObject{{"complete", true}}}});
        QVERIFY(s->setValue(QStringLiteral("usage.y"), 2));
        const QJsonObject after = readJson(path);
        QVERIFY(after.contains(QStringLiteral("setup")));
        QCOMPARE(after.value(QStringLiteral("usage")).toObject().value(QStringLiteral("y")).toInt(), 2);
        QCOMPARE(after.value(QStringLiteral("usage")).toObject().value(QStringLiteral("x")).toInt(), 1);
        s->setPath(QString());
    }

    void settingsRevisionAndPathApi()
    {
        SettingsStore *s = SettingsStore::instance();
        QSignalSpy rev(s, &SettingsStore::revisionChanged);
        const int r0 = s->revision();
        s->setValue(QStringLiteral("a.b"), 1);
        QCOMPARE(s->revision(), r0 + 1);
        QCOMPARE(rev.count(), 1);
        // Dots inside a segment stay literal with the path-list API.
        QVERIFY(s->setValueAt({QStringLiteral("usage"), QStringLiteral("org.example.app")}, 3));
        QCOMPARE(s->valueAt({QStringLiteral("usage"), QStringLiteral("org.example.app")}).toInt(), 3);
        QCOMPARE(s->keys(QStringLiteral("usage")), QStringList{QStringLiteral("org.example.app")});
        s->remove(QStringLiteral("usage"));
    }

    void settingsDeferredWriteFlushes()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("settings.json"));
        SettingsStore *s = SettingsStore::instance();
        s->setPath(path);
        s->setValue(QStringLiteral("usage"), QVariantMap{{"a", 1}}, true);
        QCOMPARE(s->value(QStringLiteral("usage.a")).toInt(), 1);
        QVERIFY(!readJson(path).contains(QStringLiteral("usage"))); // not on disk yet
        s->flush();
        QVERIFY(readJson(path).contains(QStringLiteral("usage")));
        s->setPath(QString());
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

    void settingsLinksObservingLastPanelDoesNotChangeRouting()
    {
        SettingsLinks *l = SettingsLinks::instance();
        // A QML binding / Connections on lastPanel (its own signal now) is not a handler.
        QSignalSpy last(l, &SettingsLinks::lastPanelChanged);
        QVERIFY(l->open(QStringLiteral("wifi")));
        QVERIFY(l->open(QStringLiteral("battery")));
        QCOMPARE(last.count(), 2);
        QVERIFY(l->available()); // mock list: recorded only
        l->registerHandler();
        QVERIFY(l->open(QStringLiteral("about")));
        l->unregisterHandler();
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
    void launchSerialBumpsOncePerLaunch()
    {
        ShellState *st = ShellState::instance();
        QCOMPARE(st->property("launchSerial").toInt(), 0);
        QSignalSpy serial(st, &ShellState::launchSerialChanged);
        QSignalSpy origin(st, &ShellState::launchOriginChanged);
        const QRectF r(10, 20, 60, 60);
        // Origin first, then id (what every launcher does): one bump, state consistent at emission.
        QString idAtEmit;
        QRectF originAtEmit;
        connect(st, &ShellState::launchSerialChanged, this, [&] {
            idAtEmit = st->property("launchingAppId").toString();
            originAtEmit = st->property("launchOrigin").toRectF();
        });
        st->setProperty("launchOrigin", r);
        st->setProperty("launchingAppId", QStringLiteral("x"));
        QCOMPARE(st->property("launchSerial").toInt(), 1);
        QCOMPARE(idAtEmit, QStringLiteral("x"));
        QCOMPARE(originAtEmit, r);
        // Same app, same rect again via the atomic entry point: still exactly one bump.
        st->beginLaunch(QStringLiteral("x"), r);
        QCOMPARE(st->property("launchSerial").toInt(), 2);
        // Clearing does not bump.
        st->setProperty("launchingAppId", QString());
        QCOMPARE(st->property("launchSerial").toInt(), 2);
        QCOMPARE(origin.count(), 1); // value signal only on change
        QCOMPARE(serial.count(), 2);
        st->disconnect(this);
    }

    void goHomeDismissesBeforeResettingPage()
    {
        ShellState *st = ShellState::instance();
        st->setProperty("homePage", 2);
        st->setProperty("folderOpen", true);
        st->goHome();
        QVERIFY(!st->property("folderOpen").toBool());
        QCOMPARE(st->property("homePage").toInt(), 2);
        st->setProperty("switcherOpen", true);
        st->goHome();
        QCOMPARE(st->property("homePage").toInt(), 2);
        st->setProperty("editMode", true);
        st->goHome();
        QCOMPARE(st->property("homePage").toInt(), 2);
        st->goHome();
        QCOMPARE(st->property("homePage").toInt(), 0);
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

    // overlays C-2: home press while already home (H-1).
    void homePressedWhileHomeOnlyWhenNothingOpen()
    {
        ShellState *st = ShellState::instance();
        QSignalSpy pressed(st, &ShellState::homePressedWhileHome);
        st->setProperty("ccOpen", true);
        st->goHome();
        QCOMPARE(pressed.count(), 0);
        st->setProperty("powerMenuOpen", true);
        st->goHome();
        QCOMPARE(pressed.count(), 0);
        QVERIFY(!st->property("powerMenuOpen").toBool());
        st->goHome();
        QCOMPARE(pressed.count(), 1);
        st->goHome();
        QCOMPARE(pressed.count(), 2);
    }

    // lockscreen CORE-2, homescreen CORE-4: continuous positions, defaults and reset.
    void coverSheetAndHomePosition()
    {
        ShellState *st = ShellState::instance();
        QCOMPARE(st->property("ncShown").toReal(), 0.0);
        QCOMPARE(st->property("homePosition").toReal(), 0.0);
        QSignalSpy nc(st, SIGNAL(ncShownChanged()));
        QSignalSpy hp(st, SIGNAL(homePositionChanged()));
        st->setProperty("ncShown", 0.4);
        st->setProperty("homePosition", -0.25);
        QCOMPARE(st->property("ncShown").toReal(), 0.4);
        QCOMPARE(st->property("homePosition").toReal(), -0.25);
        QCOMPARE(nc.count(), 1);
        QCOMPARE(hp.count(), 1);
        QVERIFY(st->apply({{QStringLiteral("homePosition"), 3.5}, {QStringLiteral("ncShown"), 1.0}}).isEmpty());
        QCOMPARE(st->property("homePosition").toReal(), 3.5);
        st->reset();
        QCOMPARE(st->property("ncShown").toReal(), 0.0);
        QCOMPARE(st->property("homePosition").toReal(), 0.0);
        // The App Library's share of the screen: -1 until a home screen reports it.
        QCOMPARE(st->property("appLibraryShown").toReal(), -1.0);
        QSignalSpy lib(st, SIGNAL(appLibraryShownChanged()));
        st->setProperty("appLibraryShown", 0.5);
        QCOMPARE(st->property("appLibraryShown").toReal(), 0.5);
        QCOMPARE(lib.count(), 1);
        st->setProperty("appLibraryShown", 0.5);
        QCOMPARE(lib.count(), 1);
        st->reset();
        QCOMPARE(st->property("appLibraryShown").toReal(), -1.0);
        // Lock-screen notification preferences: defaults.
        LiveSettings *ls = LiveSettings::instance();
        QVERIFY(QStringList({QStringLiteral("always"), QStringLiteral("whenUnlocked"), QStringLiteral("never")})
                    .contains(ls->notificationPreviewsMode()));
        QCOMPARE(ls->notificationLockDisplay(), QStringLiteral("stack"));
        QCOMPARE(ls->lockAccessories(), QStringList({QStringLiteral("flashlight"), QStringLiteral("camera")}));
        // overlays C-2: the volume rocker position for the HUD.
        QCOMPARE(Session::instance()->device().value(QStringLiteral("volumeKeysCenterY")).toInt(), 235);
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

    // Keep this the LAST test: setApplicationDirs() leaves AppModel in real (non-mock) mode.
    void zzSettingsLinksHandlerResolution()
    {
        QTemporaryDir apps;
        QDir(apps.path()).mkpath(QStringLiteral("."));
        AppModel *m = AppModel::instance();
        SettingsLinks *l = SettingsLinks::instance();
        m->setApplicationDirs({apps.path()});
        QSignalSpy requested(l, &SettingsLinks::panelRequested);
        // No handler anywhere: open() fails (the request is still observable).
        QVERIFY(!l->available());
        QVERIFY(!l->open(QStringLiteral("wifi")));
        QCOMPARE(requested.count(), 1);
        // In-process handler.
        l->registerHandler();
        QVERIFY(l->available());
        QVERIFY(l->open(QStringLiteral("wifi")));
        l->unregisterHandler();
        QVERIFY(!l->available());
        // A desktop entry that claims the scheme: launched through AppModel with the URL.
        const QString marker = apps.filePath(QStringLiteral("arg.txt"));
        QFile d(apps.filePath(QStringLiteral("org.example.settings.desktop")));
        QVERIFY(d.open(QIODevice::WriteOnly));
        const QString script = apps.filePath(QStringLiteral("rec.sh"));
        QFile sh(script);
        QVERIFY(sh.open(QIODevice::WriteOnly));
        sh.write(QStringLiteral("echo \"$1\" > %1\n").arg(marker).toUtf8());
        sh.close();
        d.write(QStringLiteral("[Desktop Entry]\nType=Application\nName=Prefs\n"
                               "MimeType=x-scheme-handler/tessera-settings;\n"
                               "Exec=/bin/sh %1 %u\n").arg(script).toUtf8());
        d.close();
        m->reload();
        QCOMPARE(m->handlerFor(QStringLiteral("x-scheme-handler/tessera-settings")),
                 QStringLiteral("org.example.settings"));
        QVERIFY(l->available());
        QSignalSpy launched(m, &AppModel::launched);
        QVERIFY(l->open(QStringLiteral("bluetooth")));
        QCOMPARE(launched.count(), 1);
        QTRY_VERIFY(QFileInfo(marker).size() > 0);
        QFile f(marker);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(f.readAll()).trimmed(), QStringLiteral("tessera-settings:bluetooth"));
    }
};

QTEST_MAIN(TestCoreRequests)
#include "tst_corerequests.moc"
