// SPDX-License-Identifier: GPL-3.0-or-later
#include "springvalue.h"

#include "session.h"
#include "shellstate.h"

#include <QJSValue>
#include <QPointer>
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
    if (!m_owner) { // the spring was destroyed while running: stop from inside a tick
        stop();
        deleteLater();
        return;
    }
    const int dtMs = currentTime - m_last;
    m_last = currentTime;
    if (!m_owner->m_halted && dtMs > 0) {
        const QPointer<SpringValue> owner(m_owner);
        owner->m_inTick = true;
        owner->step(qMin(dtMs, 64) / 1000.0); // clamp after stalls to avoid jumps
        if (!owner) // destroyed by a settled() handler
            return;
        owner->m_inTick = false;
    }
    // Stop only from inside a tick: stopping an animation outside the animation driver's tick
    // (snapTo() from a touch handler, a start and a stop in one call stack) can make the unified
    // timer stop a driver that is not running ("stopAnimationDriver: driver is not running").
    if (m_owner->m_halted) {
        m_owner->m_halted = false;
        stop();
    }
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

SpringValue::~SpringValue()
{
    // Destroying a running animation stops it outside the driver's tick: let the ticker outlive
    // the spring for one more tick instead.
    if (m_ticker->state() == QAbstractAnimation::Running) {
        disconnect(m_ticker, nullptr, this, nullptr);
        m_ticker->m_owner = nullptr;
        m_ticker->setParent(nullptr);
    }
}

bool SpringValue::running() const
{
    return m_ticker->state() == QAbstractAnimation::Running && !m_halted;
}

void SpringValue::halt()
{
    if (m_inTick) {
        m_ticker->stop(); // inside the driver's tick: stopping right away is safe
        return;
    }
    if (m_ticker->state() != QAbstractAnimation::Running || m_halted)
        return;
    m_halted = true;
    Q_EMIT runningChanged();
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
    halt();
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
    halt();
    setVelocity(0);
    setValueInternal(m_target);
    Q_EMIT settled();
}

void SpringValue::stop()
{
    halt();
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
        halt();
        return;
    }
    if (m_ticker->state() == QAbstractAnimation::Running) {
        if (m_halted) { // a stop was pending: keep the ticker going
            m_halted = false;
            Q_EMIT runningChanged();
        }
    } else {
        m_ticker->m_last = 0;
        m_ticker->start();
    }
}

void SpringValue::advance(qreal seconds)
{
    halt();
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
        halt();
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
