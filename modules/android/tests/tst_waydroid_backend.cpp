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

#include <QRegularExpression>

#include "androidservice.h"
#include "session.h"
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
        case "$3" in */F-Droid.apk)
            printf '[Desktop Entry]\nType=Application\nName=F-Droid\nExec=waydroid app launch org.fdroid.fdroid\nIcon=/nonexistent/fdroid.png\n' > "$FAKE_APPS_DIR/waydroid.org.fdroid.fdroid.desktop"
            exit 0 ;;
        esac
        printf '[Desktop Entry]\nType=Application\nName=Fake Maps\nExec=waydroid app launch com.example.fakemaps\nIcon=/nonexistent/maps.png\n' > "$FAKE_APPS_DIR/waydroid.com.example.fakemaps.desktop"
        exit 0 ;;
    remove) rm -f "$FAKE_APPS_DIR/waydroid.$3.desktop"; exit 0 ;;
    launch) exit 0 ;;
    list)
        # What Android has installed: the launchers with an icon (one written ahead of its app has none).
        printf 'Name: Settings\npackageName: com.android.settings\n'
        for f in "$FAKE_APPS_DIR"/waydroid.*.desktop; do
            [ -f "$f" ] || continue
            grep -q '^Icon=' "$f" || continue
            p="${f##*/waydroid.}"
            printf 'Name: App\npackageName: %s\n' "${p%.desktop}"
        done
        exit 0 ;;
    esac ;;
prop)
    case "$2" in get) echo "false"; exit 0 ;; set) exit 0 ;; esac ;;
esac
exit 0
)SH";

const char kFakeHelper[] = R"SH(#!/bin/sh
# Fake tessera-android-setup: $1 = vanilla|gapps
finish() {
    mkdir -p "$FAKE_IMAGES_DIR"
    : > "$FAKE_IMAGES_DIR/system.img"
    : > "$FAKE_IMAGES_DIR/vendor.img"
    printf '[waydroid]\nimages_path = %s\nsystem_ota = https://ota.example/system/lineage/waydroid_arm64/VANILLA.json\n' "$FAKE_IMAGES_DIR" > "$TESSERA_WAYDROID_CFG"
}
case "${FAKE_SETUP_MODE:-}" in
bundled)
    # The packaged helper with tessera-android-images installed: no download.
    echo "helper $1" >> "$FAKE_WAYDROID_DIR/calls.log"
    echo "tessera-android-setup: stage=init variant=$1 source=bundled"
    sleep 0.2
    printf '[waydroid]\nimages_path = %s\nsystem_ota = None\nvendor_ota = None\n' "$TESSERA_ANDROID_BUNDLED_DIR" > "$TESSERA_WAYDROID_CFG"
    echo "tessera-android-setup: stage=container"
    echo "tessera-android-setup: stage=store"
    echo "tessera-android-setup: store=ready $TESSERA_ANDROID_BUNDLED_STORE_APK"
    echo "tessera-android-setup: stage=done"
    exit 0 ;;
packaged)
    # What the packaged helper prints, with plain waydroid behind it: progress separated by
    # carriage returns and no line end, then a pause while the download runs.
    echo "tessera-android-setup: stage=init variant=$1"
    echo "[12:00:00] Downloading system.zip"
    printf '\r[Downloading]  100.0 MB/1000.0 MB       2.5 MB/s(approx.) '
    sleep "${FAKE_SETUP_PAUSE:-0.3}"
    printf '\r[Downloading] 1000.0 MB/1000.0 MB       2.5 MB/s(approx.) '
    echo "[12:01:00] Validating system image"
    echo "[12:01:10] Extracting to /var/lib/waydroid/images"
    printf '\r[Downloading]  50.0 MB/200.0 MB       2.5 MB/s(approx.) '
    echo "[12:02:00] Validating vendor image"
    finish
    echo "tessera-android-setup: stage=container"
    echo "tessera-android-setup: stage=store"
    if [ -n "${FAKE_STORE_APK:-}" ]; then : > "$FAKE_STORE_APK"; echo "tessera-android-setup: store=ready $FAKE_STORE_APK"
    elif [ -n "${FAKE_STORE_FAIL:-}" ]; then echo "tessera-android-setup: store=failed could not download the app store"; fi
    echo "tessera-android-setup: stage=done"
    exit 0 ;;
hang)
    echo "tessera-android-setup: stage=init variant=$1"
    exec sleep 30 ;;
offline)
    echo "tessera-android-setup: stage=init variant=$1"
    echo "[12:00:00] ERROR: Failed to get system OTA channel: ota.example/VANILLA.json, error: -2"
    echo "tessera-android-setup: error=4 Could not reach the Android download server. Check the internet connection." >&2
    exit 4 ;;
unexplained)
    echo "tessera-android-setup: stage=init variant=$1"
    echo "[12:00:00] ERROR: lxc is not happy"
    echo "tessera-android-setup: error=4 waydroid init failed" >&2
    exit 4 ;;
esac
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
        qunsetenv("FAKE_SETUP_MODE");
        qunsetenv("FAKE_SETUP_PAUSE");
        qunsetenv("FAKE_STORE_APK");
        qunsetenv("FAKE_STORE_FAIL");
        qunsetenv("TESSERA_ANDROID_SETUP_STALL_MS");
        setEnv("TESSERA_ANDROID_STORE_APK", path(QStringLiteral("store/F-Droid.apk")));
        QFile::remove(path(QStringLiteral("store/F-Droid.apk")));
        QFile::remove(path(QStringLiteral("apps/waydroid.org.fdroid.fdroid.desktop")));
        QDir().mkpath(path(QStringLiteral("store")));
        qunsetenv("FAKE_SESSION_FAIL");
        qunsetenv("FAKE_SESSION_HANG");
        qunsetenv("TESSERA_ANDROID_START_TIMEOUT_MS");
        QFile::remove(path(QStringLiteral("state/calls.log")));
        // No packaged images or store unless a test puts them there (never the host's).
        setEnv("TESSERA_ANDROID_BUNDLED_DIR", path(QStringLiteral("usr/share/waydroid-extra/images")));
        setEnv("TESSERA_ANDROID_BUNDLED_STORE_APK", path(QStringLiteral("usr/store/F-Droid.apk")));
        QDir(path(QStringLiteral("usr"))).removeRecursively();
        QDir(path(QStringLiteral("images"))).removeRecursively();
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        for (const QString &f : QDir(path(QStringLiteral("apps"))).entryList({QStringLiteral("waydroid.*.desktop")}))
            QFile::remove(path(QStringLiteral("apps/") + f));
    }

private:
    // tessera-android-images is installed: the images and the store APK are part of the system.
    void packagedImages()
    {
        QVERIFY(QDir().mkpath(path(QStringLiteral("usr/share/waydroid-extra/images"))));
        QVERIFY(QDir().mkpath(path(QStringLiteral("usr/store"))));
        QVERIFY(touch(path(QStringLiteral("usr/share/waydroid-extra/images/system.img"))));
        QVERIFY(touch(path(QStringLiteral("usr/share/waydroid-extra/images/vendor.img"))));
        QVERIFY(touch(path(QStringLiteral("usr/store/F-Droid.apk"))));
    }
    // ... and the first boot initialised Waydroid from them (what `waydroid init` writes then).
    void firstBootConfig()
    {
        packagedImages();
        QFile cfg(path(QStringLiteral("var/waydroid.cfg")));
        QVERIFY(cfg.open(QIODevice::WriteOnly));
        cfg.write(QStringLiteral("[waydroid]\narch = arm64\nimages_path = %1\nsystem_ota = None\nvendor_ota = None\n")
                      .arg(path(QStringLiteral("usr/share/waydroid-extra/images"))).toUtf8());
    }

private Q_SLOTS:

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
        // Preinstalled images have no channel; the ones Tessera ships are without Google apps.
        const QString packaged = QStringLiteral("[waydroid]\narch = arm64\nimages_path = /usr/share/waydroid-extra/images\n"
                                                "system_ota = None\nvendor_ota = None\n");
        QCOMPARE(WaydroidBackend::variantFromConfig(packaged), QStringLiteral("vanilla"));
        QCOMPARE(WaydroidBackend::variantFromConfig(QStringLiteral("images_path = /var/lib/waydroid/images\nsystem_ota = None\n")),
                 QString());
    }

    void parsesAppList()
    {
        const QString out = QStringLiteral("[12:00:00] something\nName: F-Droid\npackageName: org.fdroid.fdroid\ncategories:\n"
                                           "\tandroid.intent.category.LAUNCHER\nName: Files\n  packageName: com.android.documentsui  \n");
        QCOMPARE(WaydroidBackend::packagesFromAppList(out),
                 (QStringList{QStringLiteral("org.fdroid.fdroid"), QStringLiteral("com.android.documentsui")}));
        QVERIFY(WaydroidBackend::packagesFromAppList(QStringLiteral("WayDroid session is stopped\n")).isEmpty());
    }

    // The splash's bar: forward only, near the end at the expected time, never full by itself.
    void bootEstimate()
    {
        QCOMPARE(WaydroidBackend::bootPercent(0, 20000), 0);
        int last = 0;
        for (int t = 0; t <= 200000; t += 500) {
            const int p = WaydroidBackend::bootPercent(t, 20000);
            QVERIFY(p >= last);
            QVERIFY(p <= 95);
            last = p;
        }
        QVERIFY(WaydroidBackend::bootPercent(5000, 20000) > 40);
        QVERIFY(WaydroidBackend::bootPercent(20000, 20000) >= 88);
        QCOMPARE(WaydroidBackend::bootPercent(200000, 20000), 95);
        QCOMPARE(WaydroidBackend::bootPercent(1000, 0), 95); // nonsense expectation: no crash
    }

    // Setup from the packaged images: no "download" wording, straight to the container.
    void progressOfABundledSetup()
    {
        WaydroidBackend::SetupProgress p;
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=init variant=vanilla source=bundled")));
        QCOMPARE(p.message, QStringLiteral("Preparing Android"));
        QVERIFY(p.percent >= 30);
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=container")));
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=store")));
        QVERIFY(!p.feed(QStringLiteral("tessera-android-setup: store=ready /usr/share/tessera/android/store/F-Droid.apk")));
        QCOMPARE(p.storeApk, QStringLiteral("/usr/share/tessera/android/store/F-Droid.apk"));
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=done")));
        QCOMPARE(p.percent, 100);
        WaydroidBackend::SetupProgress d;
        QVERIFY(d.feed(QStringLiteral("tessera-android-setup: stage=init variant=gapps source=download")));
        QCOMPARE(d.message, QStringLiteral("Contacting the download server"));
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

    // The whole setup as one bar: what plain waydroid prints (no stage lines for the images).
    void progressOfPlainWaydroid()
    {
        WaydroidBackend::SetupProgress p;
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=init variant=vanilla")));
        QCOMPARE(p.percent, 2);
        QVERIFY(!p.feed(QStringLiteral("[12:00:00] Downloading https://example.invalid/system.zip")));
        QVERIFY(p.feed(QStringLiteral("[Downloading]    0.0 MB/1000.0 MB       0.0 MB/s(approx.) ")));
        QCOMPARE(p.percent, 3);
        QVERIFY(p.feed(QStringLiteral("[Downloading]  500.0 MB/1000.0 MB       2.5 MB/s(approx.) ")));
        QCOMPARE(p.percent, 36);
        QCOMPARE(p.message, QStringLiteral("Downloading Android (500 of 1000 MB)"));
        // The same line again changes nothing (no signal for it).
        QVERIFY(!p.feed(QStringLiteral("[Downloading]  500.0 MB/1000.0 MB       2.5 MB/s(approx.) ")));
        QVERIFY(p.feed(QStringLiteral("[Downloading] 1000.0 MB/1000.0 MB       2.5 MB/s(approx.) ")));
        QCOMPARE(p.percent, 70);
        QVERIFY(p.feed(QStringLiteral("[12:01:00] Validating system image")));
        QCOMPARE(p.message, QStringLiteral("Checking the download"));
        QVERIFY(p.feed(QStringLiteral("[12:01:10] Extracting to /var/lib/waydroid/images")));
        QCOMPARE(p.percent, 71);
        // The counter starting over is the second file: its own part of the bar, never backwards.
        QVERIFY(p.feed(QStringLiteral("[Downloading]  100.0 MB/200.0 MB       2.5 MB/s(approx.) ")));
        QCOMPARE(p.percent, 80);
        QCOMPARE(p.message, QStringLiteral("Downloading device support (100 of 200 MB)"));
        // No line end after waydroid's progress: its next log line continues the same line.
        QVERIFY(p.feed(QStringLiteral("[Downloading]  200.0 MB/200.0 MB       2.5 MB/s(approx.) [12:02:00] Validating vendor image")));
        QCOMPARE(p.percent, 88);
        QCOMPARE(p.message, QStringLiteral("Checking the download"));
        QVERIFY(p.feed(QStringLiteral("[12:02:10] Extracting to /var/lib/waydroid/images")));
        QCOMPARE(p.percent, 89);
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=container")));
        QCOMPARE(p.percent, 92);
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=store")));
        QCOMPARE(p.percent, 95);
        QVERIFY(!p.feed(QStringLiteral("tessera-android-setup: store=ready /var/lib/tessera/android/store/F-Droid.apk")));
        QCOMPARE(p.storeApk, QStringLiteral("/var/lib/tessera/android/store/F-Droid.apk"));
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=done")));
        QCOMPARE(p.percent, 100);
        QVERIFY(p.error.isEmpty());
    }

    // ... and what the download wrapper adds: named images, retries that resume, the reason.
    void progressOfTheWrapper()
    {
        WaydroidBackend::SetupProgress p;
        p.feed(QStringLiteral("tessera-android-setup: stage=init variant=gapps"));
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=download image=system total=1000000000")));
        QCOMPARE(p.percent, 3);
        QVERIFY(p.feed(QStringLiteral("[Downloading] 400.00 MB/1000.00 MB    3.10 MB/s")));
        const int before = p.percent;
        QCOMPARE(before, 29);
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: retry=2/6 the connection stalled")));
        QCOMPARE(p.percent, before);
        QCOMPARE(p.message, QStringLiteral("Connection lost. Trying again (2 of 6)"));
        // The resumed attempt announces the image again and continues from where it was.
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=download image=system total=1000000000")));
        QCOMPARE(p.percent, before);
        QVERIFY(p.feed(QStringLiteral("[Downloading] 450.00 MB/1000.00 MB    3.10 MB/s")));
        QCOMPARE(p.percent, 33);
        QVERIFY(p.feed(QStringLiteral("tessera-android-setup: stage=download image=vendor total=200000000")));
        QCOMPARE(p.percent, 72);
        QVERIFY(p.feed(QStringLiteral("[Downloading] 200.00 MB/200.00 MB    done")));
        QCOMPARE(p.percent, 88);
        // No Content-Length: megabytes without a fraction, the bar stays.
        WaydroidBackend::SetupProgress q;
        QVERIFY(q.feed(QStringLiteral("[Downloading] 12.00 MB/0.00 MB    1.00 MB/s")));
        QCOMPARE(q.percent, 3);
        QCOMPARE(q.message, QStringLiteral("Downloading Android (12 MB)"));

        QVERIFY(!p.feed(QStringLiteral("tessera-android-setup: detail=Download failed: the connection stalled")));
        QVERIFY(!p.feed(QStringLiteral("tessera-android-setup: error=4 Download failed: the connection stalled")));
        QCOMPARE(WaydroidBackend::setupFailureText(4, true, p), QStringLiteral("Download failed: the connection stalled"));
        QVERIFY(!p.feed(QStringLiteral("tessera-android-setup: store=failed could not download the app store")));
        QCOMPARE(p.storeError, QStringLiteral("could not download the app store"));
        QVERIFY(p.storeApk.isEmpty());
    }

    void failureTexts()
    {
        WaydroidBackend::SetupProgress p;
        QCOMPARE(WaydroidBackend::setupFailureText(126, true, p), QStringLiteral("Authorisation was cancelled"));
        QCOMPARE(WaydroidBackend::setupFailureText(127, true, p), QStringLiteral("Not authorised to set up Android"));
        QCOMPARE(WaydroidBackend::setupFailureText(-1, false, p), QStringLiteral("Could not run the setup helper"));
        QCOMPARE(WaydroidBackend::setupFailureText(9, false, p), QStringLiteral("Setup failed (exit 9)"));
        // waydroid's own reason beats the helper's "waydroid init failed".
        p.feed(QStringLiteral("[12:00:00] ERROR: lxc is not happy"));
        p.feed(QStringLiteral("tessera-android-setup: error=4 waydroid init failed"));
        QCOMPARE(WaydroidBackend::setupFailureText(4, true, p), QStringLiteral("lxc is not happy"));
    }

    // "Stuck at 2 %": progress that ends in a carriage return and no line end must move the bar
    // while the helper is still running, not when it exits.
    void progressArrivesWhileTheHelperRuns()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        qputenv("FAKE_SETUP_MODE", "packaged");
        // The pause grows with the wait below, so emulation cannot turn "while it runs" into "at the end".
        qputenv("FAKE_SETUP_PAUSE", QByteArray::number(2 * Session::instance()->timeoutScale()));
        WaydroidBackend b;
        QSignalSpy progress(&b, &AndroidBackend::setupProgress);
        b.setup(QStringLiteral("vanilla"));
        // 0 Preparing, 2 Contacting, then the first megabytes: within the helper's 2 s pause.
        QTRY_VERIFY_WITH_TIMEOUT(progress.count() >= 3, 1500 * Session::instance()->timeoutScale());
        QCOMPARE(b.state(), QStringLiteral("installing"));
        QCOMPARE(progress.at(2).at(0).toInt(), 9);
        QCOMPARE(progress.at(2).at(1).toString(), QStringLiteral("Downloading Android (100 of 1000 MB)"));
        QTRY_COMPARE_WITH_TIMEOUT(b.state(), QStringLiteral("stopped"), 5000 + 3000 * Session::instance()->timeoutScale());
        QList<int> percents;
        for (const auto &args : progress)
            percents << args.at(0).toInt();
        QCOMPARE(percents, QList<int>({0, 2, 9, 70, 71, 88, 92, 95, 100, 100}));
        QVERIFY(std::is_sorted(percents.cbegin(), percents.cend()));
    }

    void silentHelperTimesOut()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        qputenv("FAKE_SETUP_MODE", "hang");
        qputenv("TESSERA_ANDROID_SETUP_STALL_MS", "400");
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("Android setup failed: Android setup stopped responding")));
        WaydroidBackend b;
        b.setup(QStringLiteral("vanilla"));
        QCOMPARE(b.state(), QStringLiteral("installing"));
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QVERIFY(b.errorMessage().startsWith(u"Android setup stopped responding"));
        // Not stuck: the next attempt runs.
        qputenv("FAKE_SETUP_MODE", "packaged");
        qunsetenv("TESSERA_ANDROID_SETUP_STALL_MS");
        b.setup(QStringLiteral("vanilla"));
        QCOMPARE(b.state(), QStringLiteral("installing"));
        QTRY_COMPARE(b.state(), QStringLiteral("stopped"));
    }

    void failureSaysWhy()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        qputenv("FAKE_SETUP_MODE", "offline");
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("Android setup failed: Could not reach")));
        WaydroidBackend b;
        b.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QCOMPARE(b.errorMessage(),
                 QStringLiteral("Could not reach the Android download server. Check the internet connection."));

        qputenv("FAKE_SETUP_MODE", "unexplained");
        QTest::ignoreMessage(QtWarningMsg, "Android setup failed: lxc is not happy");
        b.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(b.state(), QStringLiteral("installing"));
        QTRY_COMPARE(b.state(), QStringLiteral("error"));
        QCOMPARE(b.errorMessage(), QStringLiteral("lxc is not happy"));
    }

    // After a setup the service starts Android and installs the store the helper fetched; the
    // entry carries Tessera's artwork, not the app's icon.
    void storeIsInstalledAfterSetup()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        qputenv("FAKE_SETUP_MODE", "packaged");
        setEnv("FAKE_STORE_APK", path(QStringLiteral("store/F-Droid.apk")));
        AndroidService svc(new WaydroidBackend);
        svc.setIdleStopMs(0);
        QCOMPARE(svc.state(), QStringLiteral("not-installed"));
        QVERIFY(!svc.installStore()); // nothing to install into
        QSignalSpy finished(&svc, &AndroidService::operationFinished);
        QVERIFY(svc.setup(QStringLiteral("vanilla")));
        QTRY_COMPARE(svc.state(), QStringLiteral("running"));
        QTRY_COMPARE(svc.storeState(), QStringLiteral("installed"));
        QCOMPARE(finished.count(), 1);
        QCOMPARE(finished.at(0).at(0).toString(), QStringLiteral("store"));
        QVERIFY(finished.at(0).at(2).toBool());
        QVERIFY(calls().contains(u"app install " + path(QStringLiteral("store/F-Droid.apk"))));
        QTRY_COMPARE(svc.appCount(), 1);
        const QVariantMap store = svc.app(AndroidService::storePackage());
        QCOMPARE(store.value(QStringLiteral("label")).toString(), QStringLiteral("F-Droid"));
        QCOMPARE(store.value(QStringLiteral("icon")).toString(), QStringLiteral(":/qt/qml/Tessera/Android/assets/store.svg"));
        QVERIFY(QFile::exists(store.value(QStringLiteral("icon")).toString()));
        // Once is enough: a later session start does not install it again.
        svc.stopSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
        QFile::remove(path(QStringLiteral("state/calls.log")));
        svc.startSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("running"));
        QTest::qWait(200);
        QVERIFY(!calls().contains(u"app install"));
        svc.stopSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
    }

    // The helper could not fetch the store: Android is set up all the same, nothing is installed.
    void setupWithoutStore()
    {
        QFile::remove(path(QStringLiteral("var/waydroid.cfg")));
        qputenv("FAKE_SETUP_MODE", "packaged");
        qputenv("FAKE_STORE_FAIL", "1");
        QTest::ignoreMessage(QtWarningMsg, "app store not fetched: could not download the app store");
        AndroidService svc(new WaydroidBackend);
        QVERIFY(svc.setup(QStringLiteral("vanilla")));
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
        QTest::qWait(100);
        QCOMPARE(svc.state(), QStringLiteral("stopped")); // no session started for nothing
        QCOMPARE(svc.storeState(), QString());
        QVERIFY(!calls().contains(u"app install"));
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

    // ---------------------------------------------------------------- packaged images

    // What a phone looks like after its first boot: Waydroid initialised from the packaged images
    // (no download, nothing for the user to do), Android not running, F-Droid on the home screen.
    // Opening it boots Android, installs the packaged APK, then opens it.
    void firstBootIsReadyWithoutADownload()
    {
        firstBootConfig();
        AndroidService svc(new WaydroidBackend);
        svc.setIdleStopMs(0);
        QCOMPARE(svc.state(), QStringLiteral("stopped"));
        QCOMPARE(svc.variant(), QStringLiteral("vanilla"));
        QVERIFY(svc.installed());
        QVERIFY(svc.bundled());
        QVERIFY(svc.enabled());
        QCOMPARE(svc.backend()->storeApk(), path(QStringLiteral("usr/store/F-Droid.apk")));
        // The store's launcher is there before Android ever ran.
        QTRY_COMPARE(svc.appCount(), 1);
        const QString launcher = path(QStringLiteral("apps/waydroid.org.fdroid.fdroid.desktop"));
        QVERIFY(QFile::exists(launcher));
        const QVariantMap store = svc.app(AndroidService::storePackage());
        QCOMPARE(store.value(QStringLiteral("label")).toString(), QStringLiteral("F-Droid"));
        QCOMPARE(store.value(QStringLiteral("icon")).toString(), QStringLiteral(":/qt/qml/Tessera/Android/assets/store.svg"));
        // Nothing runs and nothing was set up or downloaded for it.
        QTest::qWait(150);
        QCOMPARE(svc.state(), QStringLiteral("stopped"));
        QVERIFY(!calls().contains(u"session start"));
        QVERIFY(!calls().contains(u"helper"));
        QCOMPARE(svc.storeState(), QString());

        // Android does not have the app yet, whatever the launcher list says.
        bool answered = false, there = true;
        svc.backend()->queryPackage(AndroidService::storePackage(), [&](bool installed) {
            answered = true;
            there = installed;
        });
        QTRY_VERIFY(answered);
        QVERIFY(!there);
        QFile::remove(path(QStringLiteral("state/calls.log")));

        QSignalSpy progress(&svc, &AndroidService::startProgressChanged);
        svc.launchApp(AndroidService::storePackage());
        QCOMPARE(svc.state(), QStringLiteral("starting"));
        QCOMPARE(svc.pendingLaunch(), AndroidService::storePackage());
        QCOMPARE(svc.startMessage(), QStringLiteral("Starting Android…"));
        QTRY_COMPARE(svc.state(), QStringLiteral("running"));
        QVERIFY(progress.count() >= 2);
        QCOMPARE(svc.startPercent(), 100);
        svc.backend()->queryPackage(AndroidService::storePackage(), [&](bool installed) {
            answered = true;
            there = installed;
        });
        QTRY_COMPARE(svc.storeState(), QStringLiteral("installed"));
        QVERIFY(answered);
        QVERIFY(!there);
        const QString install = u"app install " + path(QStringLiteral("usr/store/F-Droid.apk"));
        QTRY_VERIFY(calls().contains(u"app launch org.fdroid.fdroid"));
        const QString log = calls();
        QVERIFY(log.contains(install));
        QVERIFY(log.indexOf(install) < log.indexOf(u"app launch org.fdroid.fdroid"));
        QCOMPARE(log.count(u"app launch org.fdroid.fdroid"), 1); // not before it was installed
        there = false;
        svc.backend()->queryPackage(AndroidService::storePackage(), [&](bool installed) { there = installed; });
        QTRY_VERIFY(there);

        // The next session neither installs nor asks again.
        svc.cancelPendingLaunch();
        svc.stopSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
        QFile::remove(path(QStringLiteral("state/calls.log")));
        svc.launchApp(AndroidService::storePackage());
        QTRY_COMPARE(svc.state(), QStringLiteral("running"));
        QTRY_VERIFY(calls().contains(u"app launch org.fdroid.fdroid"));
        QVERIFY(!calls().contains(u"app install"));
        svc.cancelPendingLaunch();
        svc.stopSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
    }

    // The first-boot unit did not run (or failed): the shell runs the same offline setup by itself
    // at session start, once, and does not boot Android for it.
    void setsItselfUpFromPackagedImages()
    {
        packagedImages();
        qputenv("FAKE_SETUP_MODE", "bundled");
        AndroidService svc(new WaydroidBackend);
        svc.setIdleStopMs(0);
        QCOMPARE(svc.state(), QStringLiteral("not-installed"));
        QVERIFY(svc.bundled());
        QSignalSpy progress(&svc, &AndroidService::setupProgress);
        QTRY_COMPARE(svc.state(), QStringLiteral("installing"));
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
        QCOMPARE(svc.variant(), QStringLiteral("vanilla"));
        QVERIFY(calls().contains(u"helper vanilla"));
        bool preparing = false;
        for (const auto &p : progress)
            preparing = preparing || p.at(1).toString() == u"Preparing Android";
        QVERIFY(preparing);
        QTRY_VERIFY(QFile::exists(path(QStringLiteral("apps/waydroid.org.fdroid.fdroid.desktop"))));
        QTest::qWait(150);
        QCOMPARE(svc.state(), QStringLiteral("stopped"));
        QVERIFY(!calls().contains(u"session start"));
        QCOMPARE(calls().count(u"helper"), 1);
    }

    // Without the package nothing sets itself up: that would be a download nobody asked for.
    void noSelfSetupWithoutPackagedImages()
    {
        qputenv("FAKE_SETUP_MODE", "bundled");
        AndroidService svc(new WaydroidBackend);
        QVERIFY(!svc.bundled());
        QTest::qWait(150);
        QCOMPARE(svc.state(), QStringLiteral("not-installed"));
        QVERIFY(!calls().contains(u"helper"));
        QVERIFY(!QFile::exists(path(QStringLiteral("apps/waydroid.org.fdroid.fdroid.desktop"))));
    }

    // Turned off in Settings: set up, but nothing starts, and nothing sets itself up either.
    void turnedOffStartsNothing()
    {
        firstBootConfig();
        AndroidService svc(new WaydroidBackend);
        svc.setIdleStopMs(0);
        QSignalSpy failed(&svc, &AndroidService::launchFailed);
        svc.setEnabled(false);
        QCOMPARE(svc.statusText(), QStringLiteral("Android apps are turned off"));
        svc.launchApp(AndroidService::storePackage());
        QCOMPARE(failed.count(), 1);
        QCOMPARE(failed.at(0).at(1).toString(), AndroidService::disabledText());
        svc.startSession();
        Result r;
        svc.installApk(path(QStringLiteral("Maps.apk")), r.done());
        QVERIFY(r.called);
        QVERIFY(!r.ok);
        QTest::qWait(100);
        QCOMPARE(svc.state(), QStringLiteral("stopped"));
        QVERIFY(!calls().contains(u"session start"));
        // On again: it works.
        svc.setEnabled(true);
        svc.startSession();
        QTRY_COMPARE(svc.state(), QStringLiteral("running"));
        // Turning it off stops the session that runs.
        svc.setEnabled(false);
        QTRY_COMPARE(svc.state(), QStringLiteral("stopped"));
        QTRY_VERIFY_WITH_TIMEOUT(calls().contains(u"session stop"), 20000);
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
