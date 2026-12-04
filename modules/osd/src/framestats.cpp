// SPDX-License-Identifier: GPL-3.0-or-later
#include "framestats.h"

#include <algorithm>

FrameStats computeFrameStats(const QVector<qint64> &stamps, qint64 nowNs, qint64 windowNs, double vsyncMs, qint64 idleGapNs,
                             const QVector<bool> *counted)
{
    FrameStats r;
    const qint64 from = nowNs - windowNs;
    QVector<double> intervals;
    int frames = 0;
    for (int i = 0; i < stamps.size(); ++i) {
        if (stamps[i] <= from || stamps[i] > nowNs)
            continue;
        ++frames;
        if (i == 0)
            continue;
        const qint64 d = stamps[i] - stamps[i - 1];
        const bool isFrame = counted ? (i < counted->size() && counted->at(i)) : d <= idleGapNs;
        if (d > 0 && isFrame)
            intervals << d / 1e6;
    }
    if (frames == 0)
        return r;
    r.idle = false;
    r.fps = int(frames * 1e9 / windowNs + 0.5);
    if (intervals.isEmpty())
        return r;
    std::sort(intervals.begin(), intervals.end());
    const int n = intervals.size();
    r.medianMs = n % 2 ? intervals[n / 2] : (intervals[n / 2 - 1] + intervals[n / 2]) / 2;
    r.worstMs = intervals.last();
    for (double ms : std::as_const(intervals))
        if (ms > 1.5 * vsyncMs)
            ++r.dropped;
    return r;
}
