// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <functional>

class AppModel;
class AppWindowModel;

// What happens to apps nobody is looking at.
//
// Apps stay alive while they have a card in the switcher, so going back to one is a window
// activation, not a launch. This keeps that cheap:
//
// 1. Freezing. An app that opted in (.desktop X-Tessera-Suspend=true, tessera_add_app
//    SUSPEND_IN_BACKGROUND) and has been out of sight for `freezeDelayMs` (30 s) is stopped
//    (SIGSTOP): no timers, no wakeups, no CPU, its memory free to be swapped out (zram). It
//    is continued (SIGCONT) the moment it is needed again:
//      * its window becomes the active one (or the screen is unlocked over it),
//      * the app switcher opens (cards may be closed or picked: every app runs again),
//      * the app is launched again (a URL or desktop action a second process forwards to it),
//      * a close of one of its windows is requested, or its window goes away.
//    "Out of sight" = not the active window, or the screen is locked or off. Never frozen:
//    apps without the key (music, phone, clock, messages, files: they work in the background),
//    non-Kit apps, clients sharing one process (X11 through xwayland-satellite, containers), a
//    process that holds an idle inhibitor, the shell itself. A pid is checked against the
//    process start time recorded when its window appeared before every signal.
//
// 2. Memory pressure. Every `memoryCheckMs` (10 s) while at least one app is in the
//    background, MemAvailable is compared with `lowMemoryKb` (default: 12 % of MemTotal, at
//    least 256 MB). Below it the least recently used background app is closed (continued
//    first; the usual close path, so it can save its state; SIGKILL when it is below half the
//    limit, where waiting for a slow app is not an option), one per check, never the app on
//    screen and never one of the newest `keepRecent` (2). The prewarmed app host is given up
//    first and not made again until memory is back above the limit.
//
// TESSERA_APP_FREEZE=0 turns freezing off, TESSERA_APP_FREEZE_MS sets the delay,
// TESSERA_APP_LOWMEM_KB the limit (0 = no memory policy).
class AppSuspender : public QObject
{
    Q_OBJECT
public:
    AppSuspender(AppWindowModel *windows, AppModel *apps, QObject *parent = nullptr);
    ~AppSuspender() override;

    bool freezing() const { return m_freezing; }
    void setFreezing(bool on);
    int freezeDelayMs() const { return m_freezeDelayMs; }
    void setFreezeDelayMs(int ms);
    qint64 lowMemoryKb() const { return m_lowMemoryKb; }
    void setLowMemoryKb(qint64 kb) { m_lowMemoryKb = kb; }
    int memoryCheckMs() const { return m_memoryTimer.interval(); }
    void setMemoryCheckMs(int ms) { m_memoryTimer.setInterval(ms); }
    int keepRecent() const { return m_keepRecent; }
    void setKeepRecent(int n) { m_keepRecent = n; }

    bool isFrozen(qint64 pid) const { return m_frozen.contains(pid); }
    int frozenCount() const { return int(m_frozen.size()); }
    // Continue every frozen app now.
    void thawAll();
    // Re-read the window list and the shell state (called by the signals; tests call it too).
    void evaluate();
    // Continue the processes of this app (it was launched again).
    void thawApp(const QString &appId);
    // One memory check now. Returns the window it asked to close, -1 if none.
    int checkMemory();

    // Tests: replace kill(2) (0 = success) and the reading of /proc/meminfo (MemAvailable kB).
    using Signaller = std::function<int(qint64 pid, int signal)>;
    void setSignaller(Signaller s) { m_signaller = std::move(s); }
    using MemoryReader = std::function<qint64()>;
    void setMemoryReader(MemoryReader r) { m_memoryReader = std::move(r); }

    // The windows as this class sees them, most recently used first. Tests replace the reading
    // of AppWindowModel (and the close) to drive the policy without clients.
    struct Win {
        int id = -1;
        int root = -1;       // id of the app's main window (itself, or the parent of a dialog)
        qint64 pid = 0;
        QString appId;
        bool suspendable = false; // opted in, a Kit app, its own process, not a mock window
        bool mock = false;
    };
    struct Windows {
        int activeRoot = -1;
        QList<Win> list;
    };
    using Lister = std::function<Windows()>;
    void setLister(Lister l) { m_lister = std::move(l); }
    using Closer = std::function<void(int windowId)>;
    void setCloser(Closer c) { m_closer = std::move(c); }

    static qint64 memInfoKb(const char *key);

Q_SIGNALS:
    void frozen(qint64 pid);
    void thawed(qint64 pid);
    // Memory pressure closed this window (appId for the log and tests).
    void trimmed(int windowId, const QString &appId);

private:
    struct Proc {
        quint64 started = 0;
        qint64 hiddenSince = -1; // m_clock ms, -1 = in sight
    };
    Windows windows() const;
    bool sameProcess(qint64 pid) const;
    void freeze(qint64 pid);
    void thaw(qint64 pid);
    int sendSignal(qint64 pid, int signal);

    AppWindowModel *m_windows = nullptr;
    AppModel *m_apps = nullptr;
    bool m_freezing = true;
    int m_freezeDelayMs = 30000;
    qint64 m_lowMemoryKb = 0;
    int m_keepRecent = 2;
    bool m_lowMemory = false;
    QHash<qint64, Proc> m_procs;
    QSet<qint64> m_frozen;
    QTimer m_freezeTimer;
    QTimer m_memoryTimer;
    QElapsedTimer m_clock;
    Signaller m_signaller;
    MemoryReader m_memoryReader;
    Lister m_lister;
    Closer m_closer;
};
