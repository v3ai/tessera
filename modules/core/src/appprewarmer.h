// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <functional>

class QSocketNotifier;

// Keeps one prewarmed app host (tessera-apphost, apps/kit/runner/README.md) idle in the
// background and turns it into the next first-party app that is launched, so the app shows its
// first frame without paying for process start, dynamic linking, QGuiApplication, the Wayland
// connection, the QML engine, the Kit module, fonts and the GL driver again.
//
//   shell start ──(startDelayMs)──> spawn host ── idle ──> launch(): one JSON line down its
//   control socket, the host becomes the app (same pid) ──(respawnDelayMs)──> spawn the next
//
// What stays as with a plain exec:
//   * one process per app: the host that takes a launch *is* the app from then on (own pid,
//     /proc comm and cmdline, app_id, oom_score_adj 200, own session, cwd = home). Nothing is
//     shared between apps but read-only file mappings; a crash takes down one app only.
//   * the environment: a host is started with the environment a Kit app gets. If that has
//     changed by the time of a launch (safe area, a variable the shell exported), the host is
//     discarded and the app is exec'd as before.
//   * privileges: the host runs as the session user like every app. It accepts exactly one
//     message, only from the socket it inherited from the shell, and only loads an installed
//     app module by name (TesseraApp.<Name>).
//   * the fallback: no host program, no idle host, a dead host or a failed write all return -1
//     and AppModel starts the Exec line itself. Three hosts in a row that die before they are
//     used turn prewarming off for the session.
//
// Off in mock mode and in tests unless enabled explicitly; TESSERA_APP_PREWARM=0 turns it off
// in the shell, TESSERA_APPHOST=<path> names the host program.
class AppPrewarmer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // A host is running and has not been used yet.
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    static AppPrewarmer *instance();
    explicit AppPrewarmer(QObject *parent = nullptr);
    ~AppPrewarmer() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    bool ready() const { return m_pid > 0; }
    qint64 sparePid() const { return m_pid; }

    // The host program and the environment to start it with; both are asked again at every
    // spawn and launch (AppModel installs them).
    void setProgramProvider(std::function<QString()> provider) { m_program = std::move(provider); }
    void setEnvironmentProvider(std::function<QStringList()> provider) { m_environment = std::move(provider); }

    int startDelayMs() const { return m_startDelayMs; }
    void setStartDelayMs(int ms) { m_startDelayMs = ms; }
    int respawnDelayMs() const { return m_respawnDelayMs; }
    void setRespawnDelayMs(int ms) { m_respawnDelayMs = ms; }

    // Hand `message` ({module, desktopId, title, argv}) to the idle host. Returns the pid of the
    // process that is now starting the app, or -1: start it the normal way.
    qint64 launch(const QJsonObject &message);
    // Start a host now (tests; normally the timers do).
    bool spawnNow();
    // End the idle host (it is also ended with the shell: its control socket closes).
    void discard();
    // Memory is short (AppSuspender): give the idle host up and make none until this is false.
    bool suspended() const { return m_suspended; }
    void setSuspended(bool on);

Q_SIGNALS:
    void enabledChanged();
    void readyChanged();
    // An idle host went away without being used.
    void spareLost(qint64 pid);

private:
    void schedule(int ms);
    void closeControl();

    bool m_enabled = false;
    std::function<QString()> m_program;
    std::function<QStringList()> m_environment;
    QStringList m_spareEnvironment;
    qint64 m_pid = -1;
    int m_fd = -1;
    QSocketNotifier *m_notifier = nullptr;
    QTimer m_timer;
    int m_startDelayMs = 5000;
    int m_respawnDelayMs = 3000;
    int m_failures = 0;
    bool m_suspended = false;
};
