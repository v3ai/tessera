// SPDX-License-Identifier: GPL-3.0-or-later
#include "processreaper.h"

#include "appwindowmodel.h"

#include <QCoreApplication>
#include <QFile>
#include <QTimer>

#include <csignal>
#include <sys/types.h>
#include <unistd.h>

ProcessReaper::ProcessReaper(AppWindowModel *model, QObject *parent)
    : QObject(parent)
    , m_model(model)
{
    if (!m_model)
        return;
    connect(m_model, &AppWindowModel::windowAdded, this, [this](int id) {
        windowAdded(id, m_model->window(id).value(QStringLiteral("pid")).toLongLong());
    });
    connect(m_model, &AppWindowModel::windowRemoved, this, &ProcessReaper::windowRemoved);
}

void ProcessReaper::setGraceMs(int ms)
{
    if (m_graceMs == ms)
        return;
    m_graceMs = ms;
    Q_EMIT graceMsChanged();
}

void ProcessReaper::setExempt(qint64 pid, bool exempt)
{
    if (exempt) {
        m_exempt.insert(pid);
        m_pending.remove(pid);
    } else {
        m_exempt.remove(pid);
    }
}

quint64 ProcessReaper::startTime(qint64 pid)
{
    if (pid <= 0)
        return 0;
    QFile f(QStringLiteral("/proc/%1/stat").arg(pid));
    if (!f.open(QIODevice::ReadOnly))
        return 0;
    const QByteArray stat = f.readAll();
    // "pid (comm) state ppid ...": comm may contain spaces and ')', so split after
    // the last ')'. Field 22 (starttime) is the 20th field after it.
    const int close = stat.lastIndexOf(')');
    if (close < 0)
        return 0;
    const QList<QByteArray> fields = stat.mid(close + 2).split(' ');
    if (fields.size() < 20)
        return 0;
    return fields.at(19).toULongLong();
}

bool ProcessReaper::isProtected(qint64 pid) const
{
    if (m_protector)
        return m_protector(pid);
    return (m_model && m_model->isSharedClientPid(pid)) || AppWindowModel::processInContainer(pid);
}

void ProcessReaper::windowAdded(int windowId, qint64 pid)
{
    if (pid <= 0)
        return;
    m_windowPid.insert(windowId, pid);
    if (!m_started.contains(pid))
        m_started.insert(pid, startTime(pid));
    m_pending.remove(pid); // it is back
}

void ProcessReaper::windowRemoved(int windowId)
{
    const qint64 pid = m_windowPid.take(windowId);
    if (pid <= 0)
        return;
    for (auto it = m_windowPid.cbegin(); it != m_windowPid.cend(); ++it)
        if (it.value() == pid)
            return; // another window of the same process
    const quint64 started = m_started.take(pid);
    if (pid == QCoreApplication::applicationPid() || pid <= 1 || m_exempt.contains(pid))
        return;
    if (isProtected(pid)) {
        qInfo("tessera: pid %lld has no window left; it is a shared or container client (Android), left running", pid);
        return;
    }
    schedule(pid, started);
}

int ProcessReaper::sendSignal(qint64 pid, int signal)
{
    Q_EMIT signalled(pid, signal);
    if (m_killer)
        return m_killer(pid, signal);
    return ::kill(pid_t(pid), signal);
}

void ProcessReaper::schedule(qint64 pid, quint64 started)
{
    const int generation = ++m_generation;
    m_pending.insert(pid, generation);
    // Same process still there: alive, not exempt, not back with a window, not reused.
    auto stillOurs = [this, pid, started, generation] {
        if (m_pending.value(pid, -1) != generation || m_exempt.contains(pid) || isProtected(pid))
            return false;
        if (m_killer)
            return true; // tests: no real process behind the pid
        const quint64 now = startTime(pid);
        return now != 0 && (started == 0 || now == started);
    };
    QTimer::singleShot(m_graceMs, this, [this, pid, generation, stillOurs] {
        if (!stillOurs()) {
            if (m_pending.value(pid, -1) == generation)
                m_pending.remove(pid);
            return;
        }
        qInfo("tessera: pid %lld has no window left, sending SIGTERM", pid);
        sendSignal(pid, SIGTERM);
        QTimer::singleShot(m_graceMs, this, [this, pid, generation, stillOurs] {
            if (stillOurs()) {
                qInfo("tessera: pid %lld still alive, sending SIGKILL", pid);
                sendSignal(pid, SIGKILL);
            }
            if (m_pending.value(pid, -1) == generation)
                m_pending.remove(pid);
        });
    });
}
