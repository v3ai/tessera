// SPDX-License-Identifier: GPL-3.0-or-later
#include "hitch.h"

#include <algorithm>
#include <utility>

const char *hitchCauseName(HitchCause c)
{
    switch (c) {
    case HitchCause::Gui: return "gui";
    case HitchCause::Render: return "render";
    case HitchCause::Present: return "present";
    case HitchCause::None: break;
    }
    return "unknown";
}

FrameVerdict judgeFrame(const FrameTiming &t, double vsyncMs, qint64 idleGapNs)
{
    FrameVerdict v;
    if (t.prevSwapNs <= 0 || t.swapNs <= t.prevSwapNs)
        return v;
    const qint64 interval = t.swapNs - t.prevSwapNs;
    if (interval > idleGapNs)
        return v;                                   // the UI stood still, not a late frame
    v.counted = true;
    v.intervalMs = interval / 1e6;

    // Phases, when this frame's stamps are usable (a render-only frame has no synchronize of its own).
    if (t.renderEndNs >= t.prevSwapNs && t.swapNs >= t.renderEndNs) {
        const bool synced = t.syncBeginNs >= t.prevSwapNs && t.syncEndNs >= t.syncBeginNs && t.renderEndNs >= t.syncEndNs;
        const qint64 renderFrom = synced ? t.syncEndNs : t.prevSwapNs;
        v.guiMs = synced ? (t.syncEndNs - t.prevSwapNs) / 1e6 : 0;
        v.guiGapMs = synced ? (t.syncBeginNs - t.prevSwapNs) / 1e6 : 0;
        v.renderMs = (t.renderEndNs - renderFrom) / 1e6;
        v.presentMs = (t.swapNs - t.renderEndNs) / 1e6;
    }
    if (v.intervalMs > 1.5 * vsyncMs) {
        v.lateMs = v.intervalMs - vsyncMs;
        if (v.guiMs + v.renderMs + v.presentMs > 0) {
            if (v.guiMs >= v.renderMs && v.guiMs >= v.presentMs)
                v.cause = HitchCause::Gui;
            else if (v.renderMs >= v.presentMs)
                v.cause = HitchCause::Render;
            else
                v.cause = HitchCause::Present;
        }
    }
    return v;
}

QString HitchTracker::Segment::line() const
{
    return QStringLiteral("interaction name=%1 dur=%2ms frames=%3 hitch=%4ms/s worst=%5ms late=%6 gui=%7 render=%8 present=%9")
        .arg(names.isEmpty() ? QStringLiteral("-") : names)
        .arg(qRound(durationMs()))
        .arg(frames)
        .arg(hitchPerSec(), 0, 'f', 1)
        .arg(worstMs, 0, 'f', 1)
        .arg(late)
        .arg(gui)
        .arg(render)
        .arg(present);
}

void HitchTracker::reset()
{
    m_entries.clear();
    m_open = false;
    m_seg = {};
    m_segNames.clear();
    m_lastSwapNs = 0;
    m_lastIntervalMs = 0;
    m_pending.clear();
    m_finished.clear();
    m_stalls.clear();
}

QString HitchTracker::currentNames() const
{
    return m_segNames.join(QLatin1Char('+'));
}

void HitchTracker::finish()
{
    if (!m_open)
        return;
    m_open = false;
    m_seg.names = currentNames();
    if (m_seg.frames >= kMinSegmentFrames)
        m_finished << m_seg;
    m_seg = {};
    m_segNames.clear();
}

FrameVerdict HitchTracker::addFrame(const FrameTiming &t)
{
    const FrameVerdict v = judgeFrame(t, m_vsyncMs, kIdleGapNs);
    if (!v.counted) {
        // First frame after a still period: a new interaction starts here.
        finish();
        m_open = true;
        m_seg.startNs = m_seg.endNs = t.swapNs;
        m_seg.frames = 1;
        m_lastSwapNs = t.swapNs;
        m_lastIntervalMs = 0;
        for (const Pending &p : std::as_const(m_pending))
            if (p.ns >= t.swapNs - kNameLeadNs && !m_segNames.contains(p.name))
                m_segNames << p.name;
        m_pending.clear();
        return v;
    }
    if (!m_open) {
        m_open = true;
        m_seg.startNs = t.prevSwapNs;
        m_seg.frames = 1;
    }
    ++m_seg.frames;
    m_seg.endNs = t.swapNs;
    m_seg.worstMs = std::max(m_seg.worstMs, v.intervalMs);

    // GUI thread busy for over two vsyncs while frames were flowing smoothly: a stall.
    if (v.guiGapMs > 2 * m_vsyncMs && m_seg.frames >= kMinSegmentFrames && m_lastIntervalMs > 0
        && m_lastIntervalMs <= 4 * m_vsyncMs && t.swapNs - m_lastStallNs >= kStallRateNs) {
        m_lastStallNs = t.swapNs;
        m_stalls << Stall{ v.guiGapMs, t.swapNs, currentNames() };
    }
    m_lastIntervalMs = v.intervalMs;
    m_lastSwapNs = t.swapNs;

    if (v.lateMs > 0) {
        ++m_seg.late;
        m_seg.lateMs += v.lateMs;
        switch (v.cause) {
        case HitchCause::Gui: ++m_seg.gui; break;
        case HitchCause::Render: ++m_seg.render; break;
        case HitchCause::Present: ++m_seg.present; break;
        case HitchCause::None: ++m_seg.unknown; break;
        }
    }
    m_entries.push_back({ t.swapNs, float(v.lateMs), v.cause });
    while (!m_entries.empty() && m_entries.front().swapNs < t.swapNs - 2'000'000'000)
        m_entries.pop_front();
    return v;
}

void HitchTracker::note(const QString &name, qint64 nowNs)
{
    if (name.isEmpty())
        return;
    if (m_open && nowNs - m_lastSwapNs <= kIdleGapNs) {
        if (!m_segNames.contains(name))
            m_segNames << name;
        return;
    }
    while (!m_pending.isEmpty() && m_pending.first().ns < nowNs - 1'000'000'000)
        m_pending.removeFirst();
    m_pending << Pending{ name, nowNs };
}

void HitchTracker::closeIfIdle(qint64 nowNs)
{
    if (m_open && nowNs - m_lastSwapNs > kIdleGapNs)
        finish();
}

QVector<HitchTracker::Segment> HitchTracker::takeFinished()
{
    return std::exchange(m_finished, {});
}

QVector<HitchTracker::Stall> HitchTracker::takeStalls()
{
    return std::exchange(m_stalls, {});
}

HitchTracker::Window HitchTracker::window(qint64 nowNs, qint64 windowNs) const
{
    Window w;
    if (m_entries.empty())
        return w;
    double sum = 0;
    for (const Entry &e : m_entries) {
        if (e.swapNs <= nowNs - windowNs || e.swapNs > nowNs || e.lateMs <= 0)
            continue;
        sum += e.lateMs;
        ++w.late;
        switch (e.cause) {
        case HitchCause::Gui: w.gui += e.lateMs; break;
        case HitchCause::Render: w.render += e.lateMs; break;
        case HitchCause::Present: w.present += e.lateMs; break;
        case HitchCause::None: break;
        }
    }
    // Per second of interaction: a window that began only 300 ms ago is scaled to that, not diluted.
    qint64 span = windowNs;
    if (m_open)
        span = std::min<qint64>(windowNs, std::max<qint64>(m_lastSwapNs - m_seg.startNs, 100'000'000));
    const double k = 1e9 / double(span);
    w.hitch = sum * k;
    w.gui *= k;
    w.render *= k;
    w.present *= k;
    return w;
}
