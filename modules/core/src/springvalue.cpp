// SPDX-License-Identifier: GPL-3.0-or-later
#include "springvalue.h"

#include <QJSValue>
#include <QtMath>
#include <cmath>

using namespace TesseraPrivate;

SpringTicker::SpringTicker(SpringValue *owner)
    : QAbstractAnimation(owner)
    , m_owner(owner)
{
}

void SpringTicker::updateCurrentTime(int currentTime)
{
    const int dtMs = currentTime - m_last;
    m_last = currentTime;
    if (dtMs > 0)
        m_owner->step(qMin(dtMs, 64) / 1000.0); // clamp after stalls to avoid jumps
}

SpringValue::SpringValue(QObject *parent)
    : QObject(parent)
    , m_ticker(new SpringTicker(this))
{
    connect(m_ticker, &QAbstractAnimation::stateChanged, this, &SpringValue::runningChanged);
    m_clock.start();
}

SpringValue::~SpringValue() = default;

bool SpringValue::running() const
{
    return m_ticker->state() == QAbstractAnimation::Running;
}

void SpringValue::setValueInternal(qreal v)
{
    if (m_value == v)
        return;
    m_value = v;
    Q_EMIT valueChanged();
}

void SpringValue::setTarget(qreal target)
{
    if (m_target != target) {
        m_target = target;
        Q_EMIT targetChanged();
    }
    start();
}

void SpringValue::setVelocity(qreal v)
{
    if (m_velocity == v)
        return;
    m_velocity = v;
    Q_EMIT velocityChanged();
}

void SpringValue::setResponse(qreal r)
{
    r = qMax<qreal>(0.01, r);
    if (m_response == r)
        return;
    m_response = r;
    Q_EMIT responseChanged();
}

void SpringValue::setDampingFraction(qreal d)
{
    d = qMax<qreal>(0.0, d);
    if (m_damping == d)
        return;
    m_damping = d;
    Q_EMIT dampingFractionChanged();
}

void SpringValue::setPreset(const QVariant &preset)
{
    m_preset = preset;
    QVariantMap m = preset.toMap();
    if (m.isEmpty() && preset.canConvert<QJSValue>()) {
        const QJSValue js = preset.value<QJSValue>();
        m = js.toVariant().toMap();
    }
    if (m.contains(QStringLiteral("response")))
        setResponse(m.value(QStringLiteral("response")).toReal());
    if (m.contains(QStringLiteral("dampingFraction")))
        setDampingFraction(m.value(QStringLiteral("dampingFraction")).toReal());
    Q_EMIT presetChanged();
}

void SpringValue::setEpsilon(qreal e)
{
    if (m_epsilon == e)
        return;
    m_epsilon = e;
    Q_EMIT epsilonChanged();
}

void SpringValue::snapTo(qreal v)
{
    m_ticker->stop();
    const qint64 now = m_clock.elapsed();
    // drop samples older than 100 ms; keep the last 8
    if (m_sampleCount > 0 && now - m_samples[m_sampleCount - 1].t > 100)
        m_sampleCount = 0;
    if (m_sampleCount == 8) {
        for (int i = 1; i < 8; ++i)
            m_samples[i - 1] = m_samples[i];
        --m_sampleCount;
    }
    m_samples[m_sampleCount++] = {now, v};
    setVelocity(trackedVelocity());
    setValueInternal(v);
    if (m_target != v) {
        m_target = v;
        Q_EMIT targetChanged();
    }
}

qreal SpringValue::trackedVelocity() const
{
    if (m_sampleCount < 2)
        return 0;
    const qint64 now = m_clock.elapsed();
    int first = 0;
    while (first < m_sampleCount - 1 && now - m_samples[first].t > 100)
        ++first;
    const Sample &a = m_samples[first];
    const Sample &b = m_samples[m_sampleCount - 1];
    const qint64 dt = b.t - a.t;
    if (dt <= 0)
        return 0;
    return (b.v - a.v) * 1000.0 / dt;
}

void SpringValue::animateTo(qreal target, const QVariant &velocity)
{
    if (velocity.isValid() && !velocity.isNull())
        setVelocity(velocity.toReal());
    m_sampleCount = 0;
    setTarget(target);
}

void SpringValue::stop()
{
    m_ticker->stop();
    setVelocity(0);
}

void SpringValue::start()
{
    m_sampleCount = 0;
    if (qAbs(m_value - m_target) < m_epsilon && qAbs(m_velocity) < m_epsilon * 60) {
        setValueInternal(m_target);
        setVelocity(0);
        m_ticker->stop();
        return;
    }
    if (!running()) {
        m_ticker->m_last = 0;
        m_ticker->start();
    }
}

void SpringValue::advance(qreal seconds)
{
    m_ticker->stop();
    step(seconds);
}

void SpringValue::step(qreal dt)
{
    const qreal omega = 2.0 * M_PI / m_response;
    const qreal k = omega * omega;
    const qreal c = 2.0 * m_damping * omega;
    qreal x = m_value - m_target;
    qreal v = m_velocity;
    // semi-implicit Euler with small sub-steps: stable for stiff presets
    const int n = qMax(1, int(std::ceil(dt / (1.0 / 480.0))));
    const qreal h = dt / n;
    for (int i = 0; i < n; ++i) {
        const qreal a = -k * x - c * v;
        v += a * h;
        x += v * h;
    }
    const bool done = qAbs(x) < m_epsilon && qAbs(v) < m_epsilon * 60;
    if (done) {
        setVelocity(0);
        setValueInternal(m_target);
        if (running())
            m_ticker->stop();
        Q_EMIT settled();
        return;
    }
    setVelocity(v);
    setValueInternal(m_target + x);
}

qreal SpringValue::settlingTime() const
{
    // envelope decay exp(-zeta*omega*t) to epsilon relative to a unit move
    const qreal omega = 2.0 * M_PI / m_response;
    const qreal zeta = qMax<qreal>(0.05, qMin<qreal>(1.0, m_damping));
    return std::log(1.0 / qMax<qreal>(1e-4, m_epsilon)) / (zeta * omega);
}
