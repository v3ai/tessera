// SPDX-License-Identifier: GPL-3.0-or-later
#include "startuptrace.h"

#include <QElapsedTimer>
#include <QFile>
#include <QQuickItem>
#include <QQuickWindow>

#include <ctime>
#include <unistd.h>

namespace {

QElapsedTimer &mainClock()
{
    static QElapsedTimer t;
    return t;
}

// Process start in ms on CLOCK_BOOTTIME (field 22 of /proc/self/stat, in clock ticks), -1 if unknown.
double processStartMs()
{
    QFile f(QStringLiteral("/proc/self/stat"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QByteArray stat = f.readAll();
    // "pid (comm) state ppid ...": comm may contain spaces, count fields after the last ')'.
    const int paren = stat.lastIndexOf(')');
    if (paren < 0)
        return -1;
    const QList<QByteArray> fields = stat.mid(paren + 2).split(' ');
    // fields[0] is field 3 (state), so field 22 (starttime) is fields[19].
    if (fields.size() < 20)
        return -1;
    bool ok = false;
    const qulonglong ticks = fields.at(19).toULongLong(&ok);
    const long hz = sysconf(_SC_CLK_TCK);
    if (!ok || hz <= 0)
        return -1;
    return double(ticks) * 1000.0 / double(hz);
}

double bootClockMs()
{
    timespec ts{};
    if (clock_gettime(CLOCK_BOOTTIME, &ts) != 0)
        return -1;
    return double(ts.tv_sec) * 1000.0 + double(ts.tv_nsec) / 1e6;
}

} // namespace

StartupTrace::StartupTrace(QObject *parent)
    : QObject(parent)
{
}

void StartupTrace::markMain()
{
    if (!mainClock().isValid())
        mainClock().start();
}

double StartupTrace::msSinceExec()
{
    static const double start = processStartMs();
    const double now = bootClockMs();
    if (start >= 0 && now >= start)
        return now - start;
    markMain();
    return double(mainClock().nsecsElapsed()) / 1e6;
}

void StartupTrace::shellCreated(QQuickWindow *window, QQuickItem *shell)
{
    m_createdMs = msSinceExec();
    m_window = window;
    if (window)
        connect(window, &QQuickWindow::frameSwapped, this, &StartupTrace::onFrameSwapped, Qt::QueuedConnection);
    // Main.qml's boot sequence; a shell without one (deferSlots off) is complete at once.
    if (shell && shell->metaObject()->indexOfSignal("bootSlotsLoaded()") >= 0
        && !shell->property("bootComplete").toBool())
        connect(shell, SIGNAL(bootSlotsLoaded()), this, SLOT(onSlotsLoaded()));
    else
        m_slotsMs = m_createdMs;
    if (!window)
        report();
}

void StartupTrace::onFrameSwapped()
{
    if (m_reportedFrame)
        return;
    m_reportedFrame = true;
    m_firstFrameMs = msSinceExec();
    if (m_window)
        disconnect(m_window, &QQuickWindow::frameSwapped, this, &StartupTrace::onFrameSwapped);
    qInfo("tessera: startup: shell created at %.0f ms, first frame at %.0f ms", m_createdMs, m_firstFrameMs);
    report();
}

void StartupTrace::onSlotsLoaded()
{
    m_slotsMs = msSinceExec();
    report();
}

void StartupTrace::report()
{
    // After the first frame line, once: the slots that were deferred past it.
    if (m_reportedSlots || m_slotsMs < 0 || (m_window && m_firstFrameMs < 0))
        return;
    m_reportedSlots = true;
    qInfo("tessera: startup: all slots ready at %.0f ms", m_slotsMs);
}
