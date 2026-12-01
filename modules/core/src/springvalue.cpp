// SPDX-License-Identifier: GPL-3.0-or-later
#include "springvalue.h"

#include "session.h"
#include "shellstate.h"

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
    connect(ShellState::instance(), &ShellState::reduceMotionChanged, this, &SpringValue::effectiveDampingFractionChanged);
    connect(this, &SpringValue::dampingFractionChanged, this, &SpringValue::effectiveDampingFractionChanged);
    m_clock.start();
}

qreal SpringValue::effectiveDampingFraction() const
{
    return ShellState::instance()->property("reduceMotion").toBool() ? qMax<qreal>(1.0, m_damping) : m_damping;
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
    if (!m_tracking)
        m_tracker.reset();
    m_tracking = true;
    m_tracker.addSample(v, m_clock.elapsed());
    setVelocity(m_tracker.velocityAt(m_clock.elapsed()));
    setValueInternal(v);
    if (m_target != v) {
        m_target = v;
        Q_EMIT targetChanged();
    }
}

void SpringValue::animateTo(qreal target, const QVariant &velocity)
{
    if (velocity.isValid() && !velocity.isNull())
        setVelocity(velocity.toReal());
    else if (m_tracking)
        setVelocity(m_tracker.releaseVelocity(m_clock.elapsed())); // 80 ms rest rule, cap, floor
    setTarget(target);
}

void SpringValue::jumpToTarget()
{
    m_ticker->stop();
    setVelocity(0);
    setValueInternal(m_target);
    Q_EMIT settled();
}

void SpringValue::stop()
{
    m_ticker->stop();
    setVelocity(0);
}

void SpringValue::start()
{
    m_tracking = false;
    m_tracker.reset();
    if (Session::instance()->instantAnimations()) {
        jumpToTarget();
        return;
    }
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
    if (Session::instance()->instantAnimations()) {
        jumpToTarget();
        return;
    }
    const qreal omega = 2.0 * M_PI / m_response;
    const qreal k = omega * omega;
    const qreal c = 2.0 * effectiveDampingFraction() * omega;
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
    const qreal zeta = qMax<qreal>(0.05, qMin<qreal>(1.0, effectiveDampingFraction()));
    return std::log(1.0 / qMax<qreal>(1e-4, m_epsilon)) / (zeta * omega);
}
