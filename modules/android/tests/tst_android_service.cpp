// SPDX-License-Identifier: GPL-3.0-or-later
// AndroidService on the mock backend: setup, on-demand start for a launch,
// idle stop, the operation queue and failures (docs/specs/android.md 3, 6, 9).
#include <QGuiApplication>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTest>

#include "androidservice.h"
#include "mockandroidbackend.h"
#include "appmodel.h"
#include "appwindowmodel.h"
#include "shellstate.h"

class TestAndroidService : public QObject
{
    Q_OBJECT

    static AndroidService *android() { return AndroidService::instance(); }
    static AppWindowModel *windows() { return AppWindowModel::instance(); }
    static int windowOf(const QString &pkg) { return windows()->findByAppId(QStringLiteral("waydroid.") + pkg); }

    struct Result {
        bool called = false;
        bool ok = false;
        QString message;
        AndroidService::Done done()
        {
            return [this](bool o, const QString &m) {
                called = true;
                ok = o;
                message = m;
            };
        }
    };

private Q_SLOTS:
    void init()
    {
        windows()->closeAll();
        ShellState::instance()->reset();
        android()->mockReset();
        android()->setMockStepMs(5);
        android()->setMockBootMs(30);
    }
    void cleanup()
    {
        windows()->closeAll();
        android()->mockReset();
    }

    void startsStoppedWithFakeApps()
    {
        QVERIFY(android()->mock());
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(android()->variant(), QStringLiteral("vanilla"));
        QVERIFY(android()->available());
        QVERIFY(android()->installed());
        QCOMPARE(android()->appCount(), 4);
        const QVariantMap fdroid = android()->app(QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(fdroid.value(QStringLiteral("label")).toString(), QStringLiteral("F-Droid"));
        QCOMPARE(fdroid.value(QStringLiteral("desktopId")).toString(), QStringLiteral("waydroid.org.fdroid.fdroid"));
        QVERIFY(fdroid.value(QStringLiteral("iconSource")).toString().startsWith(u"image://tessera/appicon/"));
        QCOMPARE(android()->statusText(), QStringLiteral("Android is not running"));
    }

    void setupRunsToStopped()
    {
        android()->mockReset(QStringLiteral("not-installed"));
        android()->setMockStepMs(5);
        QVERIFY(!android()->installed());
        QCOMPARE(android()->appCount(), 0);
        QVERIFY(!android()->setup(QStringLiteral("deluxe")));
        QCOMPARE(android()->state(), QStringLiteral("not-installed"));

        QSignalSpy progress(android(), &AndroidService::setupProgress);
        QVERIFY(android()->setup(QStringLiteral("gapps")));
        QCOMPARE(android()->state(), QStringLiteral("installing"));
        QVERIFY(android()->busy());
        QVERIFY(!android()->setup(QStringLiteral("gapps"))); // already installing
        QTRY_COMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(android()->variant(), QStringLiteral("gapps"));
        QCOMPARE(android()->setupPercent(), 100);
        QVERIFY(progress.size() >= 10);
        int last = -1;
        for (const auto &args : progress) {
            QVERIFY(args.at(0).toInt() >= last);
            last = args.at(0).toInt();
        }
        QCOMPARE(android()->appCount(), 4);
    }

    void setupFailureIsAnError()
    {
        android()->mockReset(QStringLiteral("not-installed"));
        android()->setMockStepMs(5);
        android()->setMockFailNext(QStringLiteral("Not enough free space"));
        QVERIFY(android()->setup(QStringLiteral("vanilla")));
        QTRY_COMPARE(android()->state(), QStringLiteral("error"));
        QCOMPARE(android()->errorMessage(), QStringLiteral("Not enough free space"));
        QCOMPARE(android()->statusText(), QStringLiteral("Not enough free space"));
        QVERIFY(!android()->installed());
        // Try again works.
        QVERIFY(android()->setup(QStringLiteral("vanilla")));
        QTRY_COMPARE(android()->state(), QStringLiteral("stopped"));
        QVERIFY(android()->errorMessage().isEmpty());
    }

    void unsupportedRefusesEverything()
    {
        android()->mockReset(QStringLiteral("unsupported"));
        QVERIFY(!android()->available());
        QCOMPARE(android()->statusText(), QStringLiteral("Android apps unavailable"));
        QCOMPARE(android()->errorMessage(), QStringLiteral("Waydroid is not installed"));
        QVERIFY(!android()->setup(QStringLiteral("vanilla")));
        QSignalSpy failed(android(), &AndroidService::launchFailed);
        android()->launchApp(QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(failed.size(), 1);
        QCOMPARE(failed.at(0).at(1).toString(), QStringLiteral("Android apps unavailable"));
        QVERIFY(!android()->launchPending());
        Result r;
        android()->installApk(QStringLiteral("/tmp/x.apk"), r.done());
        QVERIFY(r.called);
        QVERIFY(!r.ok);
    }

    void launchStartsSessionThenOpensWindow()
    {
        QSignalSpy pending(android(), &AndroidService::pendingLaunchChanged);
        android()->launchApp(QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(android()->state(), QStringLiteral("starting"));
        QCOMPARE(android()->pendingLaunch(), QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(android()->pendingLabel(), QStringLiteral("F-Droid"));
        QVERIFY(android()->launchPending());
        QCOMPARE(windowOf(QStringLiteral("org.fdroid.fdroid")), -1);

        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        QTRY_VERIFY(windowOf(QStringLiteral("org.fdroid.fdroid")) >= 0);
        QVERIFY(!android()->launchPending());
        QCOMPARE(android()->windowCount(), 1);
        QCOMPARE(pending.size(), 2);

        // Running: a second app opens at once, no pending state.
        android()->launchApp(QStringLiteral("com.example.chat"));
        QVERIFY(windowOf(QStringLiteral("com.example.chat")) >= 0);
        QVERIFY(!android()->launchPending());
        QCOMPARE(android()->windowCount(), 2);
    }

    void launchFromAppModelWaitsForSession()
    {
        // AppModel ran the desktop file (`waydroid app launch`) and reports it.
        Q_EMIT AppModel::instance()->launched(QStringLiteral("waydroid.com.example.bank"));
        QCOMPARE(android()->state(), QStringLiteral("starting"));
        QCOMPARE(android()->pendingLaunch(), QStringLiteral("com.example.bank"));
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        // The launcher may have opened it; if not, the service launches once more after the grace time.
        QVERIFY(android()->launchPending());
        QTRY_VERIFY_WITH_TIMEOUT(windowOf(QStringLiteral("com.example.bank")) >= 0, AndroidService::kRelaunchGraceMs + 2000);
        QVERIFY(!android()->launchPending());

        // Non-Android ids are none of our business.
        Q_EMIT AppModel::instance()->launched(QStringLiteral("org.tessera.mock.notes"));
        QVERIFY(!android()->launchPending());
    }

    void launchFailsWhenBootFails()
    {
        android()->setMockFailNext(QStringLiteral("Android did not finish starting"));
        QSignalSpy failed(android(), &AndroidService::launchFailed);
        android()->launchApp(QStringLiteral("org.fdroid.fdroid"));
        QTRY_COMPARE(android()->state(), QStringLiteral("error"));
        QCOMPARE(failed.size(), 1);
        QCOMPARE(failed.at(0).at(0).toString(), QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(failed.at(0).at(1).toString(), QStringLiteral("Android did not finish starting"));
        QVERIFY(!android()->launchPending());
        QVERIFY(android()->installed()); // set up, just not running: retry is StartSession
        android()->startSession();
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
    }

    void cancelledLaunchOpensNothing()
    {
        android()->launchApp(QStringLiteral("org.fdroid.fdroid"));
        android()->cancelPendingLaunch();
        QVERIFY(!android()->launchPending());
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        QTest::qWait(50);
        QCOMPARE(windowOf(QStringLiteral("org.fdroid.fdroid")), -1);
    }

    void stopsAfterIdleWithoutAndroidWindows()
    {
        android()->setIdleStopMs(80);
        android()->launchApp(QStringLiteral("org.fdroid.fdroid"));
        QTRY_VERIFY(windowOf(QStringLiteral("org.fdroid.fdroid")) >= 0);
        QVERIFY(!android()->idleTimerActive());
        // A native app window does not keep Android alive, nor stop the timer.
        windows()->addMockWindow(QStringLiteral("org.tessera.mock.notes"));
        QCOMPARE(android()->windowCount(), 1);

        QSignalSpy idle(android(), &AndroidService::idleStopped);
        windows()->close(windowOf(QStringLiteral("org.fdroid.fdroid")));
        QCOMPARE(android()->windowCount(), 0);
        QVERIFY(android()->idleTimerActive());
        // An Android window coming back cancels the countdown.
        android()->launchApp(QStringLiteral("com.example.chat"));
        QVERIFY(!android()->idleTimerActive());
        QTest::qWait(150);
        QCOMPARE(android()->state(), QStringLiteral("running"));
        windows()->close(windowOf(QStringLiteral("com.example.chat")));
        QTRY_COMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(idle.size(), 1);
        QVERIFY(windows()->findByAppId(QStringLiteral("org.tessera.mock.notes")) >= 0);
    }

    void idleStopDisabledWithZero()
    {
        android()->setIdleStopMs(0);
        android()->startSession();
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        QVERIFY(!android()->idleTimerActive());
    }

    void stopClosesAndroidWindows()
    {
        android()->launchApp(QStringLiteral("org.fdroid.fdroid"));
        QTRY_VERIFY(windowOf(QStringLiteral("org.fdroid.fdroid")) >= 0);
        android()->stopSession();
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(windowOf(QStringLiteral("org.fdroid.fdroid")), -1);
        QCOMPARE(android()->windowCount(), 0);
    }

    void installQueuesUntilRunning()
    {
        QSignalSpy apps(android(), &AndroidService::appsChanged);
        Result r;
        android()->installApk(QStringLiteral("/home/user/Downloads/Maps.apk"), r.done());
        QCOMPARE(android()->state(), QStringLiteral("starting"));
        QCOMPARE(android()->queuedOperations(), 1);
        QVERIFY(!r.called);
        QTRY_VERIFY(r.called);
        QVERIFY(r.ok);
        QCOMPARE(r.message, QStringLiteral("Installed Maps"));
        QCOMPARE(android()->app(QStringLiteral("com.example.maps")).value(QStringLiteral("label")).toString(),
                 QStringLiteral("Maps"));
        QVERIFY(apps.size() >= 1);
        QTRY_COMPARE(android()->queuedOperations(), 0);

        // Remove it again (session is running now: immediate).
        Result rm;
        android()->removeApp(QStringLiteral("com.example.maps"), rm.done());
        QTRY_VERIFY(rm.called);
        QVERIFY(rm.ok);
        QCOMPARE(rm.message, QStringLiteral("Removed Maps"));
        QVERIFY(android()->app(QStringLiteral("com.example.maps")).isEmpty());
    }

    void operationsRunOneAtATime()
    {
        android()->startSession();
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        Result a, b;
        android()->installApk(QStringLiteral("/x/One.apk"), a.done());
        android()->installApk(QStringLiteral("/x/Two.apk"), b.done());
        QTRY_VERIFY(a.called && b.called);
        QVERIFY(a.ok && b.ok);
        QTRY_COMPARE(android()->queuedOperations(), 0);
        QCOMPARE(android()->appCount(), 6);
    }

    void badRequestsFailFast()
    {
        Result notApk, badPkg, unknown;
        android()->installApk(QStringLiteral(""), notApk.done());
        QVERIFY(notApk.called);
        QVERIFY(!notApk.ok);
        android()->removeApp(QStringLiteral("not a package"), badPkg.done());
        QVERIFY(badPkg.called);
        QCOMPARE(badPkg.message, QStringLiteral("Not a package name: not a package"));
        QCOMPARE(android()->state(), QStringLiteral("stopped")); // nothing started for them
        android()->removeApp(QStringLiteral("com.example.nothere"), unknown.done());
        QTRY_VERIFY(unknown.called);
        QVERIFY(!unknown.ok);
    }

    void queuedOperationFailsWhenBootFails()
    {
        android()->setMockFailNext(QStringLiteral("Android session ended unexpectedly"));
        Result r;
        android()->installApk(QStringLiteral("/x/Thing.apk"), r.done());
        QTRY_VERIFY(r.called);
        QVERIFY(!r.ok);
        QCOMPARE(r.message, QStringLiteral("Android session ended unexpectedly"));
        QCOMPARE(android()->queuedOperations(), 0);
    }

    void qmlInstallReportsThroughSignal()
    {
        QSignalSpy done(android(), &AndroidService::operationFinished);
        android()->installApk(QStringLiteral("/x/Notes.apk"));
        QTRY_COMPARE(done.size(), 1);
        QCOMPARE(done.at(0).at(0).toString(), QStringLiteral("install"));
        QCOMPARE(done.at(0).at(1).toString(), QStringLiteral("/x/Notes.apk"));
        QVERIFY(done.at(0).at(2).toBool());
    }

    // A setup leaves the store's APK; the service starts Android, installs it once and the entry
    // carries Tessera's own store artwork.
    void storeInstalledAfterSetup()
    {
        android()->mockReset(QStringLiteral("not-installed"));
        auto *mock = qobject_cast<MockAndroidBackend *>(android()->backend());
        QVERIFY(mock);
        mock->storeApkPath = QStringLiteral("/var/lib/tessera/android/store/F-Droid.apk");
        android()->setMockStepMs(5);
        android()->setMockBootMs(30);
        QSignalSpy finished(android(), &AndroidService::operationFinished);
        QVERIFY(android()->setup(QStringLiteral("vanilla")));
        QTRY_COMPARE(android()->storeState(), QStringLiteral("installed"));
        QCOMPARE(android()->state(), QStringLiteral("running")); // started for the install
        QCOMPARE(finished.count(), 1);
        QCOMPARE(finished.at(0).at(0).toString(), QStringLiteral("store"));
        QVERIFY(finished.at(0).at(2).toBool());
        QCOMPARE(android()->appCount(), 4);
        const QVariantMap store = android()->app(AndroidService::storePackage());
        QCOMPARE(store.value(QStringLiteral("label")).toString(), QStringLiteral("F-Droid"));
        QCOMPARE(store.value(QStringLiteral("icon")).toString(), QStringLiteral(":/qt/qml/Tessera/Android/assets/store.svg"));
        QVERIFY(store.value(QStringLiteral("iconSource")).toString().contains(u"store.svg"));

        // The user removes it: it stays removed over the next session starts.
        bool removed = false;
        android()->removeApp(AndroidService::storePackage(), [&](bool ok, const QString &) { removed = ok; });
        QTRY_VERIFY(removed);
        android()->stopSession();
        QTRY_COMPARE(android()->state(), QStringLiteral("stopped"));
        android()->startSession();
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        QTest::qWait(100);
        QCOMPARE(android()->appCount(), 3);
        QCOMPARE(finished.count(), 1);
    }

    // The install failing (Android did not come up, the package manager refused) is tried again
    // with the next session, not for ever.
    void storeInstallIsRetriedWithTheNextSession()
    {
        android()->mockReset(QStringLiteral("not-installed"));
        auto *mock = qobject_cast<MockAndroidBackend *>(android()->backend());
        mock->storeApkPath = QStringLiteral("/var/lib/tessera/android/store/F-Droid.apk");
        android()->setMockStepMs(5);
        android()->setMockBootMs(30);
        // The first boot (the one the store install asks for) fails.
        QObject guard;
        bool armed = false;
        connect(android(), &AndroidService::stateChanged, &guard, [&armed] {
            if (!armed && android()->state() == u"starting") {
                armed = true;
                android()->setMockFailNext(QStringLiteral("Android did not finish starting"));
            }
        });
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("app store not installed")));
        QVERIFY(android()->setup(QStringLiteral("vanilla")));
        QTRY_COMPARE(android()->storeState(), QStringLiteral("failed"));
        // Not installed, but its launcher is there: opening it would install it.
        QCOMPARE(android()->appCount(), 4);
        QVERIFY(mock->isPlaceholder(AndroidService::storePackage()));
        android()->startSession();
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        QTRY_COMPARE_WITH_TIMEOUT(android()->storeState(), QStringLiteral("installed"), 15000);
        QCOMPARE(android()->appCount(), 4);
        QVERIFY(!mock->isPlaceholder(AndroidService::storePackage()));
    }

    // ---------------------------------------------------------------- out of the box

    // First boot: Android is set up from the packaged images and not running; F-Droid has its
    // launcher. Opening it boots Android, installs the store, then opens it.
    void firstBootStoreInstallsWhenFirstOpened()
    {
        android()->mockFirstBoot();
        android()->setMockBootMs(60);
        auto *mock = qobject_cast<MockAndroidBackend *>(android()->backend());
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QVERIFY(android()->bundled());
        QVERIFY(android()->enabled());
        QCOMPARE(android()->appCount(), 4);
        QVERIFY(mock->isPlaceholder(AndroidService::storePackage()));
        QCOMPARE(android()->app(AndroidService::storePackage()).value(QStringLiteral("label")).toString(), QStringLiteral("F-Droid"));
        // Nothing starts by itself: Android costs nothing until an app is opened.
        QTest::qWait(150);
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(android()->storeState(), QString());

        QSignalSpy failed(android(), &AndroidService::launchFailed);
        QStringList storeStates;
        QObject guard;
        connect(android(), &AndroidService::storeStateChanged, &guard, [&] {
            storeStates << android()->storeState();
            // While it installs the launch is still pending (the splash is up) and no window yet.
            if (android()->storeState() == u"installing") {
                QCOMPARE(android()->pendingLaunch(), AndroidService::storePackage());
                QCOMPARE(windowOf(AndroidService::storePackage()), -1);
            }
        });
        android()->launchApp(AndroidService::storePackage());
        QCOMPARE(android()->state(), QStringLiteral("starting"));
        QCOMPARE(android()->pendingLaunch(), AndroidService::storePackage());
        QTRY_VERIFY(windowOf(AndroidService::storePackage()) >= 0);
        QCOMPARE(storeStates, (QStringList{QStringLiteral("installing"), QStringLiteral("installed")}));
        QVERIFY(!mock->isPlaceholder(AndroidService::storePackage()));
        QCOMPARE(android()->pendingLaunch(), QString());
        QCOMPARE(failed.count(), 0);
        QCOMPARE(android()->appCount(), 4);
    }

    // Another app opened first does not wait for the store; the store is installed behind it.
    void firstBootOtherAppsDoNotWaitForTheStore()
    {
        android()->mockFirstBoot();
        android()->launchApp(QStringLiteral("com.example.chat"));
        QTRY_VERIFY(windowOf(QStringLiteral("com.example.chat")) >= 0);
        QCOMPARE(android()->pendingLaunch(), QString()); // opened: nothing waits for the store
        QTRY_COMPARE_WITH_TIMEOUT(android()->storeState(), QStringLiteral("installed"), 15000);
        // Opening the store now is an ordinary launch.
        android()->launchApp(AndroidService::storePackage());
        QTRY_VERIFY(windowOf(AndroidService::storePackage()) >= 0);
    }

    // The install failing on that first open says so on the splash instead of waiting for ever.
    void firstOpenOfTheStoreFailsWithAReason()
    {
        android()->mockFirstBoot();
        QObject guard;
        connect(android(), &AndroidService::stateChanged, &guard, [] {
            if (android()->state() == u"running")
                android()->setMockFailNext(QStringLiteral("Not enough storage"));
        });
        QSignalSpy failed(android(), &AndroidService::launchFailed);
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("app store not installed")));
        android()->launchApp(AndroidService::storePackage());
        QTRY_COMPARE(failed.count(), 1);
        QCOMPARE(failed.at(0).at(0).toString(), AndroidService::storePackage());
        QCOMPARE(failed.at(0).at(1).toString(), QStringLiteral("F-Droid could not be installed: Not enough storage"));
        QCOMPARE(android()->pendingLaunch(), QString());
        QCOMPARE(windowOf(AndroidService::storePackage()), -1);
        QCOMPARE(android()->storeState(), QStringLiteral("failed"));
    }

    // Android not initialised although its images are part of the system (the first-boot unit did
    // not run): the service sets it up by itself, once, and starts nothing.
    void setsItselfUpFromPackagedImages()
    {
        android()->mockReset(QStringLiteral("not-installed"));
        android()->setMockStepMs(5);
        auto *mock = qobject_cast<MockAndroidBackend *>(android()->backend());
        android()->refresh();
        QCOMPARE(android()->state(), QStringLiteral("not-installed")); // no packaged images: nothing by itself
        mock->bundled = true;
        mock->storeApkPath = QStringLiteral("/usr/share/tessera/android/store/F-Droid.apk");
        QSignalSpy progress(android(), &AndroidService::setupProgress);
        android()->refresh();
        QCOMPARE(android()->state(), QStringLiteral("installing"));
        QTRY_COMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(android()->variant(), QStringLiteral("vanilla"));
        QVERIFY(progress.count() >= 3);
        QCOMPARE(progress.at(1).at(1).toString(), QStringLiteral("Preparing Android"));
        // The store has its launcher; Android was not started for it.
        QVERIFY(mock->isPlaceholder(AndroidService::storePackage()));
        QTest::qWait(150);
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(android()->storeState(), QString());
        // A setup the user asks for afterwards still brings the store in at once.
    }

    void selfSetupHappensOncePerSession()
    {
        android()->mockReset(QStringLiteral("not-installed"));
        android()->setMockStepMs(5);
        auto *mock = qobject_cast<MockAndroidBackend *>(android()->backend());
        mock->bundled = true;
        android()->setMockFailNext(QStringLiteral("binder is missing"));
        android()->refresh();
        QTRY_COMPARE(android()->state(), QStringLiteral("error"));
        android()->refresh();
        QTest::qWait(60);
        QCOMPARE(android()->state(), QStringLiteral("error")); // no loop of failing setups
        QVERIFY(!android()->installed());
    }

    // Settings > Android Apps off: the session stops, launches and operations are refused with a
    // sentence, nothing starts; on again and everything works.
    void turnedOff()
    {
        android()->launchApp(QStringLiteral("com.example.chat"));
        QTRY_VERIFY(windowOf(QStringLiteral("com.example.chat")) >= 0);
        QSignalSpy changed(android(), &AndroidService::enabledChanged);
        android()->setEnabled(false);
        QCOMPARE(changed.count(), 1);
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(windowOf(QStringLiteral("com.example.chat")), -1);
        QCOMPARE(android()->statusText(), QStringLiteral("Android apps are turned off"));

        QSignalSpy failed(android(), &AndroidService::launchFailed);
        android()->launchApp(QStringLiteral("com.example.chat"));
        QCOMPARE(failed.count(), 1);
        QCOMPARE(failed.at(0).at(1).toString(), QStringLiteral("Android apps are turned off in Settings"));
        Q_EMIT AppModel::instance()->launched(QStringLiteral("waydroid.com.example.bank"));
        QCOMPARE(failed.count(), 2);
        Result r;
        android()->installApk(QStringLiteral("/tmp/Maps.apk"), r.done());
        QVERIFY(r.called);
        QVERIFY(!r.ok);
        android()->startSession();
        QTest::qWait(80);
        QCOMPARE(android()->state(), QStringLiteral("stopped"));
        QCOMPARE(android()->pendingLaunch(), QString());

        android()->setEnabled(true);
        QCOMPARE(android()->statusText(), QStringLiteral("Android is not running"));
        android()->launchApp(QStringLiteral("com.example.chat"));
        QTRY_VERIFY(windowOf(QStringLiteral("com.example.chat")) >= 0);
    }

    // The splash's bar: progress while Android boots, forward only, complete when it runs.
    void bootReportsProgress()
    {
        android()->setMockBootMs(400);
        QList<int> seen;
        QStringList messages;
        QObject guard;
        connect(android(), &AndroidService::startProgressChanged, &guard, [&] {
            seen << android()->startPercent();
            if (messages.isEmpty() || messages.last() != android()->startMessage())
                messages << android()->startMessage();
        });
        android()->launchApp(QStringLiteral("com.example.chat"));
        QCOMPARE(android()->startPercent(), 0);
        QCOMPARE(android()->startMessage(), QStringLiteral("Starting Android…"));
        QTRY_COMPARE(android()->state(), QStringLiteral("running"));
        QVERIFY2(seen.size() >= 3, qPrintable(QString::number(seen.size())));
        QVERIFY(std::is_sorted(seen.cbegin(), seen.cend()));
        QCOMPARE(seen.last(), 100);
        QVERIFY(messages.contains(QStringLiteral("Loading Android…")));
    }

    void appIdHelpers()
    {
        QVERIFY(AndroidService::isAndroidAppId(QStringLiteral("waydroid.org.fdroid.fdroid")));
        QVERIFY(AndroidService::isAndroidAppId(QStringLiteral("Waydroid")));
        QVERIFY(!AndroidService::isAndroidAppId(QStringLiteral("org.tessera.notes")));
        QCOMPARE(AndroidService::packageOf(QStringLiteral("waydroid.com.example.chat")), QStringLiteral("com.example.chat"));
        QCOMPARE(AndroidService::packageOf(QStringLiteral("Waydroid")), QString());
    }
};

QTEST_MAIN(TestAndroidService)
#include "tst_android_service.moc"
