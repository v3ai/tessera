// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointF>
#include <QVariant>
#include <QVector>
#include <QtQml/qqmlregistration.h>

// VelocityTracker — the one finger-velocity algorithm (motion spec 2.4), used by SpringValue,
// EdgeSwipeArea and ScrollPhysics, and available to modules:
//
//   VelocityTracker { id: vt }
//   onCentroidChanged: vt.addSample(p.x, p.y)          // every move (timestamp: own clock, or pass one)
//   onReleased: spring.animateTo(t, vt.releaseVelocity().y)
//
// 1. samples older than `windowMs` (100) before the newest are dropped; with `minSamples` > 1 the
//    window stretches to 1.5 x `windowMs` until that many samples are kept (sparse touch reports);
// 2. velocity = least-squares slope over the kept samples (units/s); a reversal of direction
//    drops the samples before the turning point. `reversalThreshold` 0 (default): any one-step
//    reversal on the axis of the newest movement. `reversalThreshold` > 0: only once the finger
//    has come back that far from its furthest point on the main `axis` (gesture spec 2.4: 4 pt;
//    a 1-3 pt roll-off at lift-off or a wobble on the other axis keeps the flick);
// 3. rest rule: releaseVelocity() is 0 when the newest sample is older than `restMs` (80); with
//    `eventTime`, older at the moment the finger lifted (not at the moment the handler runs);
// 4. release velocity clamped to +-`maxVelocity` (8000) per axis;
// 5. release speeds below `minVelocity` (20) count as 0.
// `eventTime`: samples without an explicit timestamp take the time of the pointer event being
// delivered (its own timestamp, see eventClock()), not the moment QML handles it: Qt Quick
// delivers touch moves once per frame, so handler time follows the frame clock, not the finger.
// Never use Qt's per-point velocity: it does not decay while the finger rests.
class VelocityTracker : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int windowMs READ windowMs WRITE setWindowMs NOTIFY parametersChanged)
    Q_PROPERTY(int restMs READ restMs WRITE setRestMs NOTIFY parametersChanged)
    Q_PROPERTY(qreal maxVelocity READ maxVelocity WRITE setMaxVelocity NOTIFY parametersChanged)
    Q_PROPERTY(qreal minVelocity READ minVelocity WRITE setMinVelocity NOTIFY parametersChanged)
    Q_PROPERTY(int minSamples READ minSamples WRITE setMinSamples NOTIFY parametersChanged)
    Q_PROPERTY(qreal reversalThreshold READ reversalThreshold WRITE setReversalThreshold NOTIFY parametersChanged)
    Q_PROPERTY(Axis axis READ axis WRITE setAxis NOTIFY parametersChanged)
    Q_PROPERTY(bool eventTime READ eventTime WRITE setEventTime NOTIFY parametersChanged)
    Q_PROPERTY(int sampleCount READ sampleCount NOTIFY samplesChanged)

public:
    // Main axis for the reversal rule. AutoAxis: the axis with more travel since the first sample.
    enum Axis { AutoAxis, XAxis, YAxis };
    Q_ENUM(Axis)

    explicit VelocityTracker(QObject *parent = nullptr);

    int windowMs() const { return m_window; }
    void setWindowMs(int ms);
    int restMs() const { return m_rest; }
    void setRestMs(int ms);
    qreal maxVelocity() const { return m_max; }
    void setMaxVelocity(qreal v);
    qreal minVelocity() const { return m_min; }
    void setMinVelocity(qreal v);
    int minSamples() const { return m_minSamples; }
    void setMinSamples(int n);
    qreal reversalThreshold() const { return m_reversal; }
    void setReversalThreshold(qreal d);
    Axis axis() const { return m_axis; }
    void setAxis(Axis a);
    bool eventTime() const { return m_eventTime; }
    void setEventTime(bool on);
    int sampleCount() const { return int(m_samples.size()); }

    // The tracker's clock in ms: its own (since construction), or with `eventTime` the pointer
    // event clock (time of the newest pointer event plus the time since it arrived).
    Q_INVOKABLE double now() const;
    // Time of the pointer event being delivered now (event clock, ms); now() when there is none.
    Q_INVOKABLE double eventTimestamp() const;
    // Add a position sample. timeMs < 0: now(), or the current pointer event's time with `eventTime`.
    Q_INVOKABLE void addSample(qreal x, qreal y = 0, double timeMs = -1);
    Q_INVOKABLE void reset();
    // Current velocity (units/s) from the kept samples, no rest rule (for display while dragging).
    Q_INVOKABLE QPointF velocity() const;
    // Velocity to hand to a spring at release (rest rule, cap, floor). timeMs < 0: now.
    Q_INVOKABLE QPointF releaseVelocity(double timeMs = -1) const;
    // Milliseconds since the newest sample (a large number when there is none); with `eventTime`
    // and the finger lifted, from the newest sample to the lift.
    Q_INVOKABLE double idleMs(double timeMs = -1) const;
    // Scene position of point `pointId` in the pointer event being delivered now (undefined when
    // that event has no such point). The release point, which handlers do not always report.
    Q_INVOKABLE QVariant eventPointPosition(int pointId) const;
    // Time of the newest sample (-1 when there is none).
    Q_INVOKABLE double lastSampleTime() const { return m_samples.isEmpty() ? -1 : m_samples.last().t; }

    // 1-D helpers for C++ callers (x axis).
    void addSample(qreal v, qint64 timeMs) { addSample(v, 0, double(timeMs)); }
    qreal velocityAt(qint64) const { return velocity().x(); }
    qreal releaseVelocity(qint64 timeMs) const { return releaseVelocity(double(timeMs)).x(); }

    // The process-wide pointer event clock (ms). Records every pointer event delivered to a window
    // and maps its own timestamp onto a monotonic clock: the event's time, never later than its
    // arrival and at most `maxLagMs` (250) earlier, so a slow frame or a burst of queued events keeps
    // the spacing the input device reported, while synthetic timestamps that do not follow real
    // time (test input) degrade to the arrival time.
    struct EventClock {
        static void ensureInstalled();
        static double eventTime();        // mapped time of the newest pointer event (< 0: none yet)
        static double now();              // eventTime() + time since it arrived
        static bool pointPosition(int id, QPointF *scenePos);  // in the newest pointer event
        static bool lifted();             // the newest pointer event released or cancelled a point
        // For tests: feed one event (timestamp, arrival ms) through the mapping; returns its time.
        static double map(double timestampMs, double arrivalMs);
        // For tests that replay a device's event queue (events written while the GUI thread was
        // busy arrive together, each with the time it was written): the next pointer event is
        // taken to carry this timestamp. lastTimestamp(): the newest event's own timestamp (< 0: none).
        static void stampNextEventForTest(double timestampMs);
        static double lastTimestamp();
        static void resetForTest();
    };

Q_SIGNALS:
    void parametersChanged();
    void samplesChanged();

private:
    struct Sample {
        double t;
        qreal x;
        qreal y;
    };
    void cutReversal(qreal x, qreal y, double t);
    qreal along(int ax, qreal x, qreal y) const { return ax == XAxis ? x : y; }

    QVector<Sample> m_samples;
    int m_window = 100;
    int m_rest = 80;
    qreal m_max = 8000;
    qreal m_min = 20;
    int m_minSamples = 1;
    qreal m_reversal = 0;
    Axis m_axis = AutoAxis;
    bool m_eventTime = false;
    // Reversal hysteresis state (reversalThreshold > 0).
    QPointF m_origin;
    int m_mainAxis = -1;      // XAxis / YAxis in use, -1: none yet
    int m_dir = 0;            // direction of travel on the main axis
    qreal m_extreme = 0;      // furthest coordinate reached in that direction
    double m_extremeT = 0;
    QElapsedTimer m_clock;
};
