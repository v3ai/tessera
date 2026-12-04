// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointF>
#include <QVector>
#include <QtQml/qqmlregistration.h>

#include "velocitytracker.h"

// TouchResampler: finger positions at a steady offset before the frame, and the finger velocity.
//
//   TouchResampler { id: rs }
//   onCentroidChanged: { rs.addSample(p.x, p.y); follow(rs.resampled()) }   // once per frame
//   onReleased: spring.animateTo(t, rs.releaseVelocity().y)
//
// Why: a touch panel reports at its own rate (60-133 Hz, with jitter), the display shows every
// 16.7 ms. A frame that simply takes the newest report shows the finger at a different age each
// frame (2 ms old, then 14 ms old): the content judders although the finger moves evenly. Like
// Android's input resampling, the position is read from the report series at
// (frame time - offsetMs): interpolated between the two reports around that time; when the newest
// report is older than that, extrapolated by at most maxExtrapolationMs and at most
// extrapolationRatio of the gap between the last two reports.
//
// Frame time: the pointer event clock (VelocityTracker::EventClock::now()): the time of the newest
// event plus the time since it reached the window. Qt Quick delivers touch moves to items at the start
// of a frame, so a handler that runs on delivery reads the frame time. Pass `frameTimeMs` to
// resampled() to use another one (the same clock).
//
// Reports closer than minDeltaMs (queued events delivered together after a stall, synthetic test
// input) have no real spacing to interpolate: the newest one is used as it is. Samples that carry a
// time not after the previous one replace it.
// Velocity: the shared VelocityTracker rules (least squares over windowMs = 100, 0 after restMs = 80
// without movement before the lift, repeated positions count as no movement, cap, floor) on the raw reports, not the resampled ones.
class TouchResampler : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY parametersChanged)
    Q_PROPERTY(qreal offsetMs READ offsetMs WRITE setOffsetMs NOTIFY parametersChanged)
    Q_PROPERTY(qreal maxExtrapolationMs READ maxExtrapolationMs WRITE setMaxExtrapolationMs NOTIFY parametersChanged)
    Q_PROPERTY(qreal extrapolationRatio READ extrapolationRatio WRITE setExtrapolationRatio NOTIFY parametersChanged)
    Q_PROPERTY(qreal minDeltaMs READ minDeltaMs WRITE setMinDeltaMs NOTIFY parametersChanged)
    Q_PROPERTY(int restMs READ restMs WRITE setRestMs NOTIFY parametersChanged)
    Q_PROPERTY(int windowMs READ windowMs WRITE setWindowMs NOTIFY parametersChanged)
    Q_PROPERTY(int sampleCount READ sampleCount NOTIFY samplesChanged)

public:
    explicit TouchResampler(QObject *parent = nullptr);

    // false: resampled() / positionAt() return the newest report (the finger as last seen).
    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    qreal offsetMs() const { return m_offset; }
    void setOffsetMs(qreal ms);
    qreal maxExtrapolationMs() const { return m_maxExtrapolation; }
    void setMaxExtrapolationMs(qreal ms);
    qreal extrapolationRatio() const { return m_ratio; }
    void setExtrapolationRatio(qreal r);
    qreal minDeltaMs() const { return m_minDelta; }
    void setMinDeltaMs(qreal ms);
    int restMs() const { return m_velocity.restMs(); }
    void setRestMs(int ms);
    int windowMs() const { return m_velocity.windowMs(); }
    void setWindowMs(int ms);
    int sampleCount() const { return int(m_samples.size()); }

    // timeMs < 0: the time of the pointer event being delivered (event clock).
    Q_INVOKABLE void addSample(qreal x, qreal y = 0, double timeMs = -1);
    Q_INVOKABLE void reset();
    // The position at `timeMs` (see above; no offset applied here).
    Q_INVOKABLE QPointF positionAt(double timeMs) const;
    // The position for the frame being built: positionAt(frame time - offsetMs). frameTimeMs < 0:
    // the event clock's now().
    Q_INVOKABLE QPointF resampled(double frameTimeMs = -1) const;
    // The newest raw report.
    Q_INVOKABLE QPointF latest() const { return m_samples.isEmpty() ? QPointF() : QPointF(m_samples.last().x, m_samples.last().y); }
    Q_INVOKABLE double lastSampleTime() const { return m_samples.isEmpty() ? -1 : m_samples.last().t; }
    // Velocity (units/s) from the raw reports; releaseVelocity() applies rest rule, cap and floor.
    Q_INVOKABLE QPointF velocity() const { return m_velocity.velocity(); }
    // 0 also when the finger kept reporting the same position for restMs (a panel that repeats a still finger).
    Q_INVOKABLE QPointF releaseVelocity(double timeMs = -1) const;
    Q_INVOKABLE double idleMs(double timeMs = -1) const { return m_velocity.idleMs(timeMs); }

Q_SIGNALS:
    void parametersChanged();
    void samplesChanged();

private:
    struct Sample {
        double t;
        qreal x;
        qreal y;
    };
    QVector<Sample> m_samples;
    VelocityTracker m_velocity;
    double m_lastMoveT = -1;   // time of the newest report that differs from the one before
    bool m_enabled = true;
    qreal m_offset = 5;
    qreal m_maxExtrapolation = 8;
    qreal m_ratio = 0.5;
    qreal m_minDelta = 2;
};

class QQmlEngine;
class QJSEngine;

// TouchTune: whether finger-following resampling is on by default (Theme.edge.resample).
// Default: on, except in mock mode. TESSERA_TOUCH_RESAMPLE=1 / 0 forces it; tests set `force`
// (-1: automatic, 0: off, 1: on) and put it back to -1.
class TouchTune : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int force READ force WRITE setForce NOTIFY changed)
    Q_PROPERTY(bool resample READ resample NOTIFY changed)

public:
    static TouchTune *instance();
    static TouchTune *create(QQmlEngine *, QJSEngine *);
    int force() const { return m_force; }
    void setForce(int f);
    bool resample() const;

Q_SIGNALS:
    void changed();

private:
    TouchTune();
    int m_force = -1;
};
