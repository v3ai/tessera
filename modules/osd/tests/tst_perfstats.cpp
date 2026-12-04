// SPDX-License-Identifier: GPL-3.0-or-later
// Performance overlay: the statistics math on fed timestamps, the GPU probe on a fake sysfs tree,
// and the promise that an idle shell showing the overlay renders no frames and that its own
// updates never start a repaint loop.
#include <QDir>
#include <QFile>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QtTest>

#include "framestats.h"
#include "gpuprobe.h"
#include "hitch.h"
#include "launch.h"
#include "perfstats.h"

namespace {
constexpr qint64 kMs = 1'000'000;
constexpr double kVsync = 1000.0 / 60;

QVector<qint64> steady(int frames, double stepMs, qint64 startNs = 0)
{
    QVector<qint64> v;
    for (int i = 0; i < frames; ++i)
        v << startNs + qint64(i * stepMs * kMs);
    return v;
}

void write(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY(f.open(QIODevice::WriteOnly));
    f.write(data);
}
} // namespace

class TestPerfStats : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // ---------------------------------------------------------------- math
    void steadySixtyFps()
    {
        const QVector<qint64> s = steady(61, 1000.0 / 60);        // 0 .. 1000 ms
        const FrameStats r = computeFrameStats(s, s.last(), 1000 * kMs, kVsync);
        QVERIFY(!r.idle);
        QCOMPARE(r.fps, 60);
        QVERIFY(qAbs(r.medianMs - 16.667) < 0.01);
        QVERIFY(qAbs(r.worstMs - 16.667) < 0.01);
        QCOMPARE(r.dropped, 0);
    }

    void stallsCountAsDropped()
    {
        // 30 frames at 16.7 ms, one 50 ms hitch, one 26 ms (> 1.5 x 16.67 = 25), one 24 ms (not dropped).
        QVector<qint64> s = steady(30, 1000.0 / 60);
        s << s.last() + 50 * kMs;
        s << s.last() + 26 * kMs;
        s << s.last() + 24 * kMs;
        const FrameStats r = computeFrameStats(s, s.last(), 1000 * kMs, kVsync);
        QCOMPARE(r.fps, 33);
        QCOMPARE(r.dropped, 2);
        QVERIFY(qAbs(r.worstMs - 50) < 0.01);
        QVERIFY(qAbs(r.medianMs - 16.667) < 0.01);
    }

    void medianOfEvenCountIsTheMiddlePairMean()
    {
        const QVector<qint64> s{0, 10 * kMs, 30 * kMs, 60 * kMs, 100 * kMs};   // 10, 20, 30, 40
        const FrameStats r = computeFrameStats(s, 100 * kMs, 1000 * kMs, kVsync);
        QVERIFY(qAbs(r.medianMs - 25) < 0.001);
        QVERIFY(qAbs(r.worstMs - 40) < 0.001);
        QCOMPARE(r.dropped, 2);       // 30 and 40 ms
    }

    void onlyTheLastSecondCounts()
    {
        // Busy for the first second, then 1.5 s of nothing: idle, not 1 s of dropped frames.
        const QVector<qint64> s = steady(61, 1000.0 / 60);
        const FrameStats idle = computeFrameStats(s, 2500 * kMs, 1000 * kMs, kVsync);
        QVERIFY(idle.idle);
        QCOMPARE(idle.fps, 0);
        QCOMPARE(idle.dropped, 0);
        // Half a second later than the last frame: the older half of the window still counts.
        const FrameStats half = computeFrameStats(s, 1500 * kMs, 1000 * kMs, kVsync);
        QVERIFY(!half.idle);
        QCOMPARE(half.fps, 30);
    }

    void idleGapIsNotAStall()
    {
        // An animation, 2 s of nothing, a second animation: the gap is neither worst nor dropped.
        QVector<qint64> s = steady(10, 1000.0 / 60);
        s << steady(10, 1000.0 / 60, 3000 * kMs);
        const FrameStats r = computeFrameStats(s, 3000 * kMs + 150 * kMs, 1000 * kMs, kVsync);
        QCOMPARE(r.fps, 10);
        QCOMPARE(r.dropped, 0);
        QVERIFY(r.worstMs < 17);
    }

    void singleFrameHasNoIntervals()
    {
        const FrameStats r = computeFrameStats({500 * kMs}, 800 * kMs, 1000 * kMs, kVsync);
        QVERIFY(!r.idle);
        QCOMPARE(r.fps, 1);
        QCOMPARE(r.medianMs, 0.0);
        QCOMPARE(r.dropped, 0);
    }

    void emptyIsIdle()
    {
        QVERIFY(computeFrameStats({}, 1000 * kMs, 1000 * kMs, kVsync).idle);
    }

    // ---------------------------------------------------------------- GPU probe
    void gpuProbeNotAvailable()
    {
        QTemporaryDir root;
        GpuProbe p(root.path());
        const GpuProbe::Reading r = p.read(1'000 * kMs);
        QCOMPARE(r.loadPercent, -1);
        QCOMPARE(r.clockMHz, -1);
    }

    void gpuProbeDevfreqLoadAndClock()
    {
        QTemporaryDir root;
        const QString d = root.path() + "/sys/class/devfreq/3d00000.gpu";
        write(d + "/cur_freq", "650000000\n");
        write(d + "/load", "37@650000000\n");
        write(root.path() + "/sys/class/devfreq/soc:ddr/cur_freq", "1000000000\n");   // not the GPU
        GpuProbe p(root.path());
        const GpuProbe::Reading r = p.read(0);
        QCOMPARE(r.clockMHz, 650);
        QCOMPARE(r.loadPercent, 37);
    }

    void gpuProbeDrmDevfreqPath()
    {
        QTemporaryDir root;
        write(root.path() + "/sys/class/drm/card0/device/devfreq/3d00000.gpu/cur_freq", "400000000");
        GpuProbe p(root.path());
        QCOMPARE(p.read(0).clockMHz, 400);
    }

    void gpuProbeKgsl()
    {
        QTemporaryDir root;
        write(root.path() + "/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage", "12 %\n");
        write(root.path() + "/sys/class/kgsl/kgsl-3d0/clock_mhz", "430\n");
        GpuProbe p(root.path());
        const GpuProbe::Reading r = p.read(0);
        QCOMPARE(r.loadPercent, 12);
        QCOMPARE(r.clockMHz, 430);
    }

    void gpuProbeFdinfoBusyTime()
    {
        QTemporaryDir root;
        const QString d = root.path() + "/proc/self/fdinfo/";
        auto info = [&](qint64 ns) {
            return QByteArray("pos:\t0\ndrm-driver:\tmsm\ndrm-client-id:\t7\ndrm-engine-gpu:\t" + QByteArray::number(ns) + " ns\n");
        };
        write(d + "12", info(1'000 * kMs));
        write(d + "13", info(1'000 * kMs));                   // the same client again: counted once
        write(d + "14", "pos:\t0\ndrm-driver:\ti915\ndrm-engine-gfx:\t999999999 ns\n");
        GpuProbe p(root.path());
        QCOMPARE(p.read(10'000 * kMs).loadPercent, -1);       // first read: nothing to compare to
        write(d + "12", info(1'250 * kMs));
        write(d + "13", info(1'250 * kMs));
        QCOMPARE(p.read(10'500 * kMs).loadPercent, 50);       // 250 ms busy of 500 ms
    }


    // ---------------------------------------------------------------- hitch math
    // A frame after `prevNs` with phases gui / render / present (ms).
    static FrameTiming frame(qint64 prevNs, double gui, double render, double present)
    {
        FrameTiming t;
        t.prevSwapNs = prevNs;
        t.syncBeginNs = prevNs + qint64(gui * 0.8 * kMs);
        t.syncEndNs = prevNs + qint64(gui * kMs);
        t.renderEndNs = t.syncEndNs + qint64(render * kMs);
        t.swapNs = t.renderEndNs + qint64(present * kMs);
        t.guiBusyNs = qint64(gui * kMs);             // the GUI thread was busy for its whole phase
        return t;
    }

    void hitchIsIntervalBeyondOneVsync()
    {
        const FrameVerdict ok = judgeFrame(frame(1000 * kMs, 3, 4, 9.6), kVsync);       // 16.6 ms
        QVERIFY(ok.counted);
        QCOMPARE(ok.lateMs, 0.0);
        QCOMPARE(ok.cause, HitchCause::None);
        const FrameVerdict jitter = judgeFrame(frame(1000 * kMs, 3, 4, 17), kVsync);    // 24 ms: under 1.5 vsync
        QCOMPARE(jitter.lateMs, 0.0);
        const FrameVerdict miss = judgeFrame(frame(1000 * kMs, 3, 4, 26.3), kVsync);    // 33.3 ms: one vsync late
        QVERIFY(qAbs(miss.intervalMs - 33.3) < 0.01);
        QVERIFY(qAbs(miss.lateMs - 16.67) < 0.05);
        // The first frame after a still period has no interval and is no hitch.
        FrameTiming first;
        first.prevSwapNs = 1000 * kMs;
        first.swapNs = 1900 * kMs;
        QVERIFY(!judgeFrame(first, kVsync).counted);
        FrameTiming none;
        none.swapNs = 5 * kMs;
        QVERIFY(!judgeFrame(none, kVsync).counted);
    }

    void hitchUsesTheScreensVsync()
    {
        // 90 Hz: 11.1 ms. A 22 ms frame is one vsync late there, not late at 60 Hz.
        const FrameTiming t = frame(1000 * kMs, 3, 4, 15);
        QCOMPARE(judgeFrame(t, kVsync).lateMs, 0.0);
        QVERIFY(qAbs(judgeFrame(t, 1000.0 / 90).lateMs - 10.9) < 0.1);
    }

    void causeIsTheLongestPhase()
    {
        QCOMPARE(judgeFrame(frame(1000 * kMs, 30, 3, 2), kVsync).cause, HitchCause::Gui);
        QCOMPARE(judgeFrame(frame(1000 * kMs, 3, 30, 2), kVsync).cause, HitchCause::Render);
        QCOMPARE(judgeFrame(frame(1000 * kMs, 3, 4, 30), kVsync).cause, HitchCause::Present);
        // No usable stamps (a test feed, a render-only frame): late, cause unknown.
        FrameTiming bare;
        bare.prevSwapNs = 1000 * kMs;
        bare.swapNs = 1040 * kMs;
        const FrameVerdict v = judgeFrame(bare, kVsync);
        QVERIFY(v.lateMs > 20);
        QCOMPARE(v.cause, HitchCause::None);
        // Stale stamps of an older frame (before the previous swap) are ignored, not misread.
        FrameTiming stale = frame(1000 * kMs, 3, 4, 30);
        stale.syncBeginNs = 900 * kMs;
        stale.syncEndNs = 905 * kMs;
        stale.guiBusyNs = -1;
        const FrameVerdict s = judgeFrame(stale, kVsync);
        QCOMPARE(s.guiMs, 0.0);
        QCOMPARE(s.cause, HitchCause::Present);
    }

    void windowSumsLateTimePerSecond()
    {
        HitchTracker tr(kVsync);
        qint64 t = 1000 * kMs;
        FrameTiming first;
        first.swapNs = t;
        tr.addFrame(first);
        for (int i = 0; i < 59; ++i) {
            const FrameTiming f = frame(t, 3, 4, i == 10 || i == 40 ? 26.3 : 9.6);   // two 16.7 ms hitches
            tr.addFrame(f);
            t = f.swapNs;
        }
        const HitchTracker::Window w = tr.window(t, 1'000'000'000);
        QCOMPARE(w.late, 2);
        QVERIFY2(w.hitch > 25 && w.hitch < 40, qPrintable(QString::number(w.hitch)));
        QCOMPARE(w.render + w.gui, 0.0);
        QVERIFY(qAbs(w.present - w.hitch) < 0.01);
    }

    void segmentsPerInteractionWithNames()
    {
        HitchTracker tr(kVsync);
        qint64 t = 10'000 * kMs;
        tr.note("switcher-open", t - 50 * kMs);                    // just before the first frame
        FrameTiming first;
        first.swapNs = t;
        tr.addFrame(first);
        for (int i = 0; i < 30; ++i) {
            const FrameTiming f = frame(t, i == 5 ? 40 : 3, 4, 9.6);
            tr.addFrame(f);
            t = f.swapNs;
            if (i == 3)
                tr.note("cc-open", t);
        }
        QVERIFY(tr.segmentOpen());
        QVERIFY(tr.takeFinished().isEmpty());
        tr.closeIfIdle(t + 100 * kMs);
        QVERIFY(tr.takeFinished().isEmpty());                       // not idle yet
        tr.closeIfIdle(t + 600 * kMs);
        const auto segs = tr.takeFinished();
        QCOMPARE(segs.size(), 1);
        QCOMPARE(segs[0].names, QStringLiteral("switcher-open+cc-open"));
        QCOMPARE(segs[0].frames, 31);
        QCOMPARE(segs[0].late, 1);
        QCOMPARE(segs[0].gui, 1);
        QVERIFY(segs[0].worstMs > 50);
        QVERIFY(segs[0].hitchPerSec() > 20 && segs[0].hitchPerSec() < 80);
        QVERIFY(segs[0].line().contains("name=switcher-open+cc-open"));
        QVERIFY(segs[0].line().contains("hitch="));
        // A second interaction after the gap is its own segment; an old name does not leak into it.
        qint64 u = t + 3000 * kMs;
        FrameTiming again;
        again.swapNs = u;
        tr.addFrame(again);
        for (int i = 0; i < 10; ++i) {
            const FrameTiming f = frame(u, 3, 4, 9.6);
            tr.addFrame(f);
            u = f.swapNs;
        }
        tr.closeIfIdle(u + 600 * kMs);
        const auto second = tr.takeFinished();
        QCOMPARE(second.size(), 1);
        QVERIFY(second[0].names.isEmpty());
        QCOMPARE(second[0].late, 0);
    }

    void tinySegmentsAreNotLogged()
    {
        HitchTracker tr(kVsync);
        FrameTiming first;
        first.swapNs = 1000 * kMs;
        tr.addFrame(first);
        tr.addFrame(frame(1000 * kMs, 3, 4, 9));
        tr.closeIfIdle(5000 * kMs);
        QVERIFY(tr.takeFinished().isEmpty());
    }

    void stallDetector()
    {
        HitchTracker tr(kVsync);
        tr.note("home-page", 990 * kMs);
        qint64 t = 1000 * kMs;
        FrameTiming first;
        first.swapNs = t;
        tr.addFrame(first);
        for (int i = 0; i < 10; ++i) {
            const FrameTiming f = frame(t, 3, 4, 9.6);
            tr.addFrame(f);
            t = f.swapNs;
        }
        QVERIFY(tr.takeStalls().isEmpty());
        // The GUI thread is busy for 90 ms before it synchronizes.
        FrameTiming s = frame(t, 90, 4, 9);
        s.syncBeginNs = t + 80 * kMs;
        tr.addFrame(s);
        const auto stalls = tr.takeStalls();
        QCOMPARE(stalls.size(), 1);
        QVERIFY(qAbs(stalls[0].ms - 90) < 0.01);
        QCOMPARE(stalls[0].during, QStringLiteral("home-page"));
        // Rate limited: another one right after is not reported again.
        t = s.swapNs;
        FrameTiming s2 = frame(t, 90, 4, 9);
        s2.syncBeginNs = t + 80 * kMs;
        tr.addFrame(s2);
        QVERIFY(tr.takeStalls().isEmpty());
        // A render thread delay is no GUI stall.
        t = s2.swapNs;
        for (int i = 0; i < 40; ++i) {                              // past the rate limit
            const FrameTiming f = frame(t, 3, 4, 9.6);
            tr.addFrame(f);
            t = f.swapNs;
        }
        const FrameTiming slowRender = frame(t, 3, 70, 9);
        tr.addFrame(slowRender);
        QVERIFY(tr.takeStalls().isEmpty());
        // The first frame after a still period (a tap after the last frame) is no stall either.
        FrameTiming tap = frame(slowRender.swapNs + 1000 * kMs, 90, 4, 9);
        tap.prevSwapNs = slowRender.swapNs;
        tr.addFrame(tap);
        QVERIFY(tr.takeStalls().isEmpty());
    }

    // ---------------------------------------------------------------- launch timeline
    void launchTimeline()
    {
        LaunchTimeline l;
        l.tap("notes", 1000 * kMs, false);
        l.swapped(1017 * kMs);                                      // splash frame
        l.swapped(1033 * kMs);
        l.mapped("notes", 1300 * kMs);                              // first buffer
        l.swapped(1317 * kMs);                                      // shown
        l.commit("notes", 1400 * kMs);
        l.tick(1500 * kMs);
        QVERIFY(l.takeFinished().isEmpty());                        // not quiet for 500 ms yet
        l.tick(1900 * kMs);
        const auto done = l.takeFinished();
        QCOMPARE(done.size(), 1);
        QCOMPARE(done[0].splashMs, 17);
        QCOMPARE(done[0].firstBufferMs, 300);
        QCOMPARE(done[0].shownMs, 317);
        QCOMPARE(done[0].settledMs, 400);
        QCOMPARE(done[0].line(), QStringLiteral("launch app=notes splash=17 firstBuffer=300 shown=317 settled=400"));
        QVERIFY(!l.active());
    }

    void launchTimeoutAndWarm()
    {
        LaunchTimeline l;
        l.tap("ghost", 0, false);
        l.swapped(20 * kMs);
        l.tick(9000 * kMs);
        QVERIFY(l.takeFinished().isEmpty());
        l.tick(10'000 * kMs);
        const auto done = l.takeFinished();
        QCOMPARE(done.size(), 1);
        QCOMPARE(done[0].line(), QStringLiteral("launch app=ghost splash=20 firstBuffer=n/a shown=n/a settled=n/a"));
        l.tap("mail", 100 * kMs, true);                             // already running
        l.swapped(117 * kMs);
        l.tick(700 * kMs);
        const auto warm = l.takeFinished();
        QCOMPARE(warm.size(), 1);
        QCOMPARE(warm[0].firstBufferMs, 0);
        QCOMPARE(warm[0].shownMs, 17);
        QVERIFY(warm[0].line().endsWith("warm=1"));
    }

    // ---------------------------------------------------------------- PerfStats: log and zero cost
    void logCarriesHitchSegmentsAndLaunches()
    {
        QTemporaryDir state;
        const QString path = state.path() + "/perf.log";
        qputenv("TESSERA_PERF_LOG", path.toLocal8Bit());
        {
            PerfStats ps;
            ps.setVsyncOverride(kVsync);
            ps.setActive(true);
            QTest::qWait(1000);                           // the clock starts at 0: make room before now
            qint64 t = ps.nowNs() - 800 * kMs;            // the frames lie in the past of publish()
            ps.noteInteraction("switcher-open");
            ps.launchTapped("notes");
            FrameTiming first;
            first.swapNs = t;
            ps.recordTiming(first);
            for (int i = 0; i < 40; ++i) {
                const FrameTiming f = frame(t, 3, 4, i == 20 ? 26.3 : 9.6);
                ps.recordTiming(f);
                t = f.swapNs;
            }
            ps.recordFrame(ps.nowNs() + 2 * kMs);         // the splash frame
            ps.windowMapped("notes", nullptr);
            ps.recordFrame(ps.nowNs() + 40 * kMs);        // the frame that shows the window
            ps.publish();
            QVERIFY(ps.hitchMs() > 0);
            QVERIFY(ps.hitchPresentMs() > 0);
            QTRY_VERIFY_WITH_TIMEOUT(ps.lastLaunch().startsWith("launch app=notes"), 3000);
            QVERIFY(ps.lastLaunch().contains("splash="));
        }
        qunsetenv("TESSERA_PERF_LOG");
        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray log = f.readAll();
        QVERIFY2(log.contains(" hitch="), log.constData());
        QVERIFY(log.contains("launch app=notes"));
    }

    void inactiveCostsNothing()
    {
        PerfStats ps;
        ps.noteInteraction("x");
        ps.launchTapped("notes");
        ps.windowMapped("notes", nullptr);
        QVERIFY(ps.lastLaunch().isEmpty());
        QVERIFY(ps.hitchMs() == 0);
        QVERIFY(!ps.active());
    }

    // ---------------------------------------------------------------- which intervals count
    static void feed(PerfStats &ps, qint64 &t, int n, double stepMs = 1000.0 / 60)
    {
        for (int i = 0; i < n; ++i) {
            FrameTiming f = frame(t, 3, 4, stepMs - 7);
            ps.recordTiming(f);
            t = f.swapNs;
        }
    }

    // A pause between two animations (or one repaint long after things settled) is not a frame
    // interval: no worst, no drop, no hitch.
    void gapBetweenAnimationsIsNotCounted()
    {
        PerfStats ps;
        ps.setVsyncOverride(kVsync);
        ps.setActive(true);
        QTest::qWait(1000);
        qint64 t = ps.nowNs() - 900 * kMs;
        FrameTiming first;
        first.swapNs = t;
        ps.recordTiming(first);
        feed(ps, t, 20);
        // 250 ms of nothing, then one repaint (a little work, mostly waiting for the vsync), then more frames.
        FrameTiming repaint;
        repaint.prevSwapNs = t;
        repaint.syncBeginNs = t + 244 * kMs;
        repaint.syncEndNs = t + 246 * kMs;
        repaint.renderEndNs = t + 249 * kMs;
        repaint.swapNs = t + 262 * kMs;
        repaint.guiBusyNs = 3 * kMs;
        ps.recordTiming(repaint);
        t = repaint.swapNs;
        feed(ps, t, 20);
        ps.publish();
        QVERIFY2(ps.worstMs() < 20, qPrintable(QString::number(ps.worstMs())));
        QCOMPARE(ps.dropped(), 0);
        QCOMPARE(ps.hitchMs(), 0.0);
        QCOMPARE(ps.stallMs() < 5, true);
    }

    // A stall during an animation is counted: the GUI thread was busy for most of the interval.
    void stallDuringAnimationIsCounted()
    {
        PerfStats ps;
        ps.setVsyncOverride(kVsync);
        ps.setActive(true);
        QTest::qWait(1000);
        qint64 t = ps.nowNs() - 900 * kMs;
        FrameTiming first;
        first.swapNs = t;
        ps.recordTiming(first);
        feed(ps, t, 20);
        const FrameTiming stall = frame(t, 130, 4, 9);       // GUI busy 130 ms, then render and present
        ps.recordTiming(stall);
        t = stall.swapNs;
        feed(ps, t, 20);
        ps.publish();
        QVERIFY2(ps.worstMs() > 140, qPrintable(QString::number(ps.worstMs())));
        QCOMPARE(ps.dropped(), 1);
        QVERIFY(ps.hitchMs() > 100);
        QVERIFY2(ps.stallMs() > 125, qPrintable(QString::number(ps.stallMs())));
        QVERIFY(ps.hitchGuiMs() > 100);
    }

    // A GPU bound frame (long render / present, GUI idle) is a frame interval too.
    void gpuBoundFrameIsCounted()
    {
        FrameTiming t = frame(1000 * kMs, 3, 5, 80);          // 88 ms, GUI quiet
        const FrameVerdict v = judgeFrame(t, kVsync);
        QVERIFY(v.counted);
        QCOMPARE(v.cause, HitchCause::Present);
        QVERIFY(v.lateMs > 70);
    }

    void fingerDownCountsShortGapsOnly()
    {
        FrameTiming bare;
        bare.prevSwapNs = 1000 * kMs;
        bare.swapNs = 1200 * kMs;
        QVERIFY(!judgeFrame(bare, kVsync).counted);
        bare.touching = true;
        QVERIFY(judgeFrame(bare, kVsync).counted);
        bare.swapNs = 1400 * kMs;                             // 400 ms: a held finger, not a stall
        QVERIFY(!judgeFrame(bare, kVsync).counted);
    }

    // ---------------------------------------------------------------- GPU probe off the GUI thread
    void probeNeverRunsOnTheGuiThread()
    {
        QTemporaryDir root;
        write(root.path() + "/sys/class/kgsl/kgsl-3d0/clock_mhz", "430\n");
        PerfStats ps;
        ps.setGpuRoot(root.path());
        ps.setActive(true);
        QVERIFY(!ps.probeThread());
        ps.recordFrame(ps.nowNs());
        ps.publish();
        QTRY_VERIFY_WITH_TIMEOUT(ps.probeThread() != nullptr, 3000);
        QVERIFY(ps.probeThread() != QThread::currentThread());
        QVERIFY(ps.probeThread() != qApp->thread());
        QTRY_COMPARE_WITH_TIMEOUT(ps.gpuMHz(), 430, 3000);
    }

    void probeCachesDrmFds()
    {
        QTemporaryDir root;
        const QString p = root.path();
        auto info = [&](qint64 ns, int client) {
            return QByteArray("drm-driver:\tmsm\ndrm-client-id:\t" + QByteArray::number(client) + "\ndrm-engine-gpu:\t"
                              + QByteArray::number(ns) + " ns\n");
        };
        QDir().mkpath(p + "/proc/self/fd");
        QVERIFY(QFile::link("/dev/dri/card0", p + "/proc/self/fd/5"));
        QVERIFY(QFile::link("/tmp/not-drm", p + "/proc/self/fd/6"));
        QVERIFY(QFile::link("/dev/dri/renderD128", p + "/proc/self/fd/7"));
        write(p + "/proc/self/fdinfo/5", info(1000 * kMs, 1));
        write(p + "/proc/self/fdinfo/6", info(900'000 * kMs, 2));    // not a DRM fd: never read
        write(p + "/proc/self/fdinfo/7", info(1000 * kMs, 3));
        GpuProbe pr(p);
        QCOMPARE(pr.read(10'000 * kMs).loadPercent, -1);
        write(p + "/proc/self/fdinfo/5", info(1100 * kMs, 1));
        write(p + "/proc/self/fdinfo/6", info(950'000 * kMs, 2));
        write(p + "/proc/self/fdinfo/7", info(1100 * kMs, 3));
        QCOMPARE(pr.read(10'500 * kMs).loadPercent, 40);              // 200 ms of 500 ms: only fds 5 and 7
        // The fd table changed size: it is resolved again and a new DRM fd counts.
        QVERIFY(QFile::link("/dev/dri/card1", p + "/proc/self/fd/8"));
        write(p + "/proc/self/fdinfo/8", info(0, 4));
        pr.read(11'000 * kMs);                                        // new total, new baseline
        write(p + "/proc/self/fdinfo/8", info(250 * kMs, 4));
        QCOMPARE(pr.read(11'500 * kMs).loadPercent, 50);
    }


    // The overlay's own cost on the GUI thread, on a fake tree shaped like the phone's: 79 fds, 4 of them
    // DRM. Before: every sample read all 79 fdinfo files on the GUI thread. Now: the worker reads the 4 DRM
    // fdinfo files, publish() only posts a request. (tmpfs: the kernel-side GEM walk of the real fdinfo is
    // not modelled, so the real saving is larger.)
    void publishCostOnTheGuiThread()
    {
        QTemporaryDir root;
        const QString p = root.path();
        QDir().mkpath(p + "/proc/self/fd");
        const QByteArray plain("pos:\t0\nflags:\t02\nmnt_id:\t23\nino:\t1234\n");
        for (int fd = 3; fd < 82; ++fd) {
            const bool drm = fd < 7;
            QVERIFY(QFile::link(drm ? "/dev/dri/card0" : "/tmp/other", p + "/proc/self/fd/" + QString::number(fd)));
            write(p + "/proc/self/fdinfo/" + QString::number(fd),
                  drm ? QByteArray("drm-driver:\tmsm\ndrm-client-id:\t" + QByteArray::number(fd) + "\ndrm-engine-gpu:\t1000 ns\n")
                      : plain + QByteArray(2000, 'x'));
        }
        // Old behaviour: read every fdinfo file (no fd table) on the calling thread.
        QTemporaryDir flat;
        for (int fd = 3; fd < 82; ++fd) {
            QFile f(p + "/proc/self/fdinfo/" + QString::number(fd));
            QVERIFY(f.open(QIODevice::ReadOnly));
            write(flat.path() + "/proc/self/fdinfo/" + QString::number(fd), f.readAll());
        }
        GpuProbe oldWay(flat.path());
        oldWay.read(0);
        QElapsedTimer t;
        t.start();
        for (int i = 1; i <= 20; ++i)
            oldWay.read(i * 500 * kMs);
        const double oldMs = t.nsecsElapsed() / 20e6;

        GpuProbe cached(p);
        cached.read(0);
        t.restart();
        for (int i = 1; i <= 20; ++i)
            cached.read(i * 500 * kMs);
        const double cachedMs = t.nsecsElapsed() / 20e6;

        PerfStats ps;
        ps.setGpuRoot(p);
        ps.setActive(true);
        ps.recordFrame(ps.nowNs());
        ps.publish();                                     // warm up
        QTest::qWait(50);
        double worstPublishMs = 0;
        for (int i = 0; i < 20; ++i) {
            ps.recordFrame(ps.nowNs());
            t.restart();
            ps.publish();
            worstPublishMs = qMax(worstPublishMs, t.nsecsElapsed() / 1e6);
            QTest::qWait(30);
        }
        qInfo("probe read on the GUI thread, all 79 fdinfo files: %.3f ms; cached 4 DRM fds (now on the worker): %.3f ms; "
              "publish() on the GUI thread, worst of 20: %.3f ms", oldMs, cachedMs, worstPublishMs);
        QVERIFY(cachedMs < oldMs);
        QVERIFY2(worstPublishMs < 5, qPrintable(QString::number(worstPublishMs)));
    }


    // The GUI thread's busy time is measured with a heartbeat: a handler that blocks the event loop for
    // 120 ms shows up as at least ~120 ms.
    void heartbeatMeasuresGuiBusyTime()
    {
        PerfStats ps;
        ps.setActive(true);
        ps.recordFrame(ps.nowNs());                        // frames flow: the heartbeat starts
        QTest::qWait(150);
        const qint64 before = ps.guiBusyNs();
        QElapsedTimer spin;
        spin.start();
        while (spin.elapsed() < 120) {}                    // the GUI thread is stuck
        QTest::qWait(50);                                  // queued beats arrive
        const double busyMs = (ps.guiBusyNs() - before) / 1e6;
        QVERIFY2(busyMs > 100, qPrintable(QString::number(busyMs)));   // no upper bound: a loaded host adds more
    }


    // ---------------------------------------------------------------- idle
    // An idle window showing the overlay renders nothing, and after an animation the overlay's own
    // updates stop by themselves: no repaint loop, at most ~2 republishes a second while busy.
    void noRepaintLoop()
    {
        QTemporaryDir state;
        qputenv("TESSERA_PERF_LOG", (state.path() + "/perf.log").toLocal8Bit());

        QQmlEngine engine;
        engine.addImportPath(qEnvironmentVariable("TESSERA_QML_DIR"));
        QQmlComponent c(&engine);
        c.setData("import QtQuick\nimport Tessera.Core\nimport Tessera.Osd\n"
                  "Window { width: 393; height: 851; visible: true\n"
                  "  Rectangle { id: r; objectName: 'mover'; width: 40; height: 40; color: 'red'\n"
                  "    NumberAnimation on x { id: a; running: false; from: 0; to: 300; duration: 1500 } }\n"
                  "  PerfOverlay { objectName: 'perfOverlay'; anchors.fill: parent }\n"
                  "  function go() { a.running = true } }",
                  QUrl(QStringLiteral("qrc:/tst_perfstats/Host.qml")));
        std::unique_ptr<QObject> obj(c.create());
        QVERIFY2(obj, qPrintable(c.errorString()));
        auto *window = qobject_cast<QQuickWindow *>(obj.get());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        auto *overlay = window->findChild<QQuickItem *>(QStringLiteral("perfOverlay"));
        QVERIFY(overlay);
        auto *stats = overlay->property("stats").value<PerfStats *>();
        QVERIFY(stats);
        QVERIFY(stats->active());

        std::atomic<int> frames{0};
        connect(window, &QQuickWindow::frameSwapped, this, [&] { ++frames; }, Qt::DirectConnection);

        // Idle with the overlay on screen: nothing renders.
        QTest::qWait(1500);
        frames = 0;
        QTest::qWait(2000);
        QCOMPARE(frames.load(), 0);
        QVERIFY(stats->idle());

        // An animation: frames flow, the numbers show, and are republished at most ~2 x per second.
        const int updatesBefore = stats->updates();
        QMetaObject::invokeMethod(obj.get(), "go");
        QTRY_VERIFY_WITH_TIMEOUT(frames.load() > 5, 3000);
        QTRY_VERIFY_WITH_TIMEOUT(!stats->idle(), 3000);
        QTest::qWait(1500);
        QVERIFY(stats->updates() - updatesBefore <= 6);       // 2 / s over ~3 s of animation
        QVERIFY(overlay->property("text").toString().contains(QLatin1String("fps")));

        // The animation ends; within a few seconds the overlay shows idle and the frames stop.
        QTRY_VERIFY_WITH_TIMEOUT(stats->idle(), 6000);
        QTest::qWait(1000);
        frames = 0;
        QTest::qWait(2500);
        QCOMPARE(frames.load(), 0);
        QVERIFY(overlay->property("text").toString().startsWith(QLatin1String("idle")));
        // Mock mode: no sysfs on the host, or whatever it has; either way the text carries GPU.
        QVERIFY(overlay->property("text").toString().contains(QLatin1String("GPU")));
        qunsetenv("TESSERA_PERF_LOG");

        // The log holds the run, one line per second at most.
        QFile log(state.path() + "/perf.log");
        QVERIFY(log.open(QIODevice::ReadOnly));
        const QList<QByteArray> lines = log.readAll().trimmed().split('\n');
        QVERIFY(lines.size() >= 2);
        QVERIFY(lines.size() <= 12);
        QVERIFY(lines.last().contains("idle"));
        QVERIFY(lines.first().contains("gpu_load="));
    }
};

QTEST_MAIN(TestPerfStats)
#include "tst_perfstats.moc"
