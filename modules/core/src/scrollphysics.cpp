// SPDX-License-Identifier: GPL-3.0-or-later
#include "scrollphysics.h"

#include "session.h"

#include <QAbstractAnimation>
#include <QtMath>

#include <cmath>

namespace {
constexpr qreal kC = 0.55;              // rubber-band constant (2.6)
constexpr qreal kCap = 8000;            // release velocity cap (3.2)
constexpr qreal kStopSpeed = 5;         // coasting stops below this (3.2)
constexpr qreal kBounceCap = 4000;      // velocity handed to the edge spring (3.3)
constexpr qreal kMaxOvershoot = 0.15;   // x viewport (3.3)
constexpr qreal kRepeatMin = 600;       // repeated flick threshold (3.2)
constexpr qreal kRepeatGain = 0.8;
constexpr qreal kBounceResponse = 0.50; // Motion.bounceBack
constexpr qreal kSmoothResponse = 0.50; // Motion.smooth
} // namespace

namespace TesseraPrivate {
class ScrollTicker : public QAbstractAnimation
{
public:
    explicit ScrollTicker(ScrollPhysics *owner)
        : QAbstractAnimation(owner)
        , m_owner(owner)
    {
    }
    int duration() const override { return -1; }
    int m_last = 0;

protected:
    void updateCurrentTime(int currentTime) override
    {
        const int dt = currentTime - m_last;
        m_last = currentTime;
        if (dt > 0)
            m_owner->advance(qMin(dt, 64) / 1000.0);
    }

private:
    ScrollPhysics *m_owner;
};
} // namespace TesseraPrivate

using TesseraPrivate::ScrollTicker;

ScrollPhysics::ScrollPhysics(QObject *parent)
    : QObject(parent)
    , m_ticker(new ScrollTicker(this))
{
}

ScrollPhysics::~ScrollPhysics() = default;

qreal ScrollPhysics::rubberBand(qreal x, qreal d, qreal c)
{
    if (d <= 0)
        return 0;
    const qreal ax = qAbs(x);
    const qreal shown = (1.0 - 1.0 / (ax * c / d + 1.0)) * d;
    return x < 0 ? -shown : shown;
}

qreal ScrollPhysics::rubberBandInverse(qreal shown, qreal d, qreal c)
{
    if (d <= 0)
        return 0;
    const qreal as = qMin(qAbs(shown), d * 0.999);
    const qreal x = d * as / (c * (d - as));
    return shown < 0 ? -x : x;
}

qreal ScrollPhysics::project(qreal v) const
{
    return m_pos + (v / 1000.0) * m_rate / (1.0 - m_rate);
}

qreal ScrollPhysics::overshoot() const
{
    if (m_pos < m_min)
        return m_pos - m_min;
    if (m_pos > maximum())
        return m_pos - maximum();
    return 0;
}

qreal ScrollPhysics::display(qreal raw) const
{
    if (raw < m_min)
        return m_min + rubberBand(raw - m_min, m_viewport, kC);
    if (raw > maximum())
        return maximum() + rubberBand(raw - maximum(), m_viewport, kC);
    return raw;
}

qreal ScrollPhysics::rawFor(qreal shown) const
{
    if (shown < m_min)
        return m_min + rubberBandInverse(shown - m_min, m_viewport, kC);
    if (shown > maximum())
        return maximum() + rubberBandInverse(shown - maximum(), m_viewport, kC);
    return shown;
}

qreal ScrollPhysics::snapped(qreal p) const
{
    return m_pixelRatio > 0 ? std::round(p * m_pixelRatio) / m_pixelRatio : p;
}

void ScrollPhysics::setState(State s)
{
    if (m_state == s)
        return;
    m_state = s;
    if (!moving() && m_ticker->state() == QAbstractAnimation::Running)
        m_ticker->stop();
    Q_EMIT stateChanged();
}

void ScrollPhysics::setPos(qreal p, qreal v)
{
    const bool changed = p != m_pos || v != m_velocity;
    m_pos = p;
    m_velocity = v;
    if (changed)
        Q_EMIT positionChanged();
}

void ScrollPhysics::setPosition(qreal p)
{
    setState(Idle);
    setPos(p, 0);
}

void ScrollPhysics::setMinimum(qreal v)
{
    if (m_min == v)
        return;
    m_min = v;
    Q_EMIT boundsChanged();
}

void ScrollPhysics::setMaximum(qreal v)
{
    if (m_max == v)
        return;
    m_max = v;
    Q_EMIT boundsChanged();
}

void ScrollPhysics::setViewportSize(qreal v)
{
    v = qMax<qreal>(1, v);
    if (m_viewport == v)
        return;
    m_viewport = v;
    Q_EMIT boundsChanged();
}

void ScrollPhysics::setRate(qreal r)
{
    r = qBound<qreal>(0.5, r, 0.9999);
    if (m_rate == r)
        return;
    m_rate = r;
    Q_EMIT parametersChanged();
}

void ScrollPhysics::setSlop(qreal s)
{
    if (m_slop == s)
        return;
    m_slop = qMax<qreal>(0, s);
    Q_EMIT parametersChanged();
}

void ScrollPhysics::setPixelRatio(qreal r)
{
    if (m_pixelRatio == r)
        return;
    m_pixelRatio = r;
    Q_EMIT parametersChanged();
}

void ScrollPhysics::setDriven(bool on)
{
    if (m_driven == on)
        return;
    m_driven = on;
    if (!on)
        m_ticker->stop();
    else
        ensureTicking();
    Q_EMIT parametersChanged();
}

void ScrollPhysics::ensureTicking()
{
    if (m_driven && moving() && m_ticker->state() != QAbstractAnimation::Running) {
        m_ticker->m_last = 0;
        m_ticker->start();
    }
}

// ------------------------------------------------------------------ touch

void ScrollPhysics::touchDown(qreal finger, double timeMs)
{
    const bool wasMoving = moving();
    m_catchVelocity = m_state == Coasting ? m_velocity : 0;
    m_caught = wasMoving;
    m_downFinger = finger;
    m_tracker.reset();
    m_tracker.addSample(finger, 0, timeMs);
    // Stops on this frame, exactly where it is.
    setPos(m_pos, 0);
    setState(Tracking);
    if (wasMoving)
        Q_EMIT caught();
}

void ScrollPhysics::touchMove(qreal finger, double timeMs)
{
    if (!touching())
        return;
    m_tracker.addSample(finger, 0, timeMs);
    if (m_state == Tracking) {
        if (qAbs(finger - m_downFinger) < m_slop)
            return;
        // Offsets count from where the slop was crossed: no jump.
        m_fingerStart = finger;
        m_rawStart = rawFor(m_pos);
        setState(Dragging);
        Q_EMIT dragStarted();
        return;
    }
    const qreal raw = m_rawStart - (finger - m_fingerStart);
    setPos(display(raw), -m_tracker.velocity().x());
}

bool ScrollPhysics::touchUp(double timeMs)
{
    if (m_state == Tracking) {
        const bool tap = !m_caught;
        setState(Idle);
        if (overshoot() != 0)
            startSpring(qBound(m_min, m_pos, maximum()), 0, kBounceResponse); // caught mid-bounce
        if (tap)
            Q_EMIT tapped();
        return tap;
    }
    if (m_state != Dragging)
        return false;
    const qreal v = -m_tracker.releaseVelocity(timeMs).x();
    release(v);
    return false;
}

void ScrollPhysics::touchCancel()
{
    if (!touching())
        return;
    setState(Idle);
    release(0);
}

void ScrollPhysics::release(qreal v)
{
    v = qBound(-kCap, v, kCap);
    // Repeated flicks: a new flick the same way while still coasting fast adds to it.
    if (m_catchVelocity != 0 && qAbs(m_catchVelocity) > kRepeatMin && (v > 0) == (m_catchVelocity > 0) && v != 0)
        v = qBound(-kCap, v + kRepeatGain * m_catchVelocity, kCap);
    m_catchVelocity = 0;
    m_caught = false;
    Q_EMIT released(v);
    const qreal over = overshoot();
    if (over != 0) {
        // Rubber-banded: back to the bound, velocity in displayed units (curve slope at this point).
        const qreal x = qAbs(rubberBandInverse(over, m_viewport, kC));
        const qreal k = x * kC / m_viewport + 1.0;
        startSpring(over < 0 ? m_min : maximum(), v * kC / (k * k), kBounceResponse);
        return;
    }
    if (qAbs(v) < kStopSpeed) {
        setState(Idle);
        setPos(snapped(m_pos), 0);
        Q_EMIT settled();
        return;
    }
    startCoast(v);
}

void ScrollPhysics::stop()
{
    setState(Idle);
    setPos(m_pos, 0);
}

void ScrollPhysics::scrollTo(qreal target, bool animated)
{
    target = qBound(m_min, target, maximum());
    if (!animated) {
        setPosition(target);
        return;
    }
    // Very long distances: jump to one viewport from the target first.
    if (qAbs(target - m_pos) > 10 * m_viewport)
        setPos(target + (m_pos > target ? m_viewport : -m_viewport), m_velocity);
    startSpring(target, m_velocity, kSmoothResponse);
}

// ------------------------------------------------------------------ simulation

void ScrollPhysics::startCoast(qreal v)
{
    if (Session::instance()->instantAnimations()) {
        const qreal end = qBound(m_min, project(v), maximum());
        setState(Idle);
        setPos(snapped(end), 0);
        Q_EMIT settled();
        return;
    }
    m_coastFrom = m_pos;
    m_coastV0 = v;
    m_coastMs = 0;
    m_velocity = v;
    setState(Coasting);
    ensureTicking();
}

void ScrollPhysics::startSpring(qreal target, qreal v, qreal response)
{
    if (Session::instance()->instantAnimations()) {
        setState(Idle);
        setPos(target, 0);
        Q_EMIT settled();
        return;
    }
    m_clampOvershoot = false;
    m_springTarget = target;
    m_springX0 = m_pos - target;
    m_springV0 = v;
    m_springT = 0;
    m_omega = 2.0 * M_PI / response;
    setState(Springing);
    ensureTicking();
}

void ScrollPhysics::finish()
{
    setState(Idle);
    Q_EMIT settled();
}

void ScrollPhysics::advance(qreal seconds)
{
    if (seconds <= 0)
        return;
    if (m_state == Coasting) {
        m_coastMs += seconds * 1000.0;
        const qreal decay = std::pow(m_rate, m_coastMs);
        const qreal p = m_coastFrom + (m_coastV0 / 1000.0) * m_rate * (1.0 - decay) / (1.0 - m_rate);
        const qreal v = m_coastV0 * decay;
        const qreal lo = m_min, hi = maximum();
        if (p < lo || p > hi) {
            // Into an edge: at the moment of crossing, the bounceBack spring takes the coasting
            // velocity (3.3) and runs for the rest of this step.
            const qreal bound = p < lo ? lo : hi;
            const qreal k = (bound - m_coastFrom) * 1000.0 * (1.0 - m_rate) / (m_coastV0 * m_rate);
            qreal crossMs = m_coastMs;
            if (k > 0 && k < 1)
                crossMs = qMin(m_coastMs, std::log(1.0 - k) / std::log(m_rate));
            const qreal vCross = m_coastV0 * std::pow(m_rate, crossMs);
            const qreal rest = (m_coastMs - crossMs) / 1000.0;
            setPos(bound, vCross);
            startSpring(bound, qBound(-kBounceCap, vCross, kBounceCap), kBounceResponse);
            m_clampOvershoot = true;
            if (rest > 0 && m_state == Springing)
                advance(rest);
            return;
        }
        if (qAbs(v) < kStopSpeed) {
            setPos(snapped(p), 0);
            finish();
            return;
        }
        setPos(p, v);
        return;
    }
    if (m_state == Springing) {
        m_springT += seconds;
        const qreal w = m_omega, t = m_springT;
        const qreal e = std::exp(-w * t);
        const qreal b = m_springV0 + w * m_springX0;
        qreal x = (m_springX0 + b * t) * e;
        const qreal v = (m_springV0 - w * t * b) * e;
        if (m_clampOvershoot)
            x = qBound(-kMaxOvershoot * m_viewport, x, kMaxOvershoot * m_viewport);
        if (qAbs(x) < 0.01 && qAbs(v) < 1.0) {
            m_clampOvershoot = false;
            setPos(m_springTarget, 0);
            finish();
            return;
        }
        setPos(m_springTarget + x, v);
    }
}
