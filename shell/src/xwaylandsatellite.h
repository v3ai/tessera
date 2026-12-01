// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QStringList>

class QProcess;
class QSocketNotifier;

// X11 apps through xwayland-satellite, started on demand.
//
// At startup tessera claims a free X display :N the way an X server does (lock
// file /tmp/.X<N>-lock, listening sockets /tmp/.X11-unix/X<N> and the abstract
// @/tmp/.X11-unix/X<N>) and exports it (TESSERA_X11_DISPLAY for the app launcher,
// DISPLAY for D-Bus/systemd activated apps). Nothing else runs until an X11
// client connects: then `xwayland-satellite :N -listenfd <a> -listenfd <b>` is
// spawned on our Wayland socket with both listening sockets; it hands them to
// Xwayland, which accepts the waiting client. Satellite maps every X11 toplevel
// as an ordinary xdg_toplevel, so X11 windows are app windows like any other
// (AppWindowModel, switcher, focus, close). When satellite exits, tessera
// watches the sockets again and the next X11 client starts it anew.
//
// Enabled for the compositor when the satellite binary is found
// (TESSERA_XWAYLAND_SATELLITE=<path>, else xwayland-satellite in PATH);
// TESSERA_XWAYLAND=0 turns it off. Never in mock runs unless TESSERA_XWAYLAND=1.
class XWaylandSatellite : public QObject
{
    Q_OBJECT
public:
    explicit XWaylandSatellite(QObject *parent = nullptr);
    ~XWaylandSatellite() override;

    // Where sockets and lock files go (tests use a private dir; defaults: /tmp).
    void setSocketDir(const QString &dir) { m_socketDir = dir; }  // holds X<N>
    void setLockDir(const QString &dir) { m_lockDir = dir; }      // holds .X<N>-lock
    void setAbstractSockets(bool on) { m_abstract = on; }
    void setFirstDisplay(int n) { m_firstDisplay = n; }
    void setProgram(const QString &program) { m_program = program; }
    void setEnvironment(const QStringList &env) { m_env = env; }

    // Claim a display and start listening. False if no display could be claimed.
    bool start();
    void stop();

    int displayNumber() const { return m_display; }
    QString display() const { return m_display < 0 ? QString() : QStringLiteral(":%1").arg(m_display); }
    QString program() const { return m_program; }
    bool running() const;
    qint64 pid() const;
    int listenFd(int i) const { return i >= 0 && i < 2 ? m_fds[i] : -1; }

    // The satellite binary to use, or empty: TESSERA_XWAYLAND_SATELLITE, else PATH.
    static QString findProgram();
    // Whether tessera should offer X11 at all (see the class comment).
    static bool wanted(bool mock);

Q_SIGNALS:
    void started(qint64 pid);
    void finished(int exitCode);

private:
    bool claim(int n);
    void release();
    void arm(bool on);
    void spawn();

    QString m_socketDir = QStringLiteral("/tmp/.X11-unix");
    QString m_lockDir = QStringLiteral("/tmp");
    bool m_abstract = true;
    int m_firstDisplay = 0;
    QString m_program;
    QStringList m_env;
    int m_display = -1;
    int m_fds[2] = {-1, -1};
    QString m_socketPath;
    QString m_lockPath;
    QSocketNotifier *m_notifiers[2] = {nullptr, nullptr};
    QPointer<QProcess> m_process;
    QElapsedTimer m_clock;
    int m_quickExits = 0;
};
