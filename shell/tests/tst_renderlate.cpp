// SPDX-License-Identifier: GPL-3.0-or-later
// Render late (src/renderlate.*): the predictor / scheduler math with synthetic timings, and
// that the window hook changes nothing while off.
#include <QCoreApplication>
#include <QEvent>
#include <QQuickWindow>
#include <QtTest>

#include <functional>

#include "renderlate.h"

namespace {

constexpr qint64 ms = 1'000'000;

enum class Swap { Blocking, Queued };

struct SimResult {
    int frames = 0, misses = 0, delayed = 0;
    double meanLatencyMs = 0;   // frame start -> photon
    double minSlackMs = 1e9;    // smallest (vblank - cpu end) over delayed frames
    qint64 phaseErrNs = 0;      // estimated phase vs the true grid at the end
    qint64 endT = 0;            // time of the last swap
};

// A continuously animating shell: the next update request comes right after each swap.
// Blocking: eglSwapBuffers returns at the vblank the frame is shown on.
// Queued: it returns when the render ends, but not before the previous flip completed
// (legacy KMS with one flip queued), so a late frame's swap time is not on a vblank.
SimResult simulate(FrameScheduler &s, Swap model, qint64 trueInterval, qint64 gridOrigin, int frames,
                   const std::function<qint64(int)> &cost, qint64 startAt = 0)
{
    SimResult r;
    qint64 request = startAt ? startAt : gridOrigin + 3 * trueInterval;
    qint64 prevDisplay = 0, prevSwap = 0;
    double latSum = 0;
    auto nextGrid = [&](qint64 x) { // first vblank >= x
        const qint64 d = x - gridOrigin;
        return gridOrigin + ((d + trueInterval - 1) / trueInterval) * trueInterval;
    };
    const int delayedBefore = s.delayedFrames();
    constexpr qint64 gui = 1 * ms; // polish
    for (int i = 0; i < frames; ++i) {
        // The request comes while the previous frame is still rendering or waiting in its swap
        // (it is posted right after that frame's sync); the frame starts after the delay.
        const qint64 d = s.plan(request);
        const qint64 start = request + d;
        s.started(start);
        s.guiDone(start + gui);
        const qint64 renderBegin = std::max(start + gui, prevSwap); // the render thread is busy until its swap returned
        s.renderBegin(renderBegin);
        const qint64 end = renderBegin + std::max<qint64>(cost(i) - gui, 0);
        s.cpuDone(end);
        qint64 swapReturn, display;
        if (model == Swap::Blocking) {
            display = std::max(nextGrid(end), prevDisplay + trueInterval);
            swapReturn = display;
        } else {
            swapReturn = std::max(end, prevDisplay);
            display = std::max(nextGrid(swapReturn + 1), prevDisplay + trueInterval);
        }
        if (d > 0)
            r.minSlackMs = std::min(r.minSlackMs, double(display - end) / ms);
        const int mb = s.missedFrames();
        s.swapped(swapReturn);
        if (qEnvironmentVariableIsSet("RL_DBG") && (s.missedFrames() != mb || i < 14)) qWarning("i=%d req=%.2f d=%.2f start=%.2f end=%.2f swap=%.2f disp=%.2f miss=%d", i, (request-gridOrigin)/1e6, d/1e6, (start-gridOrigin)/1e6, (end-gridOrigin)/1e6, (swapReturn-gridOrigin)/1e6, (display-gridOrigin)/1e6, s.missedFrames()!=mb);
        prevDisplay = display;
        prevSwap = swapReturn;
        latSum += double(display - start) / ms;
        request = renderBegin + 1 * ms; // sync done: the next update request
    }
    r.frames = frames;
    r.misses = s.missedFrames();
    r.delayed = s.delayedFrames() - delayedBefore;
    r.meanLatencyMs = latSum / frames;
    r.endT = prevSwap;
    const qint64 T = trueInterval;
    qint64 e = (s.nextVblank(prevSwap + 40 * T) - gridOrigin) % T; // the estimate, some frames ahead
    if (e > T / 2)
        e -= T;
    if (e < -T / 2)
        e += T;
    r.phaseErrNs = e;
    return r;
}

FrameScheduler::Config cfg(qint64 interval = 16'666'667)
{
    FrameScheduler::Config c;
    c.intervalNs = interval;
    c.marginNs = 2'000'000; // the tests below reason with 2 ms
    return c;
}

struct Counter : QObject {
    int n = 0;
    bool eventFilter(QObject *, QEvent *e) override
    {
        if (e->type() == QEvent::UpdateRequest)
            ++n;
        return false;
    }
};

} // namespace

class TstRenderLate : public QObject
{
    Q_OBJECT
private slots:
    void predictorIsHighPercentile()
    {
        FrameScheduler s(cfg());
        for (int i = 1; i <= 20; ++i) {
            s.started(i * 100 * ms);
            s.renderBegin(i * 100 * ms);
            s.cpuDone(i * 100 * ms + i * ms); // costs 1..20 ms
            s.swapped(i * 100 * ms + 50 * ms);
        }
        QCOMPARE(s.predictedCost(), 19 * ms); // 95th percentile, nearest rank of 20
        FrameScheduler empty(cfg());
        QCOMPARE(empty.predictedCost(), qint64(0));
    }

    void noDelayWithoutHistory()
    {
        FrameScheduler s(cfg());
        QCOMPARE(s.plan(1000 * ms), qint64(0)); // nothing known
        for (int i = 0; i < 20; ++i) { // costs known, but no calibrated swap yet
            s.started(i * 40 * ms);
            s.renderBegin(i * 40 * ms);
            s.cpuDone(i * 40 * ms + 3 * ms);
            s.swapped(i * 40 * ms + 4 * ms);
        }
        QVERIFY(!s.phaseKnown());
        QCOMPARE(s.plan(1000 * ms), qint64(0));
    }

    void blockingSwapEndsJustBeforeVblank()
    {
        FrameScheduler s(cfg());
        const SimResult r = simulate(s, Swap::Blocking, 16'666'667, 5 * ms, 600, [](int) { return 4 * ms; });
        QCOMPARE(r.misses, 0);
        QVERIFY2(r.delayed > 500, qPrintable(QString::number(r.delayed)));
        // 2 ms margin; calibration frames and ms-rounded timers are not in this model
        QVERIFY2(r.minSlackMs > 1.9 && r.minSlackMs < 2.6, qPrintable(QString::number(r.minSlackMs)));
        // Baseline: same shell, the scheduler never delays.
        FrameScheduler::Config off = cfg();
        off.minSamples = 1'000'000;
        FrameScheduler b(off);
        const SimResult base = simulate(b, Swap::Blocking, 16'666'667, 5 * ms, 600, [](int) { return 4 * ms; });
        QVERIFY2(r.meanLatencyMs < base.meanLatencyMs - 8,
                 qPrintable(QString("late %1 ms vs immediate %2 ms").arg(r.meanLatencyMs).arg(base.meanLatencyMs)));
        QVERIFY2(r.meanLatencyMs < 8.5, qPrintable(QString::number(r.meanLatencyMs))); // cost + margin
    }

    void queuedSwapKeepsTheVblankPhase()
    {
        // The swap returns when the render ends, so late frames' swap times are not on a
        // vblank; the calibration frames keep the estimate honest, also when the real refresh
        // rate (59.95 Hz) is 0.08% off the nominal one.
        const qint64 trueT = 16'680'000;
        FrameScheduler s(cfg(16'666'667));
        const SimResult r = simulate(s, Swap::Queued, trueT, 7 * ms, 3000, [](int) { return 3 * ms; });
        // The first calibrations still see the drift (3 s apart: 2.4 ms); a couple of fallbacks
        // are allowed while the period estimate settles, then none (checked below).
        QVERIFY2(r.misses <= 3, qPrintable(QString::number(r.misses)));
        const int missesSoFar = s.missedFrames();
        const SimResult more = simulate(s, Swap::Queued, trueT, 7 * ms, 3000, [](int) { return 3 * ms; }, r.endT);
        QCOMPARE(more.misses, missesSoFar);
        QVERIFY2(qAbs(r.phaseErrNs) < 2 * ms, qPrintable(QString::number(r.phaseErrNs)));
        QVERIFY(r.delayed > 2500);
    }

    void aSlowFrameFallsBackToImmediate()
    {
        FrameScheduler s(cfg());
        const SimResult r = simulate(s, Swap::Blocking, 16'666'667, 0, 205,
                                     [](int i) { return i == 200 ? 15 * ms : 4 * ms; });
        QVERIFY(r.misses >= 1);
        QVERIFY(s.holdoff() > 0);
        QVERIFY(s.effectiveMargin() > 2 * ms); // more margin after a miss
        // The next frames, inside the holdoff, are immediate.
        const SimResult next = simulate(s, Swap::Blocking, 16'666'667, 0, 30, [](int) { return 4 * ms; }, r.endT);
        QCOMPARE(next.delayed, 0);
    }

    void recoversAfterHoldoff()
    {
        FrameScheduler s(cfg());
        const SimResult a = simulate(s, Swap::Blocking, 16'666'667, 0, 230, [](int i) { return i == 100 ? 16 * ms : 4 * ms; });
        QVERIFY(s.missedFrames() >= 1);
        QCOMPARE(s.holdoff(), 0);
        const SimResult b = simulate(s, Swap::Blocking, 16'666'667, 0, 100, [](int) { return 4 * ms; }, a.endT);
        QVERIFY(b.delayed > 50);
        QCOMPARE(b.misses, a.misses); // no further misses
    }

    void neverDelaysFramesThatDoNotFit()
    {
        // 14 ms of work in a 16.7 ms frame: nothing to gain, everything to lose.
        FrameScheduler s(cfg());
        const SimResult r = simulate(s, Swap::Blocking, 16'666'667, 0, 300, [](int) { return 14 * ms; });
        QCOMPARE(r.delayed, 0);
        QCOMPARE(r.misses, 0);
    }

    void idleGapStartsAtOnce()
    {
        FrameScheduler s(cfg());
        const SimResult r = simulate(s, Swap::Blocking, 16'666'667, 0, 200, [](int) { return 4 * ms; });
        QVERIFY(s.plan(r.endT + 5 * ms) > 0);          // just after a swap: delays
        QCOMPARE(s.plan(r.endT + 1000 * ms), qint64(0)); // a second of idle: the phase is stale
    }

    void aRequestWithoutSwapDoesNotConfuseLaterFrames()
    {
        FrameScheduler s(cfg());
        const SimResult a = simulate(s, Swap::Blocking, 16'666'667, 0, 200, [](int) { return 4 * ms; });
        QCOMPARE(a.misses, 0);
        // An update request whose sync found nothing to draw: started (planned for a vblank),
        // but there is no renderBegin, no swap.
        qint64 t = a.endT + 2 * ms;
        s.plan(t);
        s.started(t);
        const SimResult b = simulate(s, Swap::Blocking, 16'666'667, 0, 200, [](int) { return 4 * ms; }, t + 50 * ms);
        QCOMPARE(b.misses, 0);
        QVERIFY(b.delayed > 100);
        QVERIFY(s.predictedCost() < 6 * ms);
    }

    void delayNeverReachesTwoIntervals()
    {
        FrameScheduler s(cfg());
        const SimResult r = simulate(s, Swap::Blocking, 16'666'667, 0, 200, [](int) { return 1 * ms; });
        for (qint64 off = 0; off < 40 * ms; off += 700'000)
            QVERIFY(s.plan(r.endT + off) < 2 * 16'666'667);
    }

    void delayNeverReachesOneInterval()
    {
        FrameScheduler s(cfg());
        const SimResult r = simulate(s, Swap::Blocking, 16'666'667, 0, 200, [](int) { return 1 * ms; });
        for (qint64 off = 0; off < 40 * ms; off += 700'000) {
            const qint64 d = s.plan(r.endT + off);
            QVERIFY(d >= 0 && d < 16'666'667);
        }
    }

    void hookIsInertWhileOff()
    {
        QQuickWindow window;
        Counter counter;
        window.installEventFilter(&counter);
        RenderLate late(&window);
        QVERIFY(!late.enabled());
        QEvent ev(QEvent::UpdateRequest);
        QCoreApplication::sendEvent(&window, &ev);
        QCOMPARE(counter.n, 1);
        QCOMPARE(late.delayedFrames(), 0);
        QCOMPARE(late.immediateFrames(), 0);
        // On and off again: also passes straight through, nothing left held back.
        late.setEnabled(true);
        late.setEnabled(false);
        QCoreApplication::sendEvent(&window, &ev);
        QCOMPARE(counter.n, 2);
    }

    void disablingWhileHeldDeliversAtOnce()
    {
        QQuickWindow window;
        Counter counter;
        window.installEventFilter(&counter);
        RenderLate late(&window);
        late.setEnabled(true);
        FrameScheduler &s = late.schedulerForTest();
        FrameScheduler probe(s.config());
        const qint64 span = simulate(probe, Swap::Blocking, 16'666'667, 0, 40, [](int) { return 4 * ms; }, 1000 * ms).endT
                            - 1000 * ms;
        const qint64 start = RenderLate::nowNs() - span;
        simulate(s, Swap::Blocking, 16'666'667, start, 40, [](int) { return 4 * ms; }, start);
        QEvent ev(QEvent::UpdateRequest);
        QCoreApplication::sendEvent(&window, &ev);
        QCOMPARE(counter.n, 0);                 // held (several ms)
        QCOMPARE(late.delayedFrames(), 1);
        late.setEnabled(false);
        QCOMPARE(counter.n, 1);                 // released immediately, not after the delay
        QTest::qWait(40);
        QCOMPARE(counter.n, 1);                 // and only once
    }

    void hookHoldsOneRequestAndReleasesIt()
    {
        QQuickWindow window;
        Counter counter;
        window.installEventFilter(&counter); // runs after RenderLate's filter
        RenderLate late(&window);
        late.setEnabled(true);
        // Seed the scheduler as if 40 animating frames of 4 ms just finished (ending now).
        FrameScheduler &s = late.schedulerForTest();
        FrameScheduler probe(s.config());
        const qint64 span = simulate(probe, Swap::Blocking, 16'666'667, 0, 40, [](int) { return 4 * ms; }, 1000 * ms).endT
                            - 1000 * ms;
        const qint64 start = RenderLate::nowNs() - span;
        simulate(s, Swap::Blocking, 16'666'667, start, 40, [](int) { return 4 * ms; }, start);
        QVERIFY(s.phaseKnown());

        QEvent ev(QEvent::UpdateRequest);
        QCoreApplication::sendEvent(&window, &ev);
        QCOMPARE(counter.n, 0);                 // held back (about 10 ms)
        QCOMPARE(late.delayedFrames(), 1);
        QCoreApplication::sendEvent(&window, &ev);
        QCOMPARE(counter.n, 0);                 // duplicates are absorbed
        QCOMPARE(late.delayedFrames(), 1);
        QTRY_COMPARE_WITH_TIMEOUT(counter.n, 1, 100); // released once, to the window
        QTest::qWait(30);
        QCOMPARE(counter.n, 1);
        // Turning it off while one is held releases it at once.
        late.schedulerForTest(); // (state kept; only the held request matters)
        late.setEnabled(false);
        QCoreApplication::sendEvent(&window, &ev);
        QCOMPARE(counter.n, 2);
    }
};

QTEST_MAIN(TstRenderLate)
#include "tst_renderlate.moc"
