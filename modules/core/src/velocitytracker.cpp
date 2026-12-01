// SPDX-License-Identifier: GPL-3.0-or-later
#include "velocitytracker.h"

#include <QtMath>

VelocityTracker::VelocityTracker(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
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

void VelocityTracker::addSample(qreal x, qreal y, double timeMs)
{
    const double t = timeMs < 0 ? now() : timeMs;
    // A sample from the past (clock mix-up) restarts the series.
    if (!m_samples.isEmpty() && t < m_samples.last().t)
        m_samples.clear();
    m_samples.append({t, x, y});
    while (m_samples.size() > 1 && t - m_samples.first().t > m_window)
        m_samples.removeFirst();
    while (m_samples.size() > 32)
        m_samples.removeFirst();
    Q_EMIT samplesChanged();
}

void VelocityTracker::reset()
{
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
    const double t = timeMs < 0 ? now() : timeMs;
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
