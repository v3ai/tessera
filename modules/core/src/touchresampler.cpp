// SPDX-License-Identifier: GPL-3.0-or-later
#include "touchresampler.h"

#include <QJSEngine>
#include <QtMath>

#include "session.h"

namespace {
constexpr double kKeepMs = 250;   // history kept: longer than any bracket we may need
}

TouchResampler::TouchResampler(QObject *parent) : QObject(parent)
{
    m_velocity.setEventTime(true);
    m_velocity.setReversalThreshold(4);
    m_velocity.setMinSamples(3);
}

#define TR_SET(name, member, value) \
    void TouchResampler::name(decltype(member) v) { \
        if (member == (value)) \
            return; \
        member = (value); \
        Q_EMIT parametersChanged(); \
    }
TR_SET(setEnabled, m_enabled, v)
TR_SET(setOffsetMs, m_offset, qMax<qreal>(0, v))
TR_SET(setMaxExtrapolationMs, m_maxExtrapolation, qMax<qreal>(0, v))
TR_SET(setExtrapolationRatio, m_ratio, qBound<qreal>(0, v, 1))
TR_SET(setMinDeltaMs, m_minDelta, qMax<qreal>(0, v))
#undef TR_SET

void TouchResampler::setRestMs(int ms)
{
    if (m_velocity.restMs() == ms)
        return;
    m_velocity.setRestMs(ms);
    Q_EMIT parametersChanged();
}

void TouchResampler::setWindowMs(int ms)
{
    if (m_velocity.windowMs() == ms)
        return;
    m_velocity.setWindowMs(ms);
    Q_EMIT parametersChanged();
}

void TouchResampler::addSample(qreal x, qreal y, double timeMs)
{
    if (timeMs < 0)
        timeMs = VelocityTracker::EventClock::eventTime() >= 0 ? VelocityTracker::EventClock::eventTime()
                                                               : VelocityTracker::EventClock::now();
    if (m_samples.isEmpty() || qAbs(x - m_samples.last().x) + qAbs(y - m_samples.last().y) > 0.25)
        m_lastMoveT = timeMs;
    if (!m_samples.isEmpty() && timeMs <= m_samples.last().t) {
        // Same report time (or an older one): the newer position replaces it.
        m_samples.last().x = x;
        m_samples.last().y = y;
    } else {
        m_samples.append({timeMs, x, y});
    }
    while (m_samples.size() > 2 && timeMs - m_samples.first().t > kKeepMs)
        m_samples.removeFirst();
    m_velocity.addSample(x, y, timeMs);
    Q_EMIT samplesChanged();
}

void TouchResampler::reset()
{
    m_samples.clear();
    m_lastMoveT = -1;
    m_velocity.reset();
    Q_EMIT samplesChanged();
}

QPointF TouchResampler::positionAt(double t) const
{
    const int n = int(m_samples.size());
    if (n == 0)
        return {};
    const Sample &newest = m_samples.last();
    if (n == 1 || !m_enabled)
        return {newest.x, newest.y};
    const Sample &prev = m_samples[n - 2];
    const double gap = newest.t - prev.t;
    // The newest two reports have no spacing to work with: take the finger as last seen.
    if (gap < m_minDelta)
        return {newest.x, newest.y};
    if (t >= newest.t) {
        const double ahead = qMin(t - newest.t, qMin<double>(m_maxExtrapolation, m_ratio * gap));
        const double k = ahead / gap;
        return {newest.x + (newest.x - prev.x) * k, newest.y + (newest.y - prev.y) * k};
    }
    // Interpolate between the reports around t (newest bracket first).
    for (int i = n - 1; i >= 1; --i) {
        const Sample &a = m_samples[i - 1];
        const Sample &b = m_samples[i];
        if (t >= a.t) {
            const double d = b.t - a.t;
            if (d < m_minDelta)
                return {b.x, b.y};
            const double k = (t - a.t) / d;
            return {a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k};
        }
    }
    const Sample &first = m_samples.first();
    return {first.x, first.y};
}

QPointF TouchResampler::resampled(double frameTimeMs) const
{
    if (frameTimeMs < 0)
        frameTimeMs = VelocityTracker::EventClock::now();
    return positionAt(frameTimeMs - m_offset);
}

QPointF TouchResampler::releaseVelocity(double timeMs) const
{
    if (m_samples.isEmpty())
        return {};
    const double stillFor = m_velocity.idleMs(timeMs) + (m_samples.last().t - m_lastMoveT);
    if (stillFor > m_velocity.restMs())
        return {};
    return m_velocity.releaseVelocity(timeMs);
}

TouchTune::TouchTune()
{
    if (qEnvironmentVariableIsSet("TESSERA_TOUCH_RESAMPLE"))
        m_force = qEnvironmentVariableIntValue("TESSERA_TOUCH_RESAMPLE") > 0 ? 1 : 0;
}

TouchTune *TouchTune::instance()
{
    static TouchTune *t = new TouchTune;
    return t;
}

TouchTune *TouchTune::create(QQmlEngine *, QJSEngine *)
{
    auto *t = instance();
    QJSEngine::setObjectOwnership(t, QJSEngine::CppOwnership);
    return t;
}

void TouchTune::setForce(int f)
{
    f = qBound(-1, f, 1);
    if (f == m_force)
        return;
    m_force = f;
    Q_EMIT changed();
}

bool TouchTune::resample() const
{
    return m_force >= 0 ? m_force > 0 : !Session::instance()->mock();
}
