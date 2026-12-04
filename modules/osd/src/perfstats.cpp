// SPDX-License-Identifier: GPL-3.0-or-later
#include "perfstats.h"

#include <QDateTime>
#include <QEvent>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMutexLocker>
#include <QScreen>
#include <QTextStream>
#include <QtWaylandCompositor/QWaylandSurface>
#include <utility>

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
    m_launchTimer.setInterval(100);
    m_launchTimer.setTimerType(Qt::CoarseTimer);
    connect(&m_launchTimer, &QTimer::timeout, this, &PerfStats::launchTick);
}

PerfStats::~PerfStats()
{
    disconnectWindow();
    stopWorkers();
}

void GpuSampler::sample(qint64 nowNs)
{
    m_lastThread = QThread::currentThread();
    const GpuProbe::Reading r = m_probe.read(nowNs);
    Q_EMIT sampled(r.loadPercent, r.clockMHz);
}

void PerfStats::startWorkers()
{
    if (m_gpuThread.isRunning())
        return;
    m_sampler = new GpuSampler;
    m_sampler->setRoot(m_gpuRoot);
    m_sampler->moveToThread(&m_gpuThread);
    connect(m_sampler, &GpuSampler::sampled, this, &PerfStats::onGpuSampled);
    m_gpuThread.start();
    m_beat = new HeartBeat(&m_clock);
    m_beat->moveToThread(&m_beatThread);
    connect(m_beat, &HeartBeat::beat, this, &PerfStats::onBeat);
    m_beatThread.start();
    m_busyTotal = 0;
    m_covered = m_beatHandledSent = m_clock.nsecsElapsed();
}

void HeartBeat::start()
{
    if (!m_timer) {
        m_timer = new QTimer(this);
        m_timer->setTimerType(Qt::PreciseTimer);
        m_timer->setInterval(periodMs);
        connect(m_timer, &QTimer::timeout, this, [this] {
            const qint64 now = m_clock->nsecsElapsed();
            lastSentNs = now;
            Q_EMIT beat(now);
        });
    }
    m_timer->start();
}

void HeartBeat::stop()
{
    if (m_timer)
        m_timer->stop();
}

void PerfStats::stopWorkers()
{
    if (m_beatThread.isRunning()) {
        QMetaObject::invokeMethod(m_beat, "stop", Qt::BlockingQueuedConnection);
        m_beatThread.quit();
        m_beatThread.wait();
    }
    delete m_beat;
    m_beat = nullptr;
    m_beating = false;
    if (m_gpuThread.isRunning()) {
        m_gpuThread.quit();
        m_gpuThread.wait();
    }
    delete m_sampler;
    m_sampler = nullptr;
    m_gpuInFlight = false;
}

void PerfStats::setGpuRoot(const QString &root)
{
    m_gpuRoot = root;
    if (m_sampler)
        QMetaObject::invokeMethod(m_sampler, "setRoot", Qt::QueuedConnection, Q_ARG(QString, root));
}

// A heartbeat made it to the GUI thread. It left the helper thread at `sentNs`; what it waited is time the GUI
// thread was busy. Beats that queued up behind one long handler overlap: count the union.
void PerfStats::onBeat(qint64 sentNs)
{
    const qint64 now = m_clock.nsecsElapsed();
    const qint64 from = qMax<qint64>(sentNs, m_covered);
    if (now > from)
        m_busyTotal += now - from;
    m_covered = qMax<qint64>(m_covered, now);
    m_beatHandledSent = sentNs;
}

// GUI thread busy time up to ns, from any thread. A beat that has not arrived for over two periods counts as
// busy up to ns (the GUI thread is stuck right now).
qint64 PerfStats::busyAt(qint64 ns) const
{
    qint64 total = m_busyTotal;
    const qint64 unhandledSince = qMax<qint64>(m_beatHandledSent + qint64(HeartBeat::periodMs) * 1'000'000, m_covered);
    if (m_beating && m_beat && m_beat->lastSentNs > m_beatHandledSent && ns - unhandledSince > 2 * qint64(HeartBeat::periodMs) * 1'000'000)
        total += ns - unhandledSince;
    return total;
}

void PerfStats::onGpuSampled(int loadPercent, int clockMHz)
{
    m_gpu.loadPercent = loadPercent;
    m_gpu.clockMHz = clockMHz;
    m_gpuInFlight = false;
}

void PerfStats::requestGpu(qint64 nowNs)
{
    if (!m_sampler || m_gpuInFlight)
        return;
    m_gpuInFlight = true;
    QMetaObject::invokeMethod(m_sampler, "sample", Qt::QueuedConnection, Q_ARG(qint64, nowNs));
}

bool PerfStats::eventFilter(QObject *watched, QEvent *event)
{
    // Touch / mouse state: a finger down counts as "interacting" for the frame intervals.
    switch (event->type()) {
    case QEvent::TouchBegin:
    case QEvent::MouseButtonPress:
        m_touching = true;
        break;
    case QEvent::TouchEnd:
    case QEvent::TouchCancel:
    case QEvent::MouseButtonRelease:
        m_touching = false;
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event);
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
        startWorkers();
        connectWindow();
    } else {
        disconnectWindow();
        stopWorkers();
        m_touching = false;
        m_beating = false;
        m_busyPrev = -1;
        m_touchPrev = false;
        m_timer.stop();
        m_launchTimer.stop();
        dropLaunchContexts();
        QMutexLocker l(&m_mutex);
        m_armed = false;
        m_stamps.clear();
        m_counted.clear();
        m_tracker.reset();
        m_launch = LaunchTimeline();
        m_lastSwapSeen = 0;
        m_hitch = {};
    }
    Q_EMIT activeChanged();
}

void PerfStats::connectWindow()
{
    if (!m_window)
        return;
    updateVsync();
    // All of these are emitted on the render thread in the threaded loop (synchronize runs there while
    // the GUI thread waits); they only store a timestamp.
    connect(m_window, &QQuickWindow::beforeSynchronizing, this, &PerfStats::onSyncBegin, Qt::DirectConnection);
    connect(m_window, &QQuickWindow::afterSynchronizing, this, &PerfStats::onSyncEnd, Qt::DirectConnection);
    connect(m_window, &QQuickWindow::afterRendering, this, &PerfStats::onRenderEnd, Qt::DirectConnection);
    connect(m_window, &QQuickWindow::frameSwapped, this, &PerfStats::onSwapped, Qt::DirectConnection);
    m_window->installEventFilter(this);
}

void PerfStats::disconnectWindow()
{
    if (m_window)
    {
        disconnect(m_window, nullptr, this, nullptr);
        m_window->removeEventFilter(this);
    }
}

void PerfStats::onSwapped()
{
    FrameTiming t;
    t.swapNs = m_clock.nsecsElapsed();
    t.syncBeginNs = m_tSyncBegin;
    t.syncEndNs = m_tSyncEnd;
    t.renderEndNs = m_tRenderEnd;
    // GUI busy time and finger state across the interval that ends with this swap.
    const qint64 busyNow = busyAt(t.swapNs);
    t.guiBusyNs = m_busyPrev >= 0 ? qMax<qint64>(0, busyNow - m_busyPrev) : -1;
    m_busyPrev = busyNow;
    const bool touch = m_touching;
    t.touching = touch && m_touchPrev;
    m_touchPrev = touch;
    recordTiming(t);
}

void PerfStats::recordFrame(qint64 ns)
{
    FrameTiming t;
    t.swapNs = ns;
    recordTiming(t);
}

void PerfStats::recordTiming(const FrameTiming &timing)
{
    const qint64 ns = timing.swapNs;
    bool needArm = false;
    {
        QMutexLocker l(&m_mutex);
        FrameTiming t = timing;
        t.prevSwapNs = m_lastSwapSeen;
        m_lastSwapSeen = ns;
        m_launch.swapped(ns);
        const qint64 last = m_stamps.isEmpty() ? ns - 100 * kStillNs : m_stamps.last();
        // The frame our own text update caused, after a still period: not a sample.
        if (ns < m_selfDeadline && ns - last > kStillNs)
            return;
        m_counted.append(m_tracker.addFrame(t).counted);
        m_stamps.append(ns);
        while (m_stamps.size() > 1 && m_stamps.first() < ns - kKeepNs) {
            m_stamps.removeFirst();
            m_counted.removeFirst();
        }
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
    if (m_active && m_beat && !m_beating) {
        m_beating = true;
        m_covered = m_beatHandledSent = m_clock.nsecsElapsed();
        QMetaObject::invokeMethod(m_beat, "start", Qt::QueuedConnection);
    }
    if (m_active && !m_timer.isActive())
        m_timer.start();
}

void PerfStats::updateVsync()
{
    QMutexLocker l(&m_mutex);
    m_tracker.setVsyncMs(vsyncMs());
}

double PerfStats::vsyncMs() const
{
    if (m_vsyncOverride > 0)
        return m_vsyncOverride;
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
        m_tracker.setVsyncMs(vsyncMs());
        s = computeFrameStats(m_stamps, now, kWindowNs, vsyncMs(), 500'000'000, &m_counted);
        m_tracker.closeIfIdle(now);
        m_hitch = s.idle ? HitchTracker::Window() : m_tracker.window(now, kWindowNs);
        if (s.idle) {
            m_armed = false;
            m_timer.stop();
        }
    }
    requestGpu(now);                    // the worker reads sysfs / procfs; we show its last result
    if (s.idle && m_beating && m_beat) {
        m_beating = false;                // nothing animates: the helper thread sleeps again
        QMetaObject::invokeMethod(m_beat, "stop", Qt::QueuedConnection);
    }
    const GpuProbe::Reading g = m_gpu;
    const bool same = s.fps == m_stats.fps && s.idle == m_stats.idle && s.dropped == m_stats.dropped
        && qFuzzyCompare(s.medianMs + 1, m_stats.medianMs + 1) && qFuzzyCompare(s.worstMs + 1, m_stats.worstMs + 1)
        && qFuzzyCompare(m_hitch.hitch + 1, m_shownHitch + 1)
        && g.loadPercent == m_shownGpu.loadPercent && g.clockMHz == m_shownGpu.clockMHz;
    m_stats = s;
    m_shownGpu = g;
    m_shownHitch = m_hitch.hitch;
    flushEvents();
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

void PerfStats::writeLine(const QString &body)
{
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
    t << QDateTime::currentDateTime().toString(Qt::ISODate) << ' ' << body << '\n';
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
    const auto f1 = [](double v) { return QString::number(v, 'f', 1); };
    QString body;
    if (m_stats.idle)
        body = QStringLiteral("idle");
    else
        body = QStringLiteral("fps=%1 median_ms=%2 worst_ms=%3 dropped=%4 hitch=%5 hitch_gui=%6 hitch_render=%7 hitch_present=%8 stall_ms=%9")
                   .arg(m_stats.fps).arg(f1(m_stats.medianMs), f1(m_stats.worstMs)).arg(m_stats.dropped)
                   .arg(f1(m_hitch.hitch), f1(m_hitch.gui), f1(m_hitch.render), f1(m_hitch.present), f1(m_hitch.stallMs));
    body += QStringLiteral(" gpu_load=") + (m_gpu.loadPercent < 0 ? QStringLiteral("n/a") : QString::number(m_gpu.loadPercent) + QLatin1Char('%'))
        + QStringLiteral(" gpu_mhz=") + (m_gpu.clockMHz < 0 ? QStringLiteral("n/a") : QString::number(m_gpu.clockMHz));
    writeLine(body);
}

// Interaction summaries, stalls and launches that finished since the last call.
void PerfStats::flushEvents()
{
    QVector<HitchTracker::Segment> segs;
    QVector<HitchTracker::Stall> stalls;
    QVector<LaunchRecord> launches;
    {
        QMutexLocker l(&m_mutex);
        segs = m_tracker.takeFinished();
        stalls = m_tracker.takeStalls();
        launches = m_launch.takeFinished();
    }
    for (const auto &st : std::as_const(stalls)) {
        m_lastStall = QStringLiteral("stall %1 ms").arg(qRound(st.ms));
        if (!st.during.isEmpty())
            m_lastStall += QStringLiteral(" during=") + st.during;
        writeLine(m_lastStall);
        Q_EMIT stallChanged();
    }
    for (const auto &s : std::as_const(segs)) {
        m_lastInteraction = s.line();
        writeLine(m_lastInteraction);
        Q_EMIT interactionChanged();
    }
    for (const auto &r : std::as_const(launches)) {
        m_lastLaunch = r.line();
        writeLine(m_lastLaunch);
        Q_EMIT launchChanged();
    }
}

void PerfStats::noteInteraction(const QString &name)
{
    if (!m_active)
        return;
    QMutexLocker l(&m_mutex);
    m_tracker.note(name, m_clock.nsecsElapsed());
}

void PerfStats::setSettleNs(qint64 ns)
{
    QMutexLocker l(&m_mutex);
    m_launch = LaunchTimeline(ns);
}

void PerfStats::launchTapped(const QString &appId, bool warm)
{
    if (!m_active || appId.isEmpty())
        return;
    {
        QMutexLocker l(&m_mutex);
        m_launch.tap(appId, m_clock.nsecsElapsed(), warm);
    }
    // The timer lives only while a launch is open; it also ends launches whose app never shows up.
    m_launchTimer.start();
}

void PerfStats::windowMapped(const QString &appId, QObject *surface)
{
    if (!m_active || appId.isEmpty())
        return;
    {
        QMutexLocker l(&m_mutex);
        if (!m_launch.isOpen(appId))
            return;           // not a launch we time (restored window, dialog, ...)
    }
    const auto mapNow = [this, appId] {
        QMutexLocker l(&m_mutex);
        m_launch.mapped(appId, m_clock.nsecsElapsed());
    };
    auto *s = qobject_cast<QWaylandSurface *>(surface);
    if (!s || s->hasContent())
        mapNow();
    if (!s)
        return;
    // One context object per launched app: the connections die with it when the launch is done.
    delete std::exchange(m_launchCtx[appId], new QObject(this));
    QObject *ctx = m_launchCtx[appId];
    if (!s->hasContent())
        connect(s, &QWaylandSurface::hasContentChanged, ctx, [mapNow, s] {
            if (s->hasContent())
                mapNow();
        });
    connect(s, &QWaylandSurface::redraw, ctx, [this, appId] {
        QMutexLocker l(&m_mutex);
        m_launch.commit(appId, m_clock.nsecsElapsed());
    });
}

void PerfStats::dropLaunchContexts()
{
    qDeleteAll(m_launchCtx);
    m_launchCtx.clear();
}

void PerfStats::launchTick()
{
    {
        QMutexLocker l(&m_mutex);
        m_launch.tick(m_clock.nsecsElapsed());
        for (auto it = m_launchCtx.begin(); it != m_launchCtx.end();) {
            if (m_launch.isOpen(it.key())) {
                ++it;
            } else {
                delete it.value();
                it = m_launchCtx.erase(it);
            }
        }
        if (!m_launch.active())
            m_launchTimer.stop();
    }
    flushEvents();
}
