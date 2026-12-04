// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QVector>
#include <QtGlobal>

// Frame statistics over a sliding window, from the timestamps (ns) of swapped frames.
//
// A frame interval is the time between two consecutive swaps. Intervals longer than `idleGapNs`
// are not frames the UI failed to deliver but the UI standing still (nothing animated), so they are
// left out of median, worst and dropped; a window without any frame is "idle". With `counted` (one flag
// per stamp: "the interval ending here was a frame interval", see judgeFrame in hitch.h) that decides
// instead of the gap: a pause between two animations is left out, a stall during one is not.
struct FrameStats
{
    int fps = 0;          // frames swapped in the window, per second
    double medianMs = 0;  // median frame interval (0 when there is none)
    double worstMs = 0;   // longest frame interval
    int dropped = 0;      // intervals longer than 1.5 x vsync
    bool idle = true;     // no frame in the window
};

FrameStats computeFrameStats(const QVector<qint64> &stampsNs, qint64 nowNs, qint64 windowNs,
                             double vsyncMs, qint64 idleGapNs = 500'000'000,
                             const QVector<bool> *counted = nullptr);
