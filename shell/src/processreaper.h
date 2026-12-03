// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <functional>

class AppWindowModel;

// An app whose last window is gone must not live on in the background (device
// bug W5: Camera kept the sensor streaming through softisp, ~50 % of a core, after
// it was swiped away; 9 shell-launched apps stayed resident).
//
// AppWindowModel::close() (switcher swipe-away) asks the client to close and only
// kills a client that keeps its window. This covers the other half: when the last
// window of a client process disappears and the process is still running
// `graceMs` later (3 s), it gets SIGTERM, then SIGKILL after another `graceMs`.
// A new window of the same process in the meantime cancels it.
//
// Never touched: the shell itself, processes marked exempt (xwayland-satellite
// serves every X11 app from one pid), pids <= 1, and a pid that was reused by a
// different process (start time recorded at window creation is compared before
// every signal).
//
// Also never touched: a client the window model calls shared, and a process in
// another PID namespace. Both are Waydroid's display service (Android's hardware
// composer): one process inside the container that owns every Android window and
// runs under the session user's uid, so our signals reach it. When the last
// Android window closed, the reaper used to end it, which restarts Android's
// display stack and takes every running Android app with it, again and again
// (0.3.7). Checked when the window goes and again before each signal.
class ProcessReaper : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int graceMs READ graceMs WRITE setGraceMs NOTIFY graceMsChanged)
public:
    explicit ProcessReaper(AppWindowModel *model, QObject *parent = nullptr);

    int graceMs() const { return m_graceMs; }
    void setGraceMs(int ms);

    void setExempt(qint64 pid, bool exempt);
    bool isExempt(qint64 pid) const { return m_exempt.contains(pid); }
    // Pending reaps (tests).
    bool isPending(qint64 pid) const { return m_pending.contains(pid); }

    // Process start time (clock ticks since boot, /proc/<pid>/stat field 22), 0 if
    // the process does not exist.
    static quint64 startTime(qint64 pid);

    // Tests: replaces kill(2). Returns 0 on success like kill().
    using Killer = std::function<int(qint64 pid, int signal)>;
    void setKiller(Killer killer) { m_killer = std::move(killer); }
    // Tests: replaces the "is this process ours to end?" check (shared client or in a container).
    using Protector = std::function<bool(qint64 pid)>;
    void setProtector(Protector protector) { m_protector = std::move(protector); }
    // A shared client (window model) or a process in another PID namespace.
    bool isProtected(qint64 pid) const;

    // Track/forget windows directly (the model signals call these).
    void windowAdded(int windowId, qint64 pid);
    void windowRemoved(int windowId);

Q_SIGNALS:
    void graceMsChanged();
    void signalled(qint64 pid, int signal);

private:
    void schedule(qint64 pid, quint64 started);
    int sendSignal(qint64 pid, int signal);

    AppWindowModel *m_model = nullptr;
    int m_graceMs = 3000;
    QHash<int, qint64> m_windowPid;
    QHash<qint64, quint64> m_started;
    QSet<qint64> m_exempt;
    QHash<qint64, int> m_pending; // pid -> generation, so a stale timer is ignored
    int m_generation = 0;
    Killer m_killer;
    Protector m_protector;
};
