// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QTimer>

#include <atomic>
#include <deque>

class QQuickWindow;

// Render late (roadmap P3): start the shell's frame just before the next vblank instead of
// right after the previous one, so touch input that arrives during the frame is still in it.
//
// Mechanism (see shell/README.md "Render late"): Qt's threaded render loop starts a frame when
// the GUI thread handles QEvent::UpdateRequest on the QQuickWindow (QQuickWindow::event ->
// QSGThreadedRenderLoop::handleUpdateRequest -> polishAndSync). That handler first flushes the
// frame-synchronous touch/mouse events, so everything that arrived before it is in the frame
// and everything after waits for the next one. RenderLate puts an event filter on the window,
// holds the UpdateRequest back until `vblank - predicted cost - margin` and then hands it on
// unchanged. Input and timers keep running meanwhile. Off (the default): the filter is not
// even installed.
//
// FrameScheduler is the pure part (no Qt window, injected clock) so it can be unit tested with
// synthetic timings. All times are nanoseconds on one monotonic clock.
class FrameScheduler
{
public:
    struct Config {
        qint64 intervalNs = 16'666'667;   // refresh period
        qint64 marginNs = 3'000'000;      // safety margin kept before the vblank
        int window = 32;                  // frames of cost history
        int minSamples = 8;               // no delay before this many frames were seen
        int holdoffFrames = 60;           // immediate frames after a miss
        int calibrateEvery = 180;         // delayed frames between two immediate calibration frames (3 s)
        qint64 idleResetNs = 500'000'000; // no swap for this long: phase unknown, start at once
        qint64 maxExtraMarginNs = 4'000'000;
    };

    FrameScheduler() = default;
    explicit FrameScheduler(const Config &c) : m_cfg(c) {}

    void setInterval(qint64 ns) { m_cfg.intervalNs = ns; m_interval = ns; }
    qint64 interval() const { return m_interval ? m_interval : m_cfg.intervalNs; } // refined estimate
    void setMargin(qint64 ns) { m_cfg.marginNs = ns; }
    const Config &config() const { return m_cfg; }

    // GUI thread, when an update request arrives: how long to hold it back (0 = start now).
    // 0 whenever delaying could cost a frame. The delay can exceed one interval (at most two):
    // the request arrives while the previous frame is still in flight, and the new frame is
    // shown on the vblank after that one, so it may start up to two periods from now.
    qint64 plan(qint64 nowNs);
    // GUI thread: the frame's work begins now (after the delay).
    void started(qint64 nowNs);
    // GUI thread: polish finished (afterAnimating).
    void guiDone(qint64 nowNs);
    // Render thread: the thread got to this frame (beforeFrameBegin), i.e. it left the previous swap.
    void renderBegin(qint64 nowNs);
    // Render thread: the CPU side of the frame (sync, render calls) is finished.
    void cpuDone(qint64 nowNs);
    // Render thread: eglSwapBuffers returned.
    void swapped(qint64 nowNs);

    // Introspection (tests, stats).
    qint64 predictedCost() const;               // high percentile of the recent costs, 0 if unknown
    qint64 effectiveMargin() const { return m_cfg.marginNs + m_extraMargin; }
    qint64 nextVblank(qint64 atOrAfterNs) const; // first estimated vblank >= argument
    bool phaseKnown() const { return m_havePhase; }
    int holdoff() const { return m_holdoff; }
    qint64 phase() const { return m_phase; }
    int missedFrames() const { return m_misses; }
    int delayedFrames() const { return m_delayed; }
    int immediateFrames() const { return m_immediate; }

private:
    void expireFlight(qint64 now);
    Config m_cfg;
    std::deque<qint64> m_costs;
    qint64 m_interval = 0;       // refined period, 0 = nominal
    qint64 m_lastTrusted = 0;
    qint64 m_phase = 0;          // an estimated vblank time
    bool m_havePhase = false;
    qint64 m_lastSwap = 0;
    struct Frame {
        qint64 start = 0, target = 0, gap = 0;
        qint64 guiCost = -1, renderBegin = 0;
        bool cpuDone = false;
    };
    std::deque<Frame> m_flight; // frames started and not yet swapped, oldest first
    bool m_justMissed = false;
    qint64 m_target = 0;         // vblank the frame being planned aims for, 0 = immediately
    bool m_prevImmediate = false;
    int m_holdoff = 0;
    int m_sinceCalibration = 0;
    qint64 m_extraMargin = 0;
    int m_misses = 0, m_delayed = 0, m_immediate = 0;
    int m_calibLeft = 0;
};

class RenderLate : public QObject
{
    Q_OBJECT
public:
    explicit RenderLate(QQuickWindow *window, QObject *parent = nullptr);

    // TESSERA_RENDER_LATE=<margin ms> (0 / off / false: disabled); -1 when unset.
    static double marginFromEnvironment(const QByteArray &value, bool *enabled);

    bool enabled() const { return m_enabled; }
    // Install / remove the hook. Disabling releases a held-back frame at once.
    void setEnabled(bool on);
    void setMarginMs(double ms);

    // Counters (any thread).
    int delayedFrames() const { return m_delayedCount; }
    int immediateFrames() const { return m_immediateCount; }
    int missedFrames() const;
    qint64 predictedCostNs() const;

    static qint64 nowNs();

    // Tests only: the scheduler, to seed timings. Not thread safe while frames render.
    FrameScheduler &schedulerForTest() { return m_sched; }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void release();
    void updateInterval();

    QPointer<QQuickWindow> m_window;
    mutable QMutex m_mutex; // the scheduler is fed from the render thread
    FrameScheduler m_sched;
    QTimer m_timer;
    bool m_enabled = false;
    bool m_passing = false;
    bool m_held = false;
    bool m_connected = false;
    std::atomic<int> m_delayedCount{0}, m_immediateCount{0};
    std::atomic<bool> m_live{false}; // the render-thread slots only feed the scheduler while on
};
