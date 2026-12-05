// SPDX-License-Identifier: GPL-3.0-or-later
#include "renderlate.h"

#include <QCoreApplication>
#include <QEvent>
#include <QLoggingCategory>
#include <QMutexLocker>
#include <QQuickWindow>
#include <QScreen>

#include <algorithm>
#include <chrono>
#include <vector>

Q_LOGGING_CATEGORY(lcRenderLate, "tessera.renderlate", QtInfoMsg) // debug lines: QT_LOGGING_RULES=tessera.renderlate.debug=true

namespace {
constexpr qint64 kMinDelayNs = 300'000;       // shorter than this is not worth a timer
constexpr qint64 kBackToBackNs = 2'000'000;   // slack around a swap time
constexpr qint64 kMissSlackNs = 1'000'000;    // clock and wake-up jitter allowed on a deadline
constexpr qint64 kExtraMarginStepNs = 1'000'000;
constexpr qint64 kExtraMarginDecayNs = 20'000; // per clean delayed frame
}

// ---------------------------------------------------------------- FrameScheduler

qint64 FrameScheduler::predictedCost() const
{
    if (m_costs.empty())
        return 0;
    std::vector<qint64> v(m_costs.begin(), m_costs.end());
    std::sort(v.begin(), v.end());
    const size_t idx = (v.size() * 95 + 99) / 100 - 1; // nearest rank, 95th percentile
    return v[std::min(idx, v.size() - 1)];
}

qint64 FrameScheduler::nextVblank(qint64 t) const
{
    if (!m_havePhase || interval() <= 0)
        return t;
    const qint64 T = interval();
    const qint64 d = t - m_phase;
    const qint64 k = d >= 0 ? (d + T - 1) / T : -((-d) / T);
    return m_phase + k * T;
}

qint64 FrameScheduler::plan(qint64 now)
{
    m_target = 0;
    if (m_holdoff > 0 || !m_havePhase || int(m_costs.size()) < m_cfg.minSamples
        || now - m_lastSwap > m_cfg.idleResetNs || interval() <= 0) {
        return 0;
    }
    if (m_sinceCalibration >= m_cfg.calibrateEvery) {
        // Immediate frames in a row: the first ones refill the swap queue, the later ones block
        // in the swap on a vblank, which is the only moment the vblank phase can be read off
        // the swap time (see swapped()).
        m_calibLeft = 4;
        m_sinceCalibration = 0;
    }
    if (m_calibLeft > 0) {
        --m_calibLeft;
        return 0;
    }
    const qint64 T = interval();
    const qint64 cost = predictedCost();
    const qint64 margin = effectiveMargin();
    if (cost + margin > T * 9 / 10) {
        return 0; // would not fit one interval: render at once, as now
    }
    // The frame must be shown on a vblank after the one the frame before it is shown on. A
    // frame planned by us is shown on its target. One that started at once was either
    // swapped already (shown on the vblank around that swap) or is still in flight; that one is
    // queued behind the frame before it, so one period later than that.
    qint64 prevDisplay = 0;
    if (!m_flight.empty() && m_flight.back().target > 0) {
        prevDisplay = m_flight.back().target;
    } else if (m_lastSwap > 0) {
        prevDisplay = nextVblank(m_lastSwap - kBackToBackNs / 2);
        if (!m_flight.empty())
            prevDisplay = std::max(prevDisplay + T, nextVblank(m_flight.back().start + cost));
    }
    qint64 earliest = now + cost + margin;
    if (prevDisplay > 0)
        earliest = std::max(earliest, prevDisplay + T / 2);
    const qint64 vblank = nextVblank(earliest);
    const qint64 delay = vblank - cost - margin - now;
    if (delay < kMinDelayNs || delay >= 2 * T) {
        return 0;
    }
    qCDebug(lcRenderLate, "plan: now %.2f delay %.2f target %.2f prevDisplay %.2f lastSwap %.2f inflight %d cost %.2f", (now - m_phase) / 1e6, delay / 1e6, (vblank - m_phase) / 1e6, (prevDisplay - m_phase) / 1e6, (m_lastSwap - m_phase) / 1e6, int(m_flight.size()), cost / 1e6);
    m_target = vblank;
    return delay;
}

void FrameScheduler::started(qint64 now)
{
    // Several frames can be in flight: the next one is requested while the previous one still
    // renders or waits in its swap. They finish in order.
    expireFlight(now);
    if (m_flight.size() >= 4)
        m_flight.clear(); // frames we never saw complete (window hidden, resize): start over
    Frame f;
    f.start = now;
    f.target = m_target;
    f.gap = now - m_lastSwap;
    m_flight.push_back(f);
    m_target = 0;
}

// An update request can end without a swap (nothing changed at sync). Such a frame never
// completes; entries older than a few periods are dropped so they cannot be matched with a later
// frame's renderBegin/swap (wrong cost, a spurious miss and holdoff).
void FrameScheduler::expireFlight(qint64 now)
{
    while (!m_flight.empty() && now - m_flight.front().start > 3 * interval())
        m_flight.pop_front();
}

void FrameScheduler::guiDone(qint64 now)
{
    if (!m_flight.empty() && m_flight.back().guiCost < 0)
        m_flight.back().guiCost = now - m_flight.back().start;
}

void FrameScheduler::renderBegin(qint64 now)
{
    expireFlight(now);
    for (Frame &f : m_flight) {
        if (f.renderBegin == 0) {
            f.renderBegin = now;
            return;
        }
    }
}

void FrameScheduler::cpuDone(qint64 now)
{
    for (Frame &f : m_flight) {
        if (f.renderBegin > 0 && !f.cpuDone) {
            f.cpuDone = true;
            // Polish on the GUI thread plus sync and render on the render thread; the time the
            // GUI waited for the render thread to get out of the previous swap is not work.
            const qint64 cost = f.guiCost >= 0 ? f.guiCost + (now - f.renderBegin) : now - f.start;
            m_costs.push_back(cost);
            while (int(m_costs.size()) > m_cfg.window)
                m_costs.pop_front();
            return;
        }
    }
}

void FrameScheduler::swapped(qint64 now)
{
    const qint64 T = interval();
    const qint64 sinceSwap = now - m_lastSwap;
    expireFlight(now);
    Frame f; // a swap with no frame of ours (expose, resize): only the swap time is known
    const bool ours = !m_flight.empty();
    if (ours) {
        f = m_flight.front();
        m_flight.pop_front();
    } else {
        f.start = now;
        f.gap = T * 100;
    }
    const bool immediate = f.target == 0;
    const bool backToBack = f.gap < T; // requested within a period of the previous swap: continuous rendering
    bool missed = ours && (immediate ? (m_lastSwap > 0 && backToBack && sinceSwap > T + T / 2)
                                     : now > f.target + kMissSlackNs);
    if (m_justMissed) { // the frame after a miss is late as a consequence: not a second miss
        m_justMissed = false;
        missed = false;
    }

    // A frame that was requested right after its predecessor and then blocked in the swap sits
    // on a vblank; the swap time of a late frame does not (the buffer is free, the swap returns
    // when the render ends), so only these frames tell where the vblanks are.
    const bool trusted = immediate && m_prevImmediate && backToBack && sinceSwap > T * 6 / 10
                         && sinceSwap < T + T / 2;
    if (trusted) {
        if (!m_havePhase) {
            m_phase = now;
            m_havePhase = true;
        } else {
            // Refine the period too: two calibrations n vblanks apart (a refresh rate that is
            // not exactly the nominal one drifts by about 1 ms per second at 0.1 %).
            const qint64 n = (now - m_lastTrusted + T / 2) / T;
            if (m_lastTrusted > 0 && n >= 10 && n <= 400) { // far apart: swap jitter counts for little
                m_interval = interval();
                const qint64 measured = (now - m_lastTrusted) / n;
                m_interval += (measured - m_interval) / 2;
                m_interval = std::clamp(m_interval, m_cfg.intervalNs - m_cfg.intervalNs / 100,
                                        m_cfg.intervalNs + m_cfg.intervalNs / 100);
            }
            qint64 err = (now - m_phase) % interval();
            if (err > T / 2)
                err -= T;
            else if (err < -T / 2)
                err += T;
            m_phase += err / 2;
        }
        m_lastTrusted = now;
    }

    if (missed) {
        ++m_misses;
        m_justMissed = true;
        qCDebug(lcRenderLate, "missed: %s, %.2f ms after its target, predicted cost %.2f ms, last cost %.2f ms, start-to-swap %.2f ms",
                immediate ? "immediate" : "delayed", immediate ? 0.0 : (now - f.target) / 1e6, predictedCost() / 1e6,
                m_costs.empty() ? 0.0 : m_costs.back() / 1e6, (now - f.start) / 1e6);
        m_holdoff = m_cfg.holdoffFrames;
        m_extraMargin = std::min(m_extraMargin + kExtraMarginStepNs, m_cfg.maxExtraMarginNs);
        m_sinceCalibration = 0;
        m_calibLeft = 0;
    } else if (m_holdoff > 0) {
        --m_holdoff;
    }
    if (!ours) {
        m_lastSwap = now;
        return;
    }
    if (immediate) {
        ++m_immediate;
    } else {
        ++m_delayed;
        ++m_sinceCalibration;
        if (!missed)
            m_extraMargin = std::max<qint64>(0, m_extraMargin - kExtraMarginDecayNs);
    }
    m_prevImmediate = immediate && !missed;
    m_lastSwap = now;
}

// ---------------------------------------------------------------- RenderLate

qint64 RenderLate::nowNs()
{
    return std::chrono::duration_cast<std::chrono::nanoseconds>(
               std::chrono::steady_clock::now().time_since_epoch()).count();
}

double RenderLate::marginFromEnvironment(const QByteArray &value, bool *enabled)
{
    const QByteArray v = value.trimmed().toLower();
    *enabled = false;
    if (v.isEmpty() || v == "0" || v == "off" || v == "false" || v == "no")
        return -1;
    *enabled = true;
    bool ok = false;
    const double ms = v.toDouble(&ok);
    return ok && ms > 0 && ms < 10 ? ms : -1; // -1: keep the default margin
}

RenderLate::RenderLate(QQuickWindow *window, QObject *parent)
    : QObject(parent), m_window(window)
{
    m_timer.setSingleShot(true);
    m_timer.setTimerType(Qt::PreciseTimer);
    connect(&m_timer, &QTimer::timeout, this, &RenderLate::release);
}

void RenderLate::setMarginMs(double ms)
{
    QMutexLocker lock(&m_mutex);
    m_sched.setMargin(qint64(ms * 1e6));
}

void RenderLate::setEnabled(bool on)
{
    if (on == m_enabled || !m_window)
        return;
    m_enabled = on;
    if (on) {
        QMutexLocker lock(&m_mutex);
        m_sched = FrameScheduler(m_sched.config()); // forget old timings
        lock.unlock();
        updateInterval();
        if (!m_connected) {
            m_connected = true;
            // Render thread, right after the scene graph's draw calls / after eglSwapBuffers.
            connect(m_window, &QQuickWindow::afterAnimating, this, [this] { // GUI thread, polish done
                if (m_live.load(std::memory_order_relaxed)) {
                    QMutexLocker l(&m_mutex);
                    m_sched.guiDone(nowNs());
                }
            }, Qt::DirectConnection);
            connect(m_window, &QQuickWindow::beforeFrameBegin, this, [this] {
                if (m_live.load(std::memory_order_relaxed)) {
                    QMutexLocker l(&m_mutex);
                    m_sched.renderBegin(nowNs());
                }
            }, Qt::DirectConnection);
            connect(m_window, &QQuickWindow::afterRendering, this, [this] {
                if (m_live.load(std::memory_order_relaxed)) {
                    QMutexLocker l(&m_mutex);
                    m_sched.cpuDone(nowNs());
                }
            }, Qt::DirectConnection);
            connect(m_window, &QQuickWindow::frameSwapped, this, [this] {
                if (m_live.load(std::memory_order_relaxed)) {
                    QMutexLocker l(&m_mutex);
                    m_sched.swapped(nowNs());
                }
            }, Qt::DirectConnection);
        }
        m_live = true;
        m_window->installEventFilter(this);
        qCInfo(lcRenderLate, "render late on (margin %.1f ms)", m_sched.config().marginNs / 1e6);
    } else {
        m_live = false;
        m_window->removeEventFilter(this);
        release();
        qCInfo(lcRenderLate, "render late off");
    }
}

void RenderLate::updateInterval()
{
    const QScreen *s = m_window ? m_window->screen() : nullptr;
    const qreal hz = s ? s->refreshRate() : 0;
    if (hz < 20 || hz > 300)
        return;
    const qint64 ns = qint64(1e9 / hz);
    QMutexLocker lock(&m_mutex);
    if (qAbs(ns - m_sched.config().intervalNs) > 50'000)
        m_sched.setInterval(ns);
}

int RenderLate::missedFrames() const
{
    QMutexLocker l(&m_mutex);
    return m_sched.missedFrames();
}

qint64 RenderLate::predictedCostNs() const
{
    QMutexLocker l(&m_mutex);
    return m_sched.predictedCost();
}

bool RenderLate::eventFilter(QObject *watched, QEvent *event)
{
    if (watched != m_window || event->type() != QEvent::UpdateRequest || m_passing || !m_enabled)
        return false;
    if (m_timer.isActive())
        return true; // one held-back request is enough; the delivery runs the whole frame
    updateInterval();
    const qint64 now = nowNs();
    qint64 delay;
    {
        QMutexLocker l(&m_mutex);
        delay = m_sched.plan(now);
        if (delay <= 0)
            m_sched.started(now);
    }
    if (delay <= 0) {
        ++m_immediateCount;
        return false;
    }
    ++m_delayedCount;
    m_held = true;
    m_timer.start(std::chrono::milliseconds(delay / 1'000'000)); // whole ms: up to 1 ms early, never late
    return true;
}

void RenderLate::release()
{
    m_timer.stop();
    if (!m_held || !m_window)
        return;
    m_held = false;
    {
        QMutexLocker l(&m_mutex);
        m_sched.started(nowNs());
    }
    // The request goes through the window's own event() without our filter, as if the
    // platform had just delivered it.
    QEvent ev(QEvent::UpdateRequest);
    m_passing = true;
    QCoreApplication::sendEvent(m_window, &ev);
    m_passing = false;
}
