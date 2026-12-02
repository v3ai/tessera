// SPDX-License-Identifier: GPL-3.0-or-later
#include "velocitytracker.h"

#include <QCoreApplication>
#include <QEvent>
#include <QPointer>
#include <QtGui/QEventPoint>
#include <QtGui/QInputEvent>
#include <QtMath>

namespace {

// Pointer event clock: see VelocityTracker::EventClock.
// An event is never placed more than this before its arrival. Long enough for the events queued
// behind a frame that took a quarter of a second: with the 40 ms this used to be, a flick that
// ended during such a frame had all its queued moves pushed together at the end of the stall,
// more than a velocity window after the samples from before it, and released with velocity 0.
constexpr double kMaxLagMs = 250;
constexpr double kBaseDrift = 0.05;   // the latency baseline may creep up 5 % of elapsed time

struct ClockState {
    QElapsedTimer arrival;
    bool have = false;
    double base = 0;        // smallest recent (arrival - timestamp): the event-to-arrival latency
    double lastMapped = 0;
    double lastArrival = 0;
    double lastTimestamp = 0;
    double testStamp = -1;  // stampNextEventForTest()
    bool lifted = false;    // the newest pointer event released (or cancelled) a point
    QVector<QPair<int, QPointF>> points;   // the newest pointer event's points (window positions)
    double arrivalNow()
    {
        if (!arrival.isValid())
            arrival.start();
        return double(arrival.nsecsElapsed()) / 1e6;
    }
};

ClockState &clockState()
{
    static ClockState s;
    return s;
}

class PointerEventFilter : public QObject
{
public:
    using QObject::QObject;
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        // Only the copy sent to the window: that is when the event arrives. Qt Quick may hand
        // touch moves to items later, at the next frame.
        if (watched->isWindowType() && event->isPointerEvent()) {
            auto *pe = static_cast<QPointerEvent *>(event);
            ClockState &s = clockState();
            double stamp = double(pe->timestamp());
            if (s.testStamp >= 0) {
                stamp = s.testStamp;
                s.testStamp = -1;
            }
            VelocityTracker::EventClock::map(stamp, s.arrivalNow());
            const QEvent::Type type = event->type();
            bool lifted = type == QEvent::TouchEnd || type == QEvent::TouchCancel
                          || type == QEvent::MouseButtonRelease || type == QEvent::TabletRelease;
            if (type == QEvent::TouchUpdate) {
                for (const QEventPoint &p : pe->points())
                    lifted = lifted || p.state() == QEventPoint::Released;
            }
            s.lifted = lifted;
            auto &pts = clockState().points;
            pts.clear();
            for (const QEventPoint &p : pe->points())
                pts.append({p.id(), p.position()});   // window-local: the Quick scene
        }
        return false;
    }
};

QPointer<PointerEventFilter> g_filter;

} // namespace

void VelocityTracker::EventClock::ensureInstalled()
{
    if (g_filter || !QCoreApplication::instance())
        return;
    g_filter = new PointerEventFilter(QCoreApplication::instance());
    QCoreApplication::instance()->installEventFilter(g_filter);
}

double VelocityTracker::EventClock::map(double timestampMs, double arrivalMs)
{
    ClockState &s = clockState();
    const double offset = arrivalMs - timestampMs;
    if (!s.have) {
        s.have = true;
        s.base = offset;
        s.lastMapped = arrivalMs;
        s.lastArrival = arrivalMs;
        s.lastTimestamp = timestampMs;
        return arrivalMs;
    }
    const double elapsed = qMax(0.0, arrivalMs - s.lastArrival);
    // Timestamps that stand still (or go back) while real time passes are not an input device's
    // clock (synthetic test input moves them 1 ms per event): the event is as far from the one
    // before it as their arrivals are (never after its own arrival; it does not jump there
    // either, which would add whatever the events before it lagged to the gap between them).
    // Otherwise keep the smallest recent latency; a burst after a stall has real spacing and
    // lower latencies.
    if (timestampMs - s.lastTimestamp <= 2 && elapsed >= 8)
        s.base = qMin(arrivalMs, s.lastMapped + elapsed * (1 + kBaseDrift)) - timestampMs;
    else
        s.base = qMin(offset, s.base + kBaseDrift * elapsed);
    s.lastTimestamp = timestampMs;
    double t = qBound(arrivalMs - kMaxLagMs, timestampMs + s.base, arrivalMs);
    t = qMax(t, s.lastMapped);
    s.lastMapped = t;
    s.lastArrival = arrivalMs;
    return t;
}

double VelocityTracker::EventClock::eventTime()
{
    const ClockState &s = clockState();
    return s.have ? s.lastMapped : -1;
}

double VelocityTracker::EventClock::now()
{
    ClockState &s = clockState();
    const double a = s.arrivalNow();
    return s.have ? s.lastMapped + (a - s.lastArrival) : a;
}

bool VelocityTracker::EventClock::lifted()
{
    return clockState().lifted;
}

bool VelocityTracker::EventClock::pointPosition(int id, QPointF *scenePos)
{
    for (const auto &p : clockState().points) {
        if (p.first == id) {
            *scenePos = p.second;
            return true;
        }
    }
    return false;
}

QVariant VelocityTracker::eventPointPosition(int pointId) const
{
    QPointF p;
    if (!EventClock::pointPosition(pointId, &p))
        return {};
    return p;
}

void VelocityTracker::EventClock::stampNextEventForTest(double timestampMs)
{
    clockState().testStamp = timestampMs;
}

double VelocityTracker::EventClock::lastTimestamp()
{
    const ClockState &s = clockState();
    return s.have ? s.lastTimestamp : -1;
}

void VelocityTracker::EventClock::resetForTest()
{
    ClockState &s = clockState();
    s.have = false;
    s.testStamp = -1;
    s.lifted = false;
    s.base = s.lastMapped = s.lastArrival = s.lastTimestamp = 0;
    s.points.clear();
}

VelocityTracker::VelocityTracker(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
}

double VelocityTracker::now() const
{
    return m_eventTime ? EventClock::now() : double(m_clock.elapsed());
}

double VelocityTracker::eventTimestamp() const
{
    if (!m_eventTime)
        return now();
    const double t = EventClock::eventTime();
    return t < 0 ? now() : t;
}

void VelocityTracker::setWindowMs(int ms)
{
    if (m_window == ms)
        return;
    m_window = qMax(1, ms);
    Q_EMIT parametersChanged();
}

void VelocityTracker::setRestMs(int ms)
{
    if (m_rest == ms)
        return;
    m_rest = qMax(0, ms);
    Q_EMIT parametersChanged();
}

void VelocityTracker::setMaxVelocity(qreal v)
{
    if (m_max == v)
        return;
    m_max = qMax<qreal>(0, v);
    Q_EMIT parametersChanged();
}

void VelocityTracker::setMinVelocity(qreal v)
{
    if (m_min == v)
        return;
    m_min = qMax<qreal>(0, v);
    Q_EMIT parametersChanged();
}

void VelocityTracker::setMinSamples(int n)
{
    if (m_minSamples == n)
        return;
    m_minSamples = qMax(1, n);
    Q_EMIT parametersChanged();
}

void VelocityTracker::setReversalThreshold(qreal d)
{
    if (m_reversal == d)
        return;
    m_reversal = qMax<qreal>(0, d);
    Q_EMIT parametersChanged();
}

void VelocityTracker::setAxis(Axis a)
{
    if (m_axis == a)
        return;
    m_axis = a;
    m_mainAxis = -1;
    Q_EMIT parametersChanged();
}

void VelocityTracker::setEventTime(bool on)
{
    if (m_eventTime == on)
        return;
    m_eventTime = on;
    if (on)
        EventClock::ensureInstalled();
    m_samples.clear();
    Q_EMIT parametersChanged();
}

// Hysteresis reversal (reversalThreshold > 0): follow the furthest point reached on the main axis;
// once the finger is `reversalThreshold` back from it, the samples before that turning point go.
void VelocityTracker::cutReversal(qreal x, qreal y, double t)
{
    if (m_samples.isEmpty()) {
        m_origin = QPointF(x, y);
        m_mainAxis = -1;
        m_dir = 0;
        return;
    }
    const int ax = m_axis != AutoAxis ? int(m_axis)
                   : (qAbs(x - m_origin.x()) >= qAbs(y - m_origin.y()) ? int(XAxis) : int(YAxis));
    const qreal c = along(ax, x, y);
    if (ax != m_mainAxis) {
        const Sample &last = m_samples.last();
        m_mainAxis = ax;
        m_dir = 0;
        m_extreme = along(ax, last.x, last.y);
        m_extremeT = last.t;
    }
    if (m_dir == 0) {
        if (c != m_extreme) {
            m_dir = c > m_extreme ? 1 : -1;
            m_extreme = c;
            m_extremeT = t;
        }
    } else if ((c - m_extreme) * m_dir >= 0) {
        m_extreme = c;
        m_extremeT = t;
    } else if ((m_extreme - c) * m_dir >= m_reversal) {
        int k = 0;
        while (k < m_samples.size() && m_samples[k].t < m_extremeT)
            ++k;
        m_samples.remove(0, k);
        m_dir = -m_dir;
        m_extreme = c;
        m_extremeT = t;
    }
}

void VelocityTracker::addSample(qreal x, qreal y, double timeMs)
{
    const double t = timeMs >= 0 ? timeMs : (m_eventTime ? eventTimestamp() : now());
    // A sample from the past (clock mix-up) restarts the series.
    if (!m_samples.isEmpty() && t < m_samples.last().t)
        m_samples.clear();
    // A reversal of direction starts a new series at the turning point: the fling is what the finger
    // does after it turned, not the average of both directions.
    const int n = int(m_samples.size());
    if (m_reversal > 0) {
        cutReversal(x, y, t);
    } else if (n >= 2) {
        const Sample &p = m_samples[n - 1];
        const Sample &q = m_samples[n - 2];
        const bool useX = m_axis == XAxis || (m_axis == AutoAxis && qAbs(x - p.x) >= qAbs(y - p.y));
        const qreal now = useX ? x - p.x : y - p.y;
        const qreal before = useX ? p.x - q.x : p.y - q.y;
        if ((now > 0 && before < 0) || (now < 0 && before > 0))
            m_samples.remove(0, n - 1);
    }
    m_samples.append({t, x, y});
    // The window; sparse reports (fewer than minSamples in it) may reach back 1.5 windows.
    while (m_samples.size() > 1) {
        const double age = t - m_samples.first().t;
        if (age <= m_window || (m_samples.size() <= m_minSamples && age <= 1.5 * m_window))
            break;
        m_samples.removeFirst();
    }
    while (m_samples.size() > 32)
        m_samples.removeFirst();
    Q_EMIT samplesChanged();
}

void VelocityTracker::reset()
{
    m_mainAxis = -1;
    m_dir = 0;
    if (m_samples.isEmpty())
        return;
    m_samples.clear();
    Q_EMIT samplesChanged();
}

QPointF VelocityTracker::velocity() const
{
    const int n = int(m_samples.size());
    if (n < 2)
        return {};
    // Least-squares slope of position over time, centred for precision.
    double mt = 0, mx = 0, my = 0;
    for (const Sample &s : m_samples) {
        mt += s.t;
        mx += s.x;
        my += s.y;
    }
    mt /= n;
    mx /= n;
    my /= n;
    double stt = 0, stx = 0, sty = 0;
    for (const Sample &s : m_samples) {
        const double dt = s.t - mt;
        stt += dt * dt;
        stx += dt * (s.x - mx);
        sty += dt * (s.y - my);
    }
    if (stt <= 1e-9)
        return {};
    return QPointF(stx / stt * 1000.0, sty / stt * 1000.0);
}

double VelocityTracker::idleMs(double timeMs) const
{
    if (m_samples.isEmpty())
        return 1e9;
    // Once the finger has lifted, the time that passes is not the finger resting: a release
    // handler that runs late (the frame before it was slow, or the move delivered just before
    // the release took long) still sees the pause the finger made, not its own delay.
    const double t = timeMs >= 0 ? timeMs
                     : (m_eventTime && EventClock::lifted() && EventClock::eventTime() >= 0) ? EventClock::eventTime()
                     : now();
    return t - m_samples.last().t;
}

QPointF VelocityTracker::releaseVelocity(double timeMs) const
{
    if (m_samples.size() < 2 || idleMs(timeMs) > m_rest)
        return {};
    QPointF v = velocity();
    auto fix = [this](qreal c) {
        c = qBound(-m_max, c, m_max);
        return qAbs(c) < m_min ? 0.0 : c;
    };
    return QPointF(fix(v.x()), fix(v.y()));
}
