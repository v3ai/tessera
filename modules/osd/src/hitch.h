// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>
#include <QVector>
#include <QtGlobal>
#include <deque>

// Hitch metrics from frame timing, free of Qt Quick so that tests can feed synthetic stamps.
//
// Which intervals count. An interval between two swaps is a frame interval when the UI was working,
// not when it stood still: (a) it is at most 3 vsyncs long, or (b) the work inside it (GUI thread busy +
// render + present) is at least half of it, or (c) a finger was down on both sides and it is at most
// 250 ms. So a pause between two animations, or one repaint 250 ms after things settled, is no frame
// interval (and no hitch), while a 120 ms stall of the GUI thread or an 80 ms GPU-bound frame is.
//
// A frame is "late" when the time since the previous swap exceeds 1.5 vsync; its lateness is the
// interval beyond one vsync (a 33.3 ms frame at 60 Hz is 16.7 ms late). Late time per second of
// interaction is the "hitch" figure: < 5 ms/s good, 5-10 noticeable, > 10 act.
//
// Each late frame is attributed to the phase that took longest of
//   gui      previous swap -> end of synchronize (animations, polish, sync: GUI thread),
//   render   end of synchronize -> end of rendering (scene graph render, render thread CPU),
//   present  end of rendering -> swap done (waiting for the GPU / buffer / vsync).

struct FrameTiming
{
    qint64 swapNs = 0;          // frameSwapped of this frame
    qint64 prevSwapNs = 0;      // frameSwapped of the previous frame (0 = none)
    qint64 syncBeginNs = 0;     // beforeSynchronizing (0 = not seen)
    qint64 syncEndNs = 0;       // afterSynchronizing
    qint64 renderEndNs = 0;     // afterRendering
    qint64 guiBusyNs = -1;      // GUI thread busy time inside the interval (event loop awake), -1 = unknown
    bool touching = false;      // a finger was down at both swaps
};

enum class HitchCause { None, Gui, Render, Present };
const char *hitchCauseName(HitchCause c);

struct FrameVerdict
{
    bool counted = false;       // had a usable interval (not the first frame after a still period)
    double intervalMs = 0;
    double lateMs = 0;          // 0 unless the frame was late
    HitchCause cause = HitchCause::None;
    double guiMs = 0, renderMs = 0, presentMs = 0;   // phases; 0 when the stamps were unusable
    double guiBusyMs = 0;       // GUI thread busy time inside the interval (0 when unknown)
};

FrameVerdict judgeFrame(const FrameTiming &t, double vsyncMs);

class HitchTracker
{
public:
    struct Segment
    {
        QString names;          // interactions noted during it, "a+b"; empty when unknown
        qint64 startNs = 0, endNs = 0;
        int frames = 0, late = 0;
        int gui = 0, render = 0, present = 0, unknown = 0;   // late frames by cause
        double lateMs = 0, worstMs = 0;
        double stallMs = 0;     // longest GUI-thread busy time inside one interval
        double durationMs() const { return (endNs - startNs) / 1e6; }
        double hitchPerSec() const { return durationMs() > 0 ? lateMs * 1000.0 / durationMs() : 0; }
        QString line() const;   // "interaction name=.. dur=..ms frames=.. hitch=..ms/s worst=..ms late=.. gui=.."
    };
    struct Window
    {
        double hitch = 0;       // late ms per second of interaction over the window
        double gui = 0, render = 0, present = 0;   // the same, by cause (unknown counts in hitch only)
        int late = 0;
        double stallMs = 0;     // longest GUI-thread busy time inside one counted interval in the window
    };
    struct Stall
    {
        double ms = 0;
        qint64 atNs = 0;
        QString during;
    };

    explicit HitchTracker(double vsyncMs = 1000.0 / 60) : m_vsyncMs(vsyncMs) {}
    void setVsyncMs(double v) { m_vsyncMs = v; }
    double vsyncMs() const { return m_vsyncMs; }
    void reset();

    FrameVerdict addFrame(const FrameTiming &t);
    // Names what the user is doing ("switcher-open", "home-page"); adopted by the segment it belongs to.
    void note(const QString &name, qint64 nowNs);
    // Closes the open segment when no frame came for the idle gap.
    void closeIfIdle(qint64 nowNs);
    QVector<Segment> takeFinished();
    QVector<Stall> takeStalls();
    Window window(qint64 nowNs, qint64 windowNs = 1'000'000'000) const;
    bool segmentOpen() const { return m_open; }

    static constexpr qint64 kIdleGapNs = 500'000'000;      // no frame for this long ends an interaction
    static constexpr int kCadenceVsyncs = 3;
    static constexpr qint64 kTouchMaxNs = 250'000'000;
    static constexpr qint64 kNameLeadNs = 300'000'000;      // a name noted this long before the first frame still belongs to it
    static constexpr qint64 kStallRateNs = 500'000'000;
    static constexpr int kMinSegmentFrames = 3;

private:
    struct Entry { qint64 swapNs; float lateMs; float busyMs; HitchCause cause; };
    void finish();
    QString currentNames() const;

    double m_vsyncMs;
    std::deque<Entry> m_entries;        // last ~2 s
    bool m_open = false;
    Segment m_seg;
    QStringList m_segNames;
    qint64 m_lastSwapNs = 0;
    qint64 m_lastStallNs = -1'000'000'000'000;
    struct Pending { QString name; qint64 ns; };
    QVector<Pending> m_pending;
    QVector<Segment> m_finished;
    QVector<Stall> m_stalls;
};
