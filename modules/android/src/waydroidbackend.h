// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QPointer>
#include <QProcess>
#include <QTimer>

#include "androidbackend.h"

class QDBusServiceWatcher;
class QFileSystemWatcher;

// Waydroid through its CLI and D-Bus names (docs/specs/android.md sections 3-6).
//
// Environment overrides (tests, unusual installs):
//   TESSERA_WAYDROID_BIN            waydroid executable (default: found in PATH)
//   TESSERA_ANDROID_DEV_DIR         where binder device nodes live (default /dev)
//   TESSERA_WAYDROID_CFG            waydroid.cfg (default /var/lib/waydroid/waydroid.cfg)
//   TESSERA_ANDROID_APPS_DIR        launcher directory (default $XDG_DATA_HOME/applications)
//   TESSERA_ANDROID_SETUP_HELPER    privileged helper (default /usr/libexec/tessera/tessera-android-setup)
//   TESSERA_ANDROID_PKEXEC          privilege wrapper (default pkexec; empty runs the helper directly)
//   TESSERA_ANDROID_CONTAINER_CHECK 0 skips the id.waydro.Container check before starting
//   TESSERA_ANDROID_START_TIMEOUT_MS boot timeout (default 180000)
//   TESSERA_ANDROID_SETUP_STALL_MS  setup helper silent for this long = failed (default 600000)
//   TESSERA_ANDROID_STORE_APK       the app store APK the helper leaves
//                                   (default /var/lib/tessera/android/store/F-Droid.apk)
//   TESSERA_ANDROID_BUNDLED_STORE_APK the app store APK of tessera-android-images
//                                   (default /usr/share/tessera/android/store/F-Droid.apk)
//   TESSERA_ANDROID_BUNDLED_DIR     the packaged Android images
//                                   (default /usr/share/waydroid-extra/images)
//   TESSERA_ANDROID_BOOT_MS         how long Android is expected to boot, for the progress
//                                   estimate (default: the last boot, else 30000)
class WaydroidBackend : public AndroidBackend
{
    Q_OBJECT

public:
    explicit WaydroidBackend(QObject *parent = nullptr);
    ~WaydroidBackend() override;

    void probe() override;
    void setup(const QString &variant) override;
    void startSession() override;
    void stopSession() override;
    void launchApp(const QString &packageName) override;
    void installApk(const QString &path, Done done) override;
    void removeApp(const QString &packageName, Done done) override;
    void shutdown() override;
    QString storeApk() const override;
    bool bundledImages() const override;
    void queryPackage(const QString &packageName, std::function<void(bool installed)> done) override;
    void ensureLauncher(const QString &packageName, const QString &label) override;

    // ---- pure helpers (unit tested) ----
    // "vanilla" | "gapps" | "" from waydroid.cfg text: the system_ota channel, or "vanilla" for
    // preinstalled images (images_path .../waydroid-extra/images, system_ota None): Tessera only
    // ships the variant without Google apps.
    static QString variantFromConfig(const QString &cfgText);
    // Packages in `waydroid app list` output ("packageName: org.fdroid.fdroid" lines).
    static QStringList packagesFromAppList(const QString &output);
    // Boot progress estimate: 0..95 after `elapsedMs` of a boot expected to take `expectedMs`
    // (about 90 at the expected time, then creeping; never 100 before Android answers).
    static int bootPercent(qint64 elapsedMs, int expectedMs);
    // [waydroid] images_path from waydroid.cfg text ("" if missing).
    static QString imagesPathFromConfig(const QString &cfgText);
    // `waydroid status` output -> {"Session": "RUNNING", "Container": "FROZEN", ...}.
    static QHash<QString, QString> parseStatus(const QString &output);
    // One stdout line of the setup helper. Returns true for PROGRESS/ERROR lines.
    struct SetupLine {
        bool progress = false;
        bool error = false;
        int percent = -1;
        QString message;
    };
    static SetupLine parseSetupLine(const QString &line);
    // The whole setup as one 0..100 bar that only moves forward, from the helper's output lines
    // (packaging/android/tessera-android-setup): the system image is 3..70 %, the vendor image
    // 72..88 %, then the container (92), the app store (95) and done (100). Also keeps the reason
    // of a failure and what the helper said about the app store.
    class SetupProgress
    {
    public:
        // One output line (no line end). True when percent or message changed.
        bool feed(const QString &line);
        int percent = 0;
        QString message;
        QString error;      // "error=<code> <message>" / "ERROR <message>"
        QString detail;     // waydroid's own "ERROR: ..." line, the wrapper's detail= line
        QString storeApk;   // "store=ready <path>"
        QString storeError; // "store=failed <reason>"

    private:
        bool set(int percent, const QString &message);
        int m_image = -1;         // 0 system, 1 vendor
        double m_lastDone = -1;
        bool m_explicitStages = false;
    };
    // What to tell the user when the helper failed with `code` (the helper's message, else a
    // sentence for the exit code).
    static QString setupFailureText(int code, bool viaPkexec, const SetupProgress &progress);
    // Launchers "waydroid.<package>.desktop" in `dir` (NoDisplay and the full-UI entry skipped).
    static QList<AndroidApp> scanApps(const QString &dir);
    static bool isPackageName(const QString &name);

    // Effective locations (env overrides applied).
    QString waydroidBin() const { return m_bin; }
    QString appsDir() const { return m_appsDir; }

private:
    QProcess *runCli(const QStringList &args, std::function<void(int exitCode, const QString &output)> done,
                     int timeoutMs = 60000);
    void onSessionOutput();
    void onSessionFinished(int exitCode);
    void pollReady();
    void becomeRunning();
    void enterStarting();
    void rescanApps();
    void checkMultiWindow();
    bool containerServiceUp() const;
    QString unsupportedReason() const;
    QString lastLine(const QString &text) const;

    QString m_bin;
    QString m_devDir;
    QString m_cfgPath;
    QString m_appsDir;
    QString m_helper;
    QString m_pkexec;
    bool m_checkContainer = true;
    int m_startTimeoutMs = 180000;

    QPointer<QProcess> m_session;      // our `waydroid session start`
    QString m_sessionTail;              // last output line of it
    QByteArray m_sessionBuf;
    bool m_stopRequested = false;
    bool m_sessionOnBus = false;
    QPointer<QProcess> m_setup;
    QByteArray m_setupBuf;
    SetupProgress m_setupProgress;
    QTimer m_setupStall;
    QTimer m_setupFlush;
    int m_setupStallMs = 600000;
    QString m_storeApk;
    QString m_bundledStoreApk;
    QString m_bundledDir;
    QElapsedTimer m_bootClock;
    QTimer m_bootTick;
    int m_expectedBootMs = 30000;
    QString m_bootMessage;
    QString bootTimeFile() const;
    void finishSetup(int code, const QString &forcedError = QString());
    bool m_setupViaPkexec = false;
    QPointer<QProcess> m_probeProc;
    QTimer m_pollTimer;
    QTimer m_startTimeout;
    QTimer m_stopKill;
    QTimer m_rescanTimer;
    QDBusServiceWatcher *m_sessionWatcher = nullptr;
    QFileSystemWatcher *m_appsWatcher = nullptr;
};
