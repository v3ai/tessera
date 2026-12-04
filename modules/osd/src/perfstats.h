// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickWindow>
#include <QTimer>
#include <QVector>
#include <QtQml/qqmlregistration.h>

#include "framestats.h"
#include <atomic>

#include "gpuprobe.h"
#include "hitch.h"
#include "launch.h"

// Live frame statistics of one window for the performance overlay (PerfOverlay.qml).
//
// While `active`, every swapped frame of `window` is time-stamped on the render thread. Twice a
// second (and only while frames keep coming) the last second is turned into fps / median / worst /
// dropped, the GPU is read, and the properties are updated; once a second one line goes to the log
// (~/.local/state/tessera/perf.log, $TESSERA_PERF_LOG overrides, none under TESSERA_EPHEMERAL; rotated at 64 KB to perf.log.1, so
// the last 10 s are always the last 10 lines of the file).
//
// Hitch time (hitch.h): late time per second of interaction, by the phase that overran, in every log line
// as `hitch=<ms/s>`; one `interaction ...` line per gesture or transition (frames flowing until idle), named
// through noteInteraction(); one `launch app=...` line per app launch (launch.h), fed through launchTapped() /
// windowMapped(); `stall <ms>` when the GUI thread kept the next frame waiting over two vsyncs. Nothing is
// connected or running while `active` is false.
//
// It never asks for a frame itself. When nothing animates it stops its timer: `idle` is true, the
// overlay shows "idle", and the process is not woken at all. The one frame that showing the new
// numbers costs is recognised (it follows our update after a still period) and not counted.
class PerfStats : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickWindow *window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(int fps READ fps NOTIFY changed)
    Q_PROPERTY(double medianMs READ medianMs NOTIFY changed)
    Q_PROPERTY(double worstMs READ worstMs NOTIFY changed)
    Q_PROPERTY(int dropped READ dropped NOTIFY changed)
    Q_PROPERTY(bool idle READ idle NOTIFY changed)
    Q_PROPERTY(int gpuLoad READ gpuLoad NOTIFY changed)   // percent, -1 = n/a
    Q_PROPERTY(int gpuMHz READ gpuMHz NOTIFY changed)     // -1 = n/a
    Q_PROPERTY(int updates READ updates NOTIFY changed)   // how often the numbers were republished
    Q_PROPERTY(double hitchMs READ hitchMs NOTIFY changed)           // late ms per second of interaction, last second
    Q_PROPERTY(double hitchGuiMs READ hitchGuiMs NOTIFY changed)     // ... of which the GUI thread (animate/polish/sync)
    Q_PROPERTY(double hitchRenderMs READ hitchRenderMs NOTIFY changed)   // ... render thread
    Q_PROPERTY(double hitchPresentMs READ hitchPresentMs NOTIFY changed) // ... waiting to present
    Q_PROPERTY(QString lastInteraction READ lastInteraction NOTIFY interactionChanged)   // last summary line
    Q_PROPERTY(QString lastLaunch READ lastLaunch NOTIFY launchChanged)                  // last launch line
    Q_PROPERTY(QString lastStall READ lastStall NOTIFY stallChanged)                     // last stall line

public:
    explicit PerfStats(QObject *parent = nullptr);
    ~PerfStats() override;

    QQuickWindow *window() const { return m_window; }
    void setWindow(QQuickWindow *w);
    bool active() const { return m_active; }
    void setActive(bool on);
    int fps() const { return m_stats.fps; }
    double medianMs() const { return m_stats.medianMs; }
    double worstMs() const { return m_stats.worstMs; }
    int dropped() const { return m_stats.dropped; }
    bool idle() const { return m_stats.idle; }
    int gpuLoad() const { return m_gpu.loadPercent; }
    int gpuMHz() const { return m_gpu.clockMHz; }
    int updates() const { return m_updates; }
    double hitchMs() const { return m_hitch.hitch; }
    double hitchGuiMs() const { return m_hitch.gui; }
    double hitchRenderMs() const { return m_hitch.render; }
    double hitchPresentMs() const { return m_hitch.present; }
    QString lastInteraction() const { return m_lastInteraction; }
    QString lastLaunch() const { return m_lastLaunch; }
    QString lastStall() const { return m_lastStall; }

    // Test hooks: feed a frame at a time of this object's clock (ns) / publish now.
    Q_INVOKABLE void recordFrame(qint64 ns);
    Q_INVOKABLE void publish();
    Q_INVOKABLE qint64 nowNs() const { return m_clock.nsecsElapsed(); }
    // Names what is going on ("switcher-open"); attached to the interaction segment it belongs to.
    Q_INVOKABLE void noteInteraction(const QString &name);
    // App launch timeline: the tap (launch requested), then the window's first buffer. `surface` is the
    // QWaylandSurface (null for a mock window: mapped at once); its hasContent / redraw are followed.
    Q_INVOKABLE void launchTapped(const QString &appId, bool warm = false);
    Q_INVOKABLE void windowMapped(const QString &appId, QObject *surface = nullptr);
    // Test hooks: a frame with all its stamps, a fixed vsync (ms) instead of the screen's, a launch
    // timeline with another settle time (ns).
    void recordTiming(const FrameTiming &t);
    void setVsyncOverride(double ms) { m_vsyncOverride = ms; }
    void setSettleNs(qint64 ns);
    void setGpuRoot(const QString &root) { m_probe = GpuProbe(root); }
    static QString logPath();

Q_SIGNALS:
    void windowChanged();
    void activeChanged();
    void changed();
    void interactionChanged();
    void launchChanged();
    void stallChanged();

private Q_SLOTS:
    void onSwapped();     // render thread (direct connection)
    void onSyncBegin() { m_tSyncBegin = m_clock.nsecsElapsed(); }       // render thread
    void onSyncEnd() { m_tSyncEnd = m_clock.nsecsElapsed(); }           // render thread
    void onRenderEnd() { m_tRenderEnd = m_clock.nsecsElapsed(); }       // render thread
    void arm();           // GUI thread: start the publish timer
    void launchTick();    // GUI thread: finish settled launches

private:
    void connectWindow();
    void disconnectWindow();
    void appendLog();
    void flushEvents();   // segments, stalls and launches that finished since the last call -> log
    void writeLine(const QString &body);
    void trackSurface(const QString &appId, QObject *surface);
    void dropLaunchContexts();
    void updateVsync();
    double vsyncMs() const;

    QPointer<QQuickWindow> m_window;
    bool m_active = false;
    QElapsedTimer m_clock;
    QTimer m_timer;
    QMutex m_mutex;
    HitchTracker m_tracker;         // guarded by m_mutex
    LaunchTimeline m_launch;        // guarded by m_mutex
    qint64 m_lastSwapSeen = 0;      // guarded by m_mutex: every swap, also the ones not sampled
    std::atomic<qint64> m_tSyncBegin{0}, m_tSyncEnd{0}, m_tRenderEnd{0};   // render thread
    HitchTracker::Window m_hitch;
    double m_vsyncOverride = 0;
    double m_shownHitch = 0;
    QTimer m_launchTimer;
    QHash<QString, QObject *> m_launchCtx;
    QString m_lastInteraction, m_lastLaunch, m_lastStall;
    QVector<qint64> m_stamps;       // guarded by m_mutex
    bool m_armed = false;           // guarded by m_mutex: the timer runs (or is about to)
    qint64 m_selfDeadline = 0;      // guarded by m_mutex: a frame before this may be our own update
    FrameStats m_stats;
    GpuProbe m_probe;
    GpuProbe::Reading m_gpu;
    qint64 m_lastLogNs = -1'000'000'000'000;
    bool m_loggedIdle = false;
    int m_updates = 0;
};
