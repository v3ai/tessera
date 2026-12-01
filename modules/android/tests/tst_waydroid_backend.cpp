// SPDX-License-Identifier: GPL-3.0-or-later
// WaydroidBackend against a fake `waydroid` CLI and a fake setup helper (shell
// scripts written at test time): probing, the helper's output contract, the
// session lifecycle and app operations through AndroidService, plus the pure
// parsers (docs/specs/android.md 3, 5, 6, 9).
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "androidservice.h"
#include "waydroidbackend.h"

namespace {
const char kFakeWaydroid[] = R"SH(#!/bin/sh
# Fake waydroid CLI for tests. State lives in $FAKE_WAYDROID_DIR.
D="$FAKE_WAYDROID_DIR"
echo "$*" >> "$D/calls.log"
case "$1" in
status)
    if [ -f "$D/session.pid" ]; then printf 'Session:\tRUNNING\nContainer:\tRUNNING\n'; else printf 'Session:\tSTOPPED\nContainer:\tSTOPPED\n'; fi
    exit 0 ;;
session)
    case "$2" in
    start)
        if [ -n "$FAKE_SESSION_FAIL" ]; then echo "[12:00:00] Failed to start session: binder busy"; exit 1; fi
        echo $$ > "$D/session.pid"
        trap 'rm -f "$D/session.pid"; exit 0' TERM
        echo "[12:00:00] Starting waydroid session"
        if [ -z "$FAKE_SESSION_HANG" ]; then sleep 0.2; echo "[12:00:01] Android with user 0 is ready"; fi
        while :; do sleep 0.05; done ;;
    stop)
        [ -f "$D/session.pid" ] && kill "$(cat "$D/session.pid")"
        exit 0 ;;
    esac ;;
app)
    case "$2" in
    install)
        case "$3" in *Broken*) echo "[12:00:02] Failed to install $3"; exit 1 ;; esac
        printf '[Desktop Entry]\nType=Application\nName=Fake Maps\nExec=waydroid app launch com.example.fakemaps\nIcon=/nonexistent/maps.png\n' > "$FAKE_APPS_DIR/waydroid.com.example.fakemaps.desktop"
        exit 0 ;;
    remove) rm -f "$FAKE_APPS_DIR/waydroid.$3.desktop"; exit 0 ;;
    launch) exit 0 ;;
    list) printf 'Name: Fake Maps\npackageName: com.example.fakemaps\n'; exit 0 ;;
    esac ;;
prop)
    case "$2" in get) echo "false"; exit 0 ;; set) exit 0 ;; esac ;;
esac
exit 0
)SH";

const char kFakeHelper[] = R"SH(#!/bin/sh
# Fake tessera-android-setup: $1 = vanilla|gapps
echo "PROGRESS 10 Downloading system image"
echo "noise that is not part of the protocol"
if [ -n "$FAKE_SETUP_FAIL" ]; then echo "ERROR Not enough free space"; exit 3; fi
echo "PROGRESS 70 Downloading vendor image"
mkdir -p "$FAKE_IMAGES_DIR"
: > "$FAKE_IMAGES_DIR/system.img"
: > "$FAKE_IMAGES_DIR/vendor.img"
if [ "$1" = gapps ]; then CH=GAPPS; else CH=VANILLA; fi
printf '[waydroid]\nimages_path = %s\nsystem_ota = https://ota.example/system/lineage/waydroid_arm64/%s.json\n' "$FAKE_IMAGES_DIR" "$CH" > "$TESSERA_WAYDROID_CFG"
echo "PROGRESS 100 Done"
exit 0
)SH";

const char kDenyingPkexec[] = "#!/bin/sh\nexit 126\n";
} // namespace

class TestWaydroidBackend : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    QString path(const QString &rel) const { return m_tmp.filePath(rel); }
    bool writeScript(const QString &rel, const char *text)
    {
        QFile f(path(rel));
        if (!f.open(QIODevice::WriteOnly))
            return false;
        f.write(text);
        f.close();
        return f.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    }
    QString calls() const
    {
        QFile f(path(QStringLiteral("state/calls.log")));
        return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
    }
    static bool touch(const QString &file)
    {
        QFile f(file);
        return f.open(QIODevice::WriteOnly);
    }
    static void setEnv(const char *name, const QString &value) { qputenv(name, value.toUtf8()); }
    void installedConfig()
    {
        QDir().mkpath(path(QStringLiteral("images")));
        QVERIFY(touch(path(QStringLiteral("images/system.img"))));
        QVERIFY(touch(path(QStringLiteral("images/vendor.img"))));
        QFile cfg(path(QStringLiteral("var/waydroid.cfg")));
        QVERIFY(cfg.open(QIODevice::WriteOnly));
        cfg.write(QStringLiteral("[waydroid]\nimages_path = %1\nsystem_ota = https://ota.example/system/lineage/waydroid_arm64/VANILLA.json\n")
                      .arg(path(QStringLiteral("images"))).toUtf8());
    }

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
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        for (const char *d : {"bin", "dev", "nodev", "var", "apps", "state"})
            QVERIFY(QDir().mkpath(path(QString::fromLatin1(d))));
        QVERIFY(touch(path(QStringLiteral("dev/binder"))));
        QVERIFY(writeScript(QStringLiteral("bin/waydroid"), kFakeWaydroid));
        QVERIFY(writeScript(QStringLiteral("bin/tessera-android-setup"), kFakeHelper));
        QVERIFY(writeScript(QStringLiteral("bin/pkexec-deny"), kDenyingPkexec));
        QVERIFY(touch(path(QStringLiteral("Maps.apk"))));
        QVERIFY(touch(path(QStringLiteral("Broken.apk"))));

        setEnv("TESSERA_WAYDROID_BIN", path(QStringLiteral("bin/waydroid")));
        setEnv("TESSERA_ANDROID_DEV_DIR", path(QStringLiteral("dev")));
        setEnv("TESSERA_WAYDROID_CFG", path(QStringLiteral("var/waydroid.cfg")));
        setEnv("TESSERA_ANDROID_APPS_DIR", path(QStringLiteral("apps")));
        setEnv("TESSERA_ANDROID_SETUP_HELPER", path(QStringLiteral("bin/tessera-android-setup")));
        setEnv("TESSERA_ANDROID_PKEXEC", QString());
        setEnv("TESSERA_ANDROID_CONTAINER_CHECK", QStringLiteral("0"));
        setEnv("FAKE_WAYDROID_DIR", path(QStringLiteral("state")));
        setEnv("FAKE_APPS_DIR", path(QStringLiteral("apps")));
        setEnv("FAKE_IMAGES_DIR", path(QStringLiteral("images")));
    }
    void init()
    {
        qunsetenv("FAKE_SETUP_FAIL");
        qunsetenv("FAKE_SESSION_FAIL");
        qunsetenv("FAKE_SESSION_HANG");
        qunsetenv("TESSERA_ANDROID_START_TIMEOUT_MS");
        QFile::remove(path(QStringLiteral("state/calls.log")));
    }

    // ---------------------------------------------------------------- parsers

    void parsesConfig()
    {
        const QString cfg = QStringLiteral("[waydroid]\narch = arm64\nimages_path = /var/lib/waydroid/images\n"
                                           "system_ota = https://ota.waydro.id/system/lineage/waydroid_arm64/GAPPS.json\n"
                                           "vendor_ota = https://ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json\n"
                                           "[properties]\npersist.waydroid.multi_windows = true\n");
        QCOMPARE(WaydroidBackend::variantFromConfig(cfg), QStringLiteral("gapps"));
        QCOMPARE(WaydroidBackend::imagesPathFromConfig(cfg), QStringLiteral("/var/lib/waydroid/images"));
        QCOMPARE(WaydroidBackend::variantFromConfig(QStringLiteral("system_ota = https://x/VANILLA.json")), QStringLiteral("vanilla"));
        QCOMPARE(WaydroidBackend::variantFromConfig(QStringLiteral("[waydroid]\narch = arm64\n")), QString());
        QCOMPARE(WaydroidBackend::imagesPathFromConfig(QStringLiteral("[waydroid]\n")), QString());
    }

    void parsesStatus()
    {
        const auto s = WaydroidBackend::parseStatus(QStringLiteral("Session:\tRUNNING\nContainer:\tFROZEN\nVendor type:\tMAINLINE\n"
                                                                   "IP address:\t192.168.240.112\n"));
        QCOMPARE(s.value(QStringLiteral("Session")), QStringLiteral("RUNNING"));
        QCOMPARE(s.value(QStringLiteral("Container")), QStringLiteral("FROZEN"));
        QCOMPARE(s.value(QStringLiteral("Vendor type")), QStringLiteral("MAINLINE"));
        QVERIFY(WaydroidBackend::parseStatus(QStringLiteral("WayDroid is not initialized.\n")).value(QStringLiteral("Session")).isEmpty());
    }

    void parsesSetupLines()
    {
        auto l = WaydroidBackend::parseSetupLine(QStringLiteral("PROGRESS 42 Downloading system image\n"));
        QVERIFY(l.progress);
        QCOMPARE(l.percent, 42);
        QCOMPARE(l.message, QStringLiteral("Downloading system image"));
        l = WaydroidBackend::parseSetupLine(QStringLiteral("PROGRESS 140"));
        QCOMPARE(l.percent, 100);
        QCOMPARE(l.message, QString());
        l = WaydroidBackend::parseSetupLine(QStringLiteral("ERROR Download failed: timeout"));
        QVERIFY(l.error);
        QCOMPARE(l.message, QStringLiteral("Download failed: timeout"));
        l = WaydroidBackend::parseSetupLine(QStringLiteral("PROGRESS lots"));
        QVERIFY(!l.progress && !l.error);
        l = WaydroidBackend::parseSetupLine(QStringLiteral("[12:00] mounting"));
        QVERIFY(!l.progress && !l.error);
        // The packaged helper's own lines and waydroid's download progress.
        l = WaydroidBackend::parseSetupLine(QStringLiteral("tessera-android-setup: stage=init variant=gapps"));
        QVERIFY(l.progress);
        QCOMPARE(l.percent, 2);
        l = WaydroidBackend::parseSetupLine(QStringLiteral("[Downloading] 503.71 MB/1007.42 MB"));
        QVERIFY(l.progress);
        QCOMPARE(l.percent, 46);
        QCOMPARE(l.message, QStringLiteral("Downloading Android (504 of 1007 MB)"));
        l = WaydroidBackend::parseSetupLine(QStringLiteral("tessera-android-setup: stage=container"));
        QCOMPARE(l.percent, 95);
        l = WaydroidBackend::parseSetupLine(QStringLiteral("tessera-android-setup: stage=done"));
        QCOMPARE(l.percent, 100);
        l = WaydroidBackend::parseSetupLine(QStringLiteral("tessera-android-setup: error=4 waydroid init failed"));
        QVERIFY(l.error);
        QCOMPARE(l.message, QStringLiteral("waydroid init failed"));
    }

    void validatesPackageNames()
    {
        QVERIFY(WaydroidBackend::isPackageName(QStringLiteral("org.fdroid.fdroid")));
        QVERIFY(WaydroidBackend::isPackageName(QStringLiteral("com.example.my_app2")));
        QVERIFY(!WaydroidBackend::isPackageName(QStringLiteral("fdroid")));
        QVERIFY(!WaydroidBackend::isPackageName(QStringLiteral("com.example.app; rm -rf")));
        QVERIFY(!WaydroidBackend::isPackageName(QStringLiteral("-c.foo")));
        QVERIFY(!WaydroidBackend::isPackageName(QString()));
    }

    void scansLaunchers()
    {
        const QString dir = path(QStringLiteral("scan"));
        QVERIFY(QDir().mkpath(dir));
        auto write = [&](const QString &name, const QString &text) {
            QFile f(dir + QLatin1Char('/') + name);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(text.toUtf8());
        };
        write(QStringLiteral("waydroid.org.fdroid.fdroid.desktop"),
              QStringLiteral("[Desktop Entry]\nType=Application\nName=F-Droid\nExec=waydroid app launch org.fdroid.fdroid\nIcon=/home/u/.local/share/waydroid/data/icons/org.fdroid.fdroid.png\n"));
        write(QStringLiteral("waydroid.com.android.settings.desktop"),
              QStringLiteral("[Desktop Entry]\nType=Application\nName=Settings\nExec=waydroid app launch com.android.settings\n"));
        write(QStringLiteral("waydroid.com.android.inputmethod.latin.desktop"),
              QStringLiteral("[Desktop Entry]\nType=Application\nName=Keyboard\nNoDisplay=true\nExec=waydroid app launch com.android.inputmethod.latin\n"));
        write(QStringLiteral("Waydroid.desktop"), QStringLiteral("[Desktop Entry]\nType=Application\nName=Waydroid\nExec=waydroid first-launch\n"));
        write(QStringLiteral("org.gnome.Calculator.desktop"), QStringLiteral("[Desktop Entry]\nType=Application\nName=Calculator\nExec=gnome-calculator\n"));
        write(QStringLiteral("waydroid.nodots.desktop"), QStringLiteral("[Desktop Entry]\nType=Application\nName=Odd\nExec=x\n"));

        const QList<AndroidApp> apps = WaydroidBackend::scanApps(dir);
        QCOMPARE(apps.size(), 2);
        QCOMPARE(apps.at(0).label, QStringLiteral("F-Droid")); // sorted by label
        QCOMPARE(apps.at(0).packageName, QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(apps.at(0).desktopId, QStringLiteral("waydroid.org.fdroid.fdroid"));
        QVERIFY(apps.at(0).icon.endsWith(u"org.fdroid.fdroid.png"));
        QCOMPARE(apps.at(1).packageName, QStringLiteral("com.android.settings"));
        QVERIFY(WaydroidBackend::scanApps(path(QStringLiteral("missing"))).isEmpty());
    }

    // ---------------------------------------------------------------- probing

    void unsupportedWithoutWaydroid()
    {
        setEnv("TESSERA_WAYDROID_BIN", path(QStringLiteral("bin/nothere")));
        WaydroidBackend b;
        setEnv("TESSERA_WAYDROID_BIN", path(QStringLiteral("bin/waydroid")));
        QCOMPARE(b.state(), QStringLiteral("unsupported"));
        QCOMPARE(b.errorMessage(), QStringLiteral("Waydroid is not installed"));
    }

    void unsupportedWithoutBinder()
    {
        setEnv("TESSERA_ANDROID_DEV_DIR", path(QStringLiteral("nodev")));
        WaydroidBackend b;
        setEnv("TESSERA_ANDROID_DEV_DIR", path(QStringLiteral("dev")));
        QCOMPARE(b.state(), QStringLiteral("unsupported"));
        QCOMPARE(b.errorMessage(), QStringLiteral("This kernel has no binder support"));
    }

    void setupThroughHelper()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        WaydroidBackend b;
        QCOMPARE(b.state(), QStringLiteral("not-installed"));
        QCOMPARE(b.variant(), QString());
        QSignalSpy progress(&b, &AndroidBackend::setupProgress);
        b.setup(QStringLiteral("gapps"));
        QCOMPARE(b.state(), QStringLiteral("installing"));
        QTRY_COMPARE(b.state(), QStringLiteral("stopped"));
        QCOMPARE(b.variant(), QStringLiteral("gapps"));
        QList<int> percents;
        for (const auto &args : progress)
            percents << args.at(0).toInt();
        QCOMPARE(percents, QList<int>({0, 10, 70, 100, 100}));
        QCOMPARE(progress.at(1).at(1).toString(), QStringLiteral("Downloading system image"));
    }

    void setupFailureCarriesHelperError()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        qputenv("FAKE_SETUP_FAIL", "1");
        QTest::ignoreMessage(QtWarningMsg, "Android setup failed: Not enough free space");
        WaydroidBackend b;
        b.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QCOMPARE(b.errorMessage(), QStringLiteral("Not enough free space"));
    }

    void dismissedAuthorisation()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        setEnv("TESSERA_ANDROID_PKEXEC", path(QStringLiteral("bin/pkexec-deny")));
        WaydroidBackend b;
        setEnv("TESSERA_ANDROID_PKEXEC", QString());
        QTest::ignoreMessage(QtWarningMsg, "Android setup failed: Authorisation was cancelled");
        b.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QCOMPARE(b.errorMessage(), QStringLiteral("Authorisation was cancelled"));
    }

    // ---------------------------------------------------------------- session + apps

    void sessionAndAppsThroughService()
    {
        installedConfig();
        AndroidService svc(new WaydroidBackend);
        svc.setIdleStopMs(0);
        QCOMPARE(svc.state(), QStringLiteral("stopped"));
        QCOMPARE(svc.variant(), QStringLiteral("vanilla"));
        QCOMPARE(svc.appCount(), 0);

        // Installing needs Android: the service boots it, then installs.
        Result r;
        svc.installApk(path(QStringLiteral("Maps.apk")), r.done());
        QCOMPARE(svc.state(), QStringLiteral("starting"));
        QTRY_COMPARE(svc.state(), QStringLiteral("running"));
        QTRY_VERIFY(r.called);
        QVERIFY2(r.ok, qPrintable(r.message));
        QCOMPARE(r.message, QStringLiteral("Installed Fake Maps"));
        QCOMPARE(svc.appCount(), 1);
        QCOMPARE(svc.app(QStringLiteral("com.example.fakemaps")).value(QStringLiteral("label")).toString(), QStringLiteral("Fake Maps"));
        QVERIFY(calls().contains(u"session start"));
        QVERIFY(calls().contains(u"app install " + path(QStringLiteral("Maps.apk"))));
        // Multi-window mode was off in the fake: the service turns it on.
        QTRY_VERIFY(calls().contains(u"prop set persist.waydroid.multi_windows true"));

        svc.launchApp(QStringLiteral("com.example.fakemaps"));
        QTRY_VERIFY(calls().contains(u"app launch com.example.fakemaps"));

        Result broken;
        svc.installApk(path(QStringLiteral("Broken.apk")), broken.done());
        QTRY_VERIFY(broken.called);
        QVERIFY(!broken.ok);
        QCOMPARE(broken.message, QStringLiteral("Failed to install ") + path(QStringLiteral("Broken.apk")));

        Result missing;
        svc.installApk(path(QStringLiteral("Nope.apk")), missing.done());
        QTRY_VERIFY(missing.called);
        QCOMPARE(missing.message, QStringLiteral("No such APK: ") + path(QStringLiteral("Nope.apk")));

        Result rm;
        svc.removeApp(QStringLiteral("com.example.fakemaps"), rm.done());
        QTRY_VERIFY(rm.called);
        QVERIFY(rm.ok);
        QCOMPARE(rm.message, QStringLiteral("Removed Fake Maps"));
        QCOMPARE(svc.appCount(), 0);

        svc.stopSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
        QTRY_VERIFY_WITH_TIMEOUT(calls().contains(u"session stop"), 20000); // the stop runs as its own process after the state change
    }

    void sessionThatDiesIsAnError()
    {
        installedConfig();
        qputenv("FAKE_SESSION_FAIL", "1");
        WaydroidBackend b;
        b.startSession();
        QCOMPARE(b.state(), QStringLiteral("starting"));
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QCOMPARE(b.errorMessage(), QStringLiteral("Failed to start session: binder busy"));
    }

    void bootTimeout()
    {
        installedConfig();
        qputenv("FAKE_SESSION_HANG", "1");
        qputenv("TESSERA_ANDROID_START_TIMEOUT_MS", "400");
        QTest::ignoreMessage(QtWarningMsg, "Android did not finish starting in 400 ms");
        WaydroidBackend b;
        b.startSession();
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QCOMPARE(b.errorMessage(), QStringLiteral("Android did not finish starting"));
        QTRY_VERIFY_WITH_TIMEOUT(calls().contains(u"session stop"), 20000); // the stop runs as its own process after the state change
    }
};

QTEST_MAIN(TestWaydroidBackend)
#include "tst_waydroid_backend.moc"
