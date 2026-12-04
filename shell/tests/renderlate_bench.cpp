// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-renderlate-bench: input-to-present latency and missed frames with the shell's
// RenderLate hook on and off, on the real Qt Quick threaded render loop.
//
// The host has no vsync (Xvfb / offscreen), so the display is simulated: the render thread's
// frameSwapped handler (connected before RenderLate's, so it runs first) plays the part of
// eglSwapBuffers on a 60 Hz KMS output, sleeping until the vblank the frame is shown on:
//   --swap blocking  the swap returns at the vblank the frame appears on
//   --swap queued    the swap returns when the render ends, but not before the previous page
//                    flip completed (legacy KMS, one flip queued): a frame started late is
//                    swapped before its vblank
// Photon time = that vblank. Synthetic touch input is injected from another thread through
// QWindowSystemInterface with a steady-clock timestamp per event; the item that receives it
// records, at the next scene-graph sync, which event it shows, so latency = photon of the
// frame that contains the event - injection time.
//
//   tessera-renderlate-bench --scenario drag|tap|idle-tap --late <margin ms>|off
//       [--swap blocking|queued] [--seconds 10] [--sync-ms 1] [--render-ms 3]
//       [--spike-ms 0] [--spike-every 90] [--hz 60]
// Run under a GL platform (xvfb-run, QSG_RENDER_LOOP=threaded); scripts/renderlate-bench.sh.
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QMouseEvent>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSGRenderNode>
#include <QSGSimpleRectNode>
#include <QThread>
#include <QtQml>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <mutex>
#include <random>
#include <thread>
#include <vector>

#include "renderlate.h"

namespace {

using ns = qint64;
constexpr ns kMs = 1'000'000;

struct Config {
    QString scenario = QStringLiteral("drag");
    double lateMargin = -1; // < 0: off
    bool queued = false;
    double seconds = 10;
    double syncMs = 1, renderMs = 3, spikeMs = 0;
    int spikeEvery = 90;
    double hz = 60;
} g;

void spin(ns duration)
{
    const ns end = RenderLate::nowNs() + duration;
    while (RenderLate::nowNs() < end) {
    }
}

// Injection log: seq -> steady-clock time (written by the injector, read by the probe's frames).
std::vector<std::atomic<ns>> g_inject(1 << 20);
std::atomic<int> g_frame{0};

struct FrameRecord {
    ns display = 0;
    int seq = -1; // event shown (-1: none new)
    ns start = 0; // when the frame's sync ran
};
std::vector<FrameRecord> g_frames(1 << 16);
std::atomic<int> g_syncSeq{-1};
std::atomic<int> g_latestSeq{-1};
std::atomic<int> g_syncedCount{0};
bool g_animating = false;

// Burns the configured time in the render thread's draw pass.
class LoadNode : public QSGRenderNode
{
public:
    void render(const RenderState *) override
    {
        ns cost = qint64(g.renderMs * kMs);
        if (g.spikeMs > 0 && g.spikeEvery > 0 && (++m_n % g.spikeEvery) == 0)
            cost += qint64(g.spikeMs * kMs);
        spin(cost);
    }
    StateFlags changedStates() const override { return {}; }
    RenderingFlags flags() const override { return {}; }
    QRectF rect() const override { return QRectF(0, 0, 1, 1); }

private:
    int m_n = 0;
};

// Receives the synthetic mouse events; at every sync it publishes the newest event it holds
// and burns `syncMs` of GUI/sync time.
class Probe : public QQuickItem
{
public:
    Probe()
    {
        setFlag(ItemHasContents);
        setAcceptedMouseButtons(Qt::LeftButton);
    }

protected:
    void mousePressEvent(QMouseEvent *e) override { take(e); }
    void mouseMoveEvent(QMouseEvent *e) override { take(e); }
    void mouseReleaseEvent(QMouseEvent *) override {}

    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override
    {
        auto *root = old ? old : new QSGNode;
        if (!root->firstChild()) {
            root->appendChildNode(new QSGSimpleRectNode(QRectF(0, 0, 4, 4), Qt::black));
            root->appendChildNode(new LoadNode);
        }
        if (g.syncMs > 0)
            spin(qint64(g.syncMs * kMs));
        const int idx = g_syncedCount.fetch_add(1) % int(g_frames.size());
        g_frames[idx] = {};
        g_frames[idx].start = RenderLate::nowNs();
        g_frames[idx].seq = g_latestSeq.load();
        static_cast<LoadNode *>(root->childAtIndex(1))->markDirty(QSGNode::DirtyMaterial);
        if (g_animating) // like a running animation: another frame is requested during every sync
            QMetaObject::invokeMethod(this, [this] { update(); }, Qt::QueuedConnection);
        return root;
    }

private:
    void take(QMouseEvent *e)
    {
        // The injector encodes the sequence number in the position.
        const int seq = int(e->position().x()) - 5 + 1000 * (int(e->position().y()) - 5);
        g_latestSeq.store(seq);
        update();
    }
};

ns percentile(std::vector<double> v, double p)
{
    if (v.empty())
        return 0;
    std::sort(v.begin(), v.end());
    return ns(v[std::min(v.size() - 1, size_t(p * v.size()))] * 1000);
}

} // namespace

int main(int argc, char **argv)
{
    qputenv("QSG_RENDER_LOOP", "threaded");
    QGuiApplication app(argc, argv);
    QCommandLineParser p;
    p.addHelpOption();
    QCommandLineOption oScenario("scenario", "drag|tap|idle-tap", "s", g.scenario);
    QCommandLineOption oLate("late", "margin in ms, or off", "m", "off");
    QCommandLineOption oSwap("swap", "blocking|queued", "k", "queued");
    QCommandLineOption oSeconds("seconds", "duration", "n", "10");
    QCommandLineOption oSync("sync-ms", "GUI sync time per frame", "x", "1");
    QCommandLineOption oRender("render-ms", "render thread time per frame", "x", "3");
    QCommandLineOption oSpike("spike-ms", "extra render time every --spike-every frames", "x", "0");
    QCommandLineOption oSpikeEvery("spike-every", "", "n", "90");
    QCommandLineOption oHz("hz", "refresh rate of the simulated display", "hz", "60");
    p.addOptions({oScenario, oLate, oSwap, oSeconds, oSync, oRender, oSpike, oSpikeEvery, oHz});
    p.process(app);
    g.scenario = p.value(oScenario);
    g.lateMargin = p.value(oLate) == "off" ? -1 : p.value(oLate).toDouble();
    g.queued = p.value(oSwap) == "queued";
    g.seconds = p.value(oSeconds).toDouble();
    g.syncMs = p.value(oSync).toDouble();
    g.renderMs = p.value(oRender).toDouble();
    g.spikeMs = p.value(oSpike).toDouble();
    g.spikeEvery = p.value(oSpikeEvery).toInt();
    g.hz = p.value(oHz).toDouble();
    const bool animating = g.scenario != QLatin1String("idle-tap");

    qmlRegisterType<Probe>("Bench", 1, 0, "Probe");
    QQmlEngine engine;
    QQmlComponent comp(&engine);
    g_animating = animating;
    comp.setData("import QtQuick\nimport Bench\nItem { width: 400; height: 400\n Probe { anchors.fill: parent } }\n", QUrl());
    QObject *rootObj = comp.create();
    if (!rootObj) {
        qWarning() << comp.errors();
        return 2;
    }
    QQuickWindow window;
    auto *root = qobject_cast<QQuickItem *>(rootObj);
    root->setParentItem(window.contentItem());
    window.resize(400, 400);

    // The simulated display. Direct connection: runs on the render thread, before RenderLate's
    // own frameSwapped slot (connected after).
    const ns T = ns(1e9 / g.hz);
    const ns origin = RenderLate::nowNs();
    std::atomic<ns> prevDisplay{0};
    QObject::connect(&window, &QQuickWindow::frameSwapped, &window, [&] {
        const ns end = RenderLate::nowNs();
        auto nextGrid = [&](ns x) { return origin + ((x - origin + T - 1) / T) * T; };
        ns swapReturn, display;
        const ns pd = prevDisplay.load();
        if (!g.queued) {
            display = std::max(nextGrid(end), pd + T);
            swapReturn = display;
        } else {
            swapReturn = std::max(end, pd);
            display = std::max(nextGrid(swapReturn + 1), pd + T);
        }
        // sleep until swapReturn (hybrid: sleep, then spin the last 2 ms)
        while (true) {
            const ns left = swapReturn - RenderLate::nowNs();
            if (left <= 0)
                break;
            if (left > 2'500'000)
                std::this_thread::sleep_for(std::chrono::nanoseconds(left - 2'000'000)); // then spin: exact wake-up
        }
        prevDisplay.store(display);
        const int n = g_syncedCount.load() - 1;
        if (n >= 0)
            g_frames[n % g_frames.size()].display = display;
    }, Qt::DirectConnection);

    RenderLate late(&window);
    if (g.lateMargin >= 0) {
        late.setMarginMs(g.lateMargin);
        late.setEnabled(true);
    }
    window.show();
    window.requestActivate();

    // Input injector.
    std::atomic<bool> stop{false};
    std::atomic<int> injected{0};
    std::thread injector([&] {
        std::mt19937 rng(7);
        QThread::msleep(1500); // warm-up: predictor history, first frames
        int seq = 0;
        auto fire = [&](QEvent::Type type) {
            g_inject[seq].store(RenderLate::nowNs());
            const QPointF pos(5 + seq % 1000, 5 + seq / 1000);
            const QPointF glob = pos;
            const bool move = type == QEvent::MouseMove, rel = type == QEvent::MouseButtonRelease;
            QCoreApplication::postEvent(&window, new QMouseEvent(type, pos, glob, rel || move ? Qt::NoButton : Qt::LeftButton,
                                                                 rel ? Qt::NoButton : Qt::LeftButton, Qt::NoModifier));
            ++seq;
            injected = seq;
        };
        const ns t0 = RenderLate::nowNs();
        if (g.scenario == QLatin1String("drag")) {
            // one finger moving: a report every 8.1 ms (about 123 Hz, not a multiple of the frame time), with a little jitter
            fire(QEvent::MouseButtonPress);
            ns next = t0;
            while (!stop && RenderLate::nowNs() - t0 < ns(g.seconds * 1e9) - 1500 * kMs) {
                next += ns(8.1 * kMs);
                std::this_thread::sleep_for(std::chrono::nanoseconds(std::max<ns>(0, next - RenderLate::nowNs() - 200'000)));
                while (RenderLate::nowNs() < next) {
                }
                fire(QEvent::MouseMove);
            }
        } else {
            // taps at random phase: press (the event under test), release 40 ms later
            std::uniform_int_distribution<int> gap(60, 140);
            while (!stop && RenderLate::nowNs() - t0 < ns(g.seconds * 1e9) - 1500 * kMs) {
                QThread::msleep(gap(rng));
                fire(QEvent::MouseButtonPress);
                QThread::msleep(40);
                fire(QEvent::MouseButtonRelease);
            }
        }
        stop = true;
    });

    QTimer::singleShot(int(g.seconds * 1000), &app, &QCoreApplication::quit);
    app.exec();
    stop = true;
    injector.join();

    // Evaluate. Frames after the warm-up that show a new event (or, for the drag, all frames
    // that show one). Latency: photon of the frame - injection of the event it shows.
    const int total = std::min<int>(g_syncedCount.load(), int(g_frames.size()));
    std::vector<double> lat; // us
    int lastSeq = -1;
    for (int i = 0; i < total; ++i) {
        const FrameRecord &f = g_frames[i];
        if (f.display == 0 || f.seq < 0)
            continue;
        const bool isTap = g.scenario != QLatin1String("drag");
        if (isTap) {
            // the press events are even sequence numbers; releases are not under test
            if (f.seq == lastSeq || (f.seq % 2) != 0)
                continue;
        }
        lastSeq = f.seq;
        const ns inj = g_inject[f.seq].load();
        if (inj > 0 && f.display > inj)
            lat.push_back(double(f.display - inj) / 1000.0);
    }
    // Missed vblanks: frames that skipped one or more vblanks while the scene animates.
    int missed = 0, frames = 0;
    ns prev = 0;
    for (int i = 0; i < total; ++i) {
        const ns d = g_frames[i].display;
        if (d == 0 || g_frames[i].start < origin + 1500 * kMs)
            continue;
        if (prev && animating) {
            ++frames;
            missed += int(std::llround(double(d - prev) / T)) - 1 > 0 ? 1 : 0;
        }
        prev = d;
    }
    double mean = 0;
    for (double v : lat)
        mean += v;
    mean = lat.empty() ? 0 : mean / lat.size();
    qInfo("RESULT scenario=%s late=%s swap=%s load=sync%.1f+render%.1f spike=%.0f/%d events=%zu "
          "lat_mean_ms=%.2f p50=%.2f p95=%.2f p99=%.2f frames=%d missed=%d (%.2f%%) delayed=%d immediate=%d misses_seen=%d pred_cost_ms=%.2f",
          qPrintable(g.scenario), g.lateMargin < 0 ? "off" : qPrintable(QString::number(g.lateMargin)),
          g.queued ? "queued" : "blocking", g.syncMs, g.renderMs, g.spikeMs, g.spikeEvery, lat.size(), mean / 1000,
          percentile(lat, 0.5) / 1e6, percentile(lat, 0.95) / 1e6, percentile(lat, 0.99) / 1e6, frames, missed,
          frames ? 100.0 * missed / frames : 0.0, late.delayedFrames(), late.immediateFrames(), late.missedFrames(),
          late.predictedCostNs() / 1e6);
    if (g.lateMargin >= 0) {
        const FrameScheduler &fs = late.schedulerForTest();
        qInfo("STATE phaseKnown=%d holdoff=%d extraMargin=%.2f interval=%.3f", fs.phaseKnown(), fs.holdoff(), (fs.effectiveMargin() - fs.config().marginNs) / 1e6, fs.interval() / 1e6);
    }
    return 0;
}
