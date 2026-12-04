// SPDX-License-Identifier: GPL-3.0-or-later
#include "perfstats.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMutexLocker>
#include <QScreen>
#include <QTextStream>

namespace {
constexpr qint64 kWindowNs = 1'000'000'000;
constexpr qint64 kKeepNs = 12'000'000'000;
constexpr qint64 kSelfNs = 150'000'000;    // our own update renders within this
constexpr qint64 kStillNs = 300'000'000;   // "the UI was standing still before this frame"
constexpr qint64 kMaxLogBytes = 64 * 1024;
} // namespace

PerfStats::PerfStats(QObject *parent) : QObject(parent)
{
    m_clock.start();
    m_timer.setInterval(500);
    m_timer.setTimerType(Qt::CoarseTimer);
    connect(&m_timer, &QTimer::timeout, this, &PerfStats::publish);
}

PerfStats::~PerfStats()
{
    disconnectWindow();
}

void PerfStats::setWindow(QQuickWindow *w)
{
    if (w == m_window)
        return;
    disconnectWindow();
    m_window = w;
    if (m_active)
        connectWindow();
    Q_EMIT windowChanged();
}

void PerfStats::setActive(bool on)
{
    if (on == m_active)
        return;
    m_active = on;
    if (on) {
        connectWindow();
    } else {
        disconnectWindow();
        m_timer.stop();
        QMutexLocker l(&m_mutex);
        m_armed = false;
        m_stamps.clear();
    }
    Q_EMIT activeChanged();
}

void PerfStats::connectWindow()
{
    if (m_window)
        connect(m_window, &QQuickWindow::frameSwapped, this, &PerfStats::onSwapped, Qt::DirectConnection);
}

void PerfStats::disconnectWindow()
{
    if (m_window)
        disconnect(m_window, &QQuickWindow::frameSwapped, this, &PerfStats::onSwapped);
}

void PerfStats::onSwapped()
{
    recordFrame(m_clock.nsecsElapsed());
}

void PerfStats::recordFrame(qint64 ns)
{
    bool needArm = false;
    {
        QMutexLocker l(&m_mutex);
        const qint64 last = m_stamps.isEmpty() ? ns - 100 * kStillNs : m_stamps.last();
        // The frame our own text update caused, after a still period: not a sample.
        if (ns < m_selfDeadline && ns - last > kStillNs)
            return;
        m_stamps.append(ns);
        while (m_stamps.size() > 1 && m_stamps.first() < ns - kKeepNs)
            m_stamps.removeFirst();
        if (!m_armed) {
            m_armed = true;
            needArm = true;
        }
    }
    if (needArm)
        QMetaObject::invokeMethod(this, &PerfStats::arm, Qt::QueuedConnection);
}

void PerfStats::arm()
{
    if (m_active && !m_timer.isActive())
        m_timer.start();
}

double PerfStats::vsyncMs() const
{
    qreal hz = 60;
    if (m_window && m_window->screen() && m_window->screen()->refreshRate() > 20)
        hz = m_window->screen()->refreshRate();
    return 1000.0 / hz;
}

void PerfStats::publish()
{
    const qint64 now = m_clock.nsecsElapsed();
    FrameStats s;
    {
        QMutexLocker l(&m_mutex);
        s = computeFrameStats(m_stamps, now, kWindowNs, vsyncMs());
        if (s.idle) {
            m_armed = false;
            m_timer.stop();
        }
    }
    const GpuProbe::Reading g = m_probe.read(now);
    const bool same = s.fps == m_stats.fps && s.idle == m_stats.idle && s.dropped == m_stats.dropped
        && qFuzzyCompare(s.medianMs + 1, m_stats.medianMs + 1) && qFuzzyCompare(s.worstMs + 1, m_stats.worstMs + 1)
        && g.loadPercent == m_gpu.loadPercent && g.clockMHz == m_gpu.clockMHz;
    m_stats = s;
    m_gpu = g;
    appendLog();
    if (same)
        return;
    {
        QMutexLocker l(&m_mutex);
        m_selfDeadline = m_clock.nsecsElapsed() + kSelfNs;
    }
    ++m_updates;
    Q_EMIT changed();
}

QString PerfStats::logPath()
{
    const QByteArray env = qgetenv("TESSERA_PERF_LOG");
    if (!env.isEmpty())
        return QString::fromLocal8Bit(env);
    // Same rule as Session: mock implies ephemeral; "0" / "false" / "no" mean off.
    const auto flag = [](const char *name) {
        const QByteArray v = qgetenv(name).toLower();
        return !v.isEmpty() && v != "0" && v != "false" && v != "no";
    };
    if (flag("TESSERA_EPHEMERAL") || flag("TESSERA_MOCK"))
        return {};            // tests and mock runs leave nothing in the home directory
    QString base = qEnvironmentVariable("XDG_STATE_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/state");
    return base + QStringLiteral("/tessera/perf.log");
}

void PerfStats::appendLog()
{
    const qint64 now = m_clock.nsecsElapsed();
    if (m_stats.idle) {
        if (m_loggedIdle)
            return;           // one "idle" line per still period
    } else if (now - m_lastLogNs < 1'000'000'000) {
        return;
    }
    m_lastLogNs = now;
    m_loggedIdle = m_stats.idle;
    const QString path = logPath();
    if (path.isEmpty())
        return;
    QDir().mkpath(QFileInfo(path).absolutePath());
    if (QFileInfo(path).size() > kMaxLogBytes) {
        QFile::remove(path + QStringLiteral(".1"));
        QFile::rename(path, path + QStringLiteral(".1"));
    }
    QFile f(path);
    if (!f.open(QIODevice::Append | QIODevice::Text))
        return;
    QTextStream t(&f);
    t << QDateTime::currentDateTime().toString(Qt::ISODate);
    if (m_stats.idle)
        t << " idle";
    else
        t << " fps=" << m_stats.fps << " median_ms=" << QString::number(m_stats.medianMs, 'f', 1)
          << " worst_ms=" << QString::number(m_stats.worstMs, 'f', 1) << " dropped=" << m_stats.dropped;
    t << " gpu_load=" << (m_gpu.loadPercent < 0 ? QStringLiteral("n/a") : QString::number(m_gpu.loadPercent) + QLatin1Char('%'))
      << " gpu_mhz=" << (m_gpu.clockMHz < 0 ? QStringLiteral("n/a") : QString::number(m_gpu.clockMHz)) << '\n';
}
