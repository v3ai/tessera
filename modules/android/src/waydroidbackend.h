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

    // ---- pure helpers (unit tested) ----
    // "vanilla" | "gapps" | "" from waydroid.cfg text (system_ota channel).
    static QString variantFromConfig(const QString &cfgText);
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
    QString m_setupError;
    QPointer<QProcess> m_probeProc;
    QTimer m_pollTimer;
    QTimer m_startTimeout;
    QTimer m_stopKill;
    QTimer m_rescanTimer;
    QDBusServiceWatcher *m_sessionWatcher = nullptr;
    QFileSystemWatcher *m_appsWatcher = nullptr;
};
