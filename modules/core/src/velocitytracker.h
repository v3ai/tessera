// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointF>
#include <QVector>
#include <QtQml/qqmlregistration.h>

// VelocityTracker — the one finger-velocity algorithm (motion spec 2.4), used by SpringValue,
// EdgeSwipeArea and ScrollPhysics, and available to modules:
//
//   VelocityTracker { id: vt }
//   onCentroidChanged: vt.addSample(p.x, p.y)          // every move (timestamp: own clock, or pass one)
//   onReleased: spring.animateTo(t, vt.releaseVelocity().y)
//
// 1. samples older than `windowMs` (100) before the newest are dropped;
// 2. velocity = least-squares slope over the kept samples (units/s); a reversal of direction
//    (on the axis of the newest movement) drops the samples before the turning point;
// 3. rest rule: releaseVelocity() is 0 when the newest sample is older than `restMs` (80);
// 4. release velocity clamped to +-`maxVelocity` (8000) per axis;
// 5. release speeds below `minVelocity` (20) count as 0.
// Never use Qt's per-point velocity: it does not decay while the finger rests.
class VelocityTracker : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int windowMs READ windowMs WRITE setWindowMs NOTIFY parametersChanged)
    Q_PROPERTY(int restMs READ restMs WRITE setRestMs NOTIFY parametersChanged)
    Q_PROPERTY(qreal maxVelocity READ maxVelocity WRITE setMaxVelocity NOTIFY parametersChanged)
    Q_PROPERTY(qreal minVelocity READ minVelocity WRITE setMinVelocity NOTIFY parametersChanged)
    Q_PROPERTY(int sampleCount READ sampleCount NOTIFY samplesChanged)

public:
    explicit VelocityTracker(QObject *parent = nullptr);

    int windowMs() const { return m_window; }
    void setWindowMs(int ms);
    int restMs() const { return m_rest; }
    void setRestMs(int ms);
    qreal maxVelocity() const { return m_max; }
    void setMaxVelocity(qreal v);
    qreal minVelocity() const { return m_min; }
    void setMinVelocity(qreal v);
    int sampleCount() const { return int(m_samples.size()); }

    // The tracker's clock (ms since construction); used when no timestamp is passed.
    Q_INVOKABLE double now() const { return double(m_clock.elapsed()); }
    // Add a position sample. timeMs < 0: the tracker's own clock.
    Q_INVOKABLE void addSample(qreal x, qreal y = 0, double timeMs = -1);
    Q_INVOKABLE void reset();
    // Current velocity (units/s) from the kept samples, no rest rule (for display while dragging).
    Q_INVOKABLE QPointF velocity() const;
    // Velocity to hand to a spring at release (rest rule, cap, floor). timeMs < 0: now.
    Q_INVOKABLE QPointF releaseVelocity(double timeMs = -1) const;
    // Milliseconds since the newest sample (a large number when there is none).
    Q_INVOKABLE double idleMs(double timeMs = -1) const;

    // 1-D helpers for C++ callers (x axis).
    void addSample(qreal v, qint64 timeMs) { addSample(v, 0, double(timeMs)); }
    qreal velocityAt(qint64) const { return velocity().x(); }
    qreal releaseVelocity(qint64 timeMs) const { return releaseVelocity(double(timeMs)).x(); }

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
    int m_window = 100;
    int m_rest = 80;
    qreal m_max = 8000;
    qreal m_min = 20;
    QElapsedTimer m_clock;
};
