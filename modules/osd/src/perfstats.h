// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickWindow>
#include <QTimer>
#include <QVector>
#include <QtQml/qqmlregistration.h>

#include "framestats.h"
#include "gpuprobe.h"

// Live frame statistics of one window for the performance overlay (PerfOverlay.qml).
//
// While `active`, every swapped frame of `window` is time-stamped on the render thread. Twice a
// second (and only while frames keep coming) the last second is turned into fps / median / worst /
// dropped, the GPU is read, and the properties are updated; once a second one line goes to the log
// (~/.local/state/tessera/perf.log, $TESSERA_PERF_LOG overrides, none under TESSERA_EPHEMERAL; rotated at 64 KB to perf.log.1, so
// the last 10 s are always the last 10 lines of the file).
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

    // Test hooks: feed a frame at a time of this object's clock (ns) / publish now.
    Q_INVOKABLE void recordFrame(qint64 ns);
    Q_INVOKABLE void publish();
    Q_INVOKABLE qint64 nowNs() const { return m_clock.nsecsElapsed(); }
    void setGpuRoot(const QString &root) { m_probe = GpuProbe(root); }
    static QString logPath();

Q_SIGNALS:
    void windowChanged();
    void activeChanged();
    void changed();

private Q_SLOTS:
    void onSwapped();     // render thread (direct connection)
    void arm();           // GUI thread: start the publish timer

private:
    void connectWindow();
    void disconnectWindow();
    void appendLog();
    double vsyncMs() const;

    QPointer<QQuickWindow> m_window;
    bool m_active = false;
    QElapsedTimer m_clock;
    QTimer m_timer;
    QMutex m_mutex;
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
