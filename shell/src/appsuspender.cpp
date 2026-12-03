// SPDX-License-Identifier: GPL-3.0-or-later
#include "appsuspender.h"

#include "appmodel.h"
#include "appprewarmer.h"
#include "appwindowmodel.h"
#include "processreaper.h"
#include "shellstate.h"

#include <QCoreApplication>
#include <QFile>

#include <algorithm>
#include <csignal>
#include <unistd.h>

AppSuspender::AppSuspender(AppWindowModel *windows, AppModel *apps, QObject *parent)
    : QObject(parent)
    , m_windows(windows)
    , m_apps(apps)
{
    m_clock.start();
    m_freezeTimer.setSingleShot(true);
    connect(&m_freezeTimer, &QTimer::timeout, this, &AppSuspender::evaluate);
    m_memoryTimer.setInterval(10000);
    connect(&m_memoryTimer, &QTimer::timeout, this, [this] { checkMemory(); });
    const qint64 total = memInfoKb("MemTotal");
    m_lowMemoryKb = total > 0 ? std::max<qint64>(total * 12 / 100, 256 * 1024) : 0;

    if (m_windows) {
        connect(m_windows, &AppWindowModel::activeChanged, this, &AppSuspender::evaluate);
        connect(m_windows, &AppWindowModel::windowAdded, this, &AppSuspender::evaluate);
        connect(m_windows, &AppWindowModel::windowRemoved, this, &AppSuspender::evaluate);
        // A close needs the client's answer, and SIGTERM is not delivered to a stopped process.
        connect(m_windows, &AppWindowModel::closeRequested, this, [this](int windowId) {
            thaw(m_windows->window(windowId).value(QStringLiteral("pid")).toLongLong());
        });
    }
    ShellState *state = ShellState::instance();
    connect(state, &ShellState::lockedChanged, this, &AppSuspender::evaluate);
    connect(state, &ShellState::screenOnChanged, this, &AppSuspender::evaluate);
    connect(state, &ShellState::switcherOpenChanged, this, &AppSuspender::evaluate);
    // Launching a running app starts a second process that hands its arguments to the first
    // (D-Bus) and waits for the answer: the first one has to run.
    if (m_apps) {
        connect(m_apps, &AppModel::launched, this, &AppSuspender::thawApp);
        connect(m_apps, &AppModel::processStarted, this, [this](const QString &appId) { thawApp(appId); });
    }
}

AppSuspender::~AppSuspender()
{
    thawAll(); // never leave a stopped process behind
}

qint64 AppSuspender::memInfoKb(const char *key)
{
    QFile f(QStringLiteral("/proc/meminfo"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QByteArray prefix = QByteArray(key) + ':';
    const QList<QByteArray> lines = f.readAll().split('\n');
    for (const QByteArray &l : lines)
        if (l.startsWith(prefix))
            return l.mid(prefix.size()).trimmed().split(' ').value(0).toLongLong();
    return -1;
}

void AppSuspender::setFreezing(bool on)
{
    if (m_freezing == on)
        return;
    m_freezing = on;
    if (!on)
        thawAll();
    evaluate();
}

void AppSuspender::setFreezeDelayMs(int ms)
{
    m_freezeDelayMs = std::max(0, ms);
    evaluate();
}

int AppSuspender::sendSignal(qint64 pid, int signal)
{
    if (m_signaller)
        return m_signaller(pid, signal);
    return ::kill(pid_t(pid), signal);
}

bool AppSuspender::sameProcess(qint64 pid) const
{
    if (m_signaller)
        return true; // tests: no real process behind the pid
    const quint64 started = m_procs.value(pid).started;
    const quint64 now = ProcessReaper::startTime(pid);
    return now != 0 && (started == 0 || now == started);
}

void AppSuspender::freeze(qint64 pid)
{
    if (m_frozen.contains(pid) || !sameProcess(pid))
        return;
    if (sendSignal(pid, SIGSTOP) != 0)
        return;
    m_frozen.insert(pid);
    qInfo("tessera: pid %lld frozen (in the background)", pid);
    Q_EMIT frozen(pid);
}

void AppSuspender::thaw(qint64 pid)
{
    if (!m_frozen.remove(pid))
        return;
    if (sameProcess(pid))
        sendSignal(pid, SIGCONT);
    if (auto it = m_procs.find(pid); it != m_procs.end() && it->hiddenSince >= 0)
        it->hiddenSince = m_clock.elapsed(); // a full delay before it is frozen again
    qInfo("tessera: pid %lld continued", pid);
    Q_EMIT thawed(pid);
}

void AppSuspender::thawAll()
{
    const QList<qint64> pids(m_frozen.cbegin(), m_frozen.cend());
    for (qint64 pid : pids)
        thaw(pid);
}

void AppSuspender::thawApp(const QString &appId)
{
    if (appId.isEmpty() || m_frozen.isEmpty())
        return;
    const Windows all = windows();
    for (const Win &w : all.list)
        if (w.appId == appId)
            thaw(w.pid);
    evaluate();
}

AppSuspender::Windows AppSuspender::windows() const
{
    if (m_lister)
        return m_lister();
    Windows out;
    out.activeRoot = m_windows->rootOf(m_windows->activeWindowId());
    for (int row = 0; row < m_windows->count(); ++row) {
        const QModelIndex i = m_windows->index(row);
        Win w;
        w.id = m_windows->data(i, AppWindowModel::WindowIdRole).toInt();
        w.root = m_windows->rootOf(w.id);
        w.pid = m_windows->data(i, AppWindowModel::PidRole).toLongLong();
        w.appId = m_windows->data(i, AppWindowModel::AppIdRole).toString();
        w.mock = m_windows->data(i, AppWindowModel::MockRole).toBool();
        const AppModel::App *app = m_apps->find(w.appId);
        w.suspendable = app && app->entry.suspendable && app->entry.tesseraApp && !w.mock
                        && !m_windows->isSharedClientPid(w.pid);
        out.list << w;
    }
    return out;
}

void AppSuspender::evaluate()
{
    ShellState *state = ShellState::instance();
    const bool covered = state->property("locked").toBool() || !state->property("screenOn").toBool();
    const bool everyone = state->property("switcherOpen").toBool() || !m_freezing;
    const Windows all = windows();
    const int active = all.activeRoot;

    // pid -> in sight / may be frozen, from the windows there are now.
    QHash<qint64, bool> visible;
    QHash<qint64, bool> allowed;
    for (const Win &w : all.list) {
        if (w.pid <= 1 || w.pid == QCoreApplication::applicationPid())
            continue;
        const bool shown = everyone || (!covered && active >= 0 && w.root == active);
        visible[w.pid] = visible.value(w.pid, false) || shown;
        allowed[w.pid] = allowed.value(w.pid, true) && w.suspendable;
    }
    // Gone processes: forget them (continued first, so a pending SIGTERM gets through).
    const QList<qint64> known = m_procs.keys();
    for (qint64 pid : known) {
        if (!visible.contains(pid)) {
            thaw(pid);
            m_procs.remove(pid);
        }
    }
    const qint64 now = m_clock.elapsed();
    qint64 next = -1;
    for (auto it = visible.cbegin(); it != visible.cend(); ++it) {
        const qint64 pid = it.key();
        auto p = m_procs.find(pid);
        if (p == m_procs.end()) {
            p = m_procs.insert(pid, Proc{});
            p->started = m_signaller ? 0 : ProcessReaper::startTime(pid);
        }
        if (it.value() || !allowed.value(pid)) {
            p->hiddenSince = -1;
            thaw(pid);
            continue;
        }
        if (p->hiddenSince < 0)
            p->hiddenSince = now;
        if (m_frozen.contains(pid))
            continue;
        const qint64 due = p->hiddenSince + m_freezeDelayMs;
        if (due <= now)
            freeze(pid);
        else if (next < 0 || due < next)
            next = due;
    }
    if (next >= 0)
        m_freezeTimer.start(int(std::max<qint64>(1, next - now)));
    else
        m_freezeTimer.stop();
    // The memory check only runs while there is something it could close.
    const bool background = all.list.size() > (active >= 0 ? 1 : 0);
    if (background && m_lowMemoryKb > 0 && !m_memoryTimer.isActive())
        m_memoryTimer.start();
    else if (!background || m_lowMemoryKb <= 0)
        m_memoryTimer.stop();
}

int AppSuspender::checkMemory()
{
    if (m_lowMemoryKb <= 0)
        return -1;
    const qint64 available = m_memoryReader ? m_memoryReader() : memInfoKb("MemAvailable");
    if (available < 0)
        return -1;
    const bool low = available < m_lowMemoryKb;
    if (low != m_lowMemory) {
        m_lowMemory = low;
        qInfo("tessera: memory %s (%lld MB available, limit %lld MB)", low ? "low" : "ok again", available / 1024,
              m_lowMemoryKb / 1024);
        // The idle app host is the cheapest thing to give up; it comes back with the memory.
        AppPrewarmer::instance()->setSuspended(low);
    }
    if (!low)
        return -1;
    // Least recently used first: the model is in most-recently-used order.
    const Windows all = windows();
    QList<Win> roots;
    for (const Win &w : all.list)
        if (w.root == w.id && w.id != all.activeRoot && !w.mock)
            roots << w;
    if (roots.size() <= m_keepRecent)
        return -1;
    const int victim = roots.last().id;
    const qint64 pid = roots.last().pid;
    const QString appId = roots.last().appId;
    const bool shared = m_windows && m_windows->isSharedClientPid(pid);
    const bool critical = available < m_lowMemoryKb / 2;
    qInfo("tessera: low memory (%lld MB available): closing %s (window %d, least recently used)%s", available / 1024,
          qPrintable(appId), victim, critical ? ", killed" : "");
    thaw(pid);
    if (critical && pid > 1 && pid != QCoreApplication::applicationPid() && !shared && sameProcess(pid))
        sendSignal(pid, SIGKILL);
    else if (m_closer)
        m_closer(victim);
    else
        m_windows->close(victim);
    Q_EMIT trimmed(victim, appId);
    return victim;
}
