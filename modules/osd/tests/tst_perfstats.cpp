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
            return QByteArray("pos:\t0\ndrm-driver:\tmsm\ndrm-client-id:\t7\ndrm-engine-gfx:\t" + QByteArray::number(ns) + " ns\n");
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
