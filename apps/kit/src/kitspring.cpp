// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitspring.h"

#include <QJSValue>
#include <QPointer>
#include <QQmlEngine>

#include "kitsettings.h"
#include <QtMath>
#include <cmath>

using namespace KitPrivate;

SpringTicker::SpringTicker(KitSpring *owner)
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
        // Inside the driver's tick: a spring that comes to rest stops its ticker right away,
        // before settled() handlers run (they may start other animations).
        const QPointer<KitSpring> owner(m_owner);
        owner->m_inTick = true;
        owner->step(qMin(dtMs, 64) / 1000.0);
        if (!owner) // destroyed by a settled() handler
            return;
        owner->m_inTick = false;
    }
    // Stop only from inside a tick: stopping an animation outside the animation driver's
    // tick (e.g. snapTo() from a touch handler) can make the unified timer stop a driver the
    // render loop already paused ("stopAnimationDriver: driver is not running").
    if (m_owner->m_halted) {
        m_owner->m_halted = false;
        stop();
    }
}

KitSpring::KitSpring(QObject *parent)
    : QObject(parent)
    , m_ticker(new SpringTicker(this))
{
    connect(m_ticker, &QAbstractAnimation::stateChanged, this, &KitSpring::runningChanged);
    m_clock.start();
}

KitSpring::~KitSpring()
{
    // Destroying a running animation stops it outside the driver's tick (see updateCurrentTime):
    // let the ticker outlive the spring for one more tick instead.
    if (m_ticker->state() == QAbstractAnimation::Running) {
        disconnect(m_ticker, nullptr, this, nullptr);
        m_ticker->m_owner = nullptr;
        m_ticker->setParent(nullptr);
    }
}

bool KitSpring::running() const
{
    return m_ticker->state() == QAbstractAnimation::Running && !m_halted;
}

void KitSpring::halt()
{
    if (m_ticker->state() != QAbstractAnimation::Running || m_halted)
        return;
    m_halted = true;
    Q_EMIT runningChanged();
}

void KitSpring::setValueInternal(qreal v)
{
    if (m_value == v)
        return;
    m_value = v;
    Q_EMIT valueChanged();
}

void KitSpring::setVelocity(qreal v)
{
    if (m_velocity == v)
        return;
    m_velocity = v;
    Q_EMIT velocityChanged();
}

void KitSpring::setResponse(qreal r)
{
    r = qMax<qreal>(0.01, r);
    if (m_response == r)
        return;
    m_response = r;
    Q_EMIT responseChanged();
}

void KitSpring::setDampingFraction(qreal d)
{
    d = qMax<qreal>(0.0, d);
    if (m_damping == d)
        return;
    m_damping = d;
    Q_EMIT dampingFractionChanged();
}

void KitSpring::setEpsilon(qreal e)
{
    e = qMax<qreal>(1e-6, e);
    if (m_epsilon == e)
        return;
    m_epsilon = e;
    Q_EMIT epsilonChanged();
}

void KitSpring::setHonorReduceMotion(bool b)
{
    if (m_honorReduce == b)
        return;
    m_honorReduce = b;
    Q_EMIT honorReduceMotionChanged();
}

bool KitSpring::reduceMotion() const
{
    if (!m_honorReduce)
        return false;
    QQmlEngine *e = qmlEngine(this);
    if (!e)
        return false;
    auto *s = e->singletonInstance<KitSettings *>(QStringLiteral("Tessera.Kit"), QStringLiteral("KitSettings"));
    return s && s->reduceMotion();
}

void KitSpring::setPreset(const QVariant &preset)
{
    m_preset = preset;
    QVariantMap m = preset.toMap();
    if (m.isEmpty() && preset.canConvert<QJSValue>())
        m = preset.value<QJSValue>().toVariant().toMap();
    if (m.contains(QStringLiteral("response")))
        setResponse(m.value(QStringLiteral("response")).toReal());
    if (m.contains(QStringLiteral("dampingFraction")))
        setDampingFraction(m.value(QStringLiteral("dampingFraction")).toReal());
    Q_EMIT presetChanged();
}

void KitSpring::snapTo(qreal v)
{
    halt();
    const qint64 now = m_clock.elapsed();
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

qreal KitSpring::trackedVelocity() const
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
    return dt > 0 ? (b.v - a.v) * 1000.0 / dt : 0;
}

qreal KitSpring::releaseVelocity() const
{
    // Rest rule (motion spec 2.4): a finger that stopped before lifting never flings.
    if (m_sampleCount < 2 || m_clock.elapsed() - m_samples[m_sampleCount - 1].t > 80)
        return 0;
    return trackedVelocity();
}

void KitSpring::animateTo(qreal target, const QVariant &velocity)
{
    if (velocity.isValid() && !velocity.isNull())
        setVelocity(velocity.toReal());
    else if (m_sampleCount > 0)
        setVelocity(releaseVelocity()); // hand-off from the finger samples of snapTo()
    m_sampleCount = 0;
    if (m_target != target) {
        m_target = target;
        Q_EMIT targetChanged();
    }
    // Tests: instant animations jump straight to the target. Reduce motion does not: it removes
    // the bounce (step() clamps the damping to >= 1) but keeps the motion continuous.
    if (KitSettings::systemInstantAnimations() || (qAbs(m_value - m_target) < m_epsilon && qAbs(m_velocity) < m_epsilon * 60)) {
        setValueInternal(m_target);
        setVelocity(0);
        halt();
        Q_EMIT settled();
        return;
    }
    if (m_ticker->state() == QAbstractAnimation::Running) {
        if (m_halted) {
            m_halted = false;
            Q_EMIT runningChanged();
        }
    } else {
        m_ticker->m_last = 0;
        m_ticker->start();
    }
}

void KitSpring::stop()
{
    halt();
    setVelocity(0);
}

void KitSpring::advance(qreal seconds)
{
    halt();
    step(seconds);
}

void KitSpring::step(qreal dt)
{
    const qreal omega = 2.0 * M_PI / m_response;
    const qreal k = omega * omega;
    const qreal c = 2.0 * (reduceMotion() ? qMax<qreal>(1.0, m_damping) : m_damping) * omega;
    qreal x = m_value - m_target;
    qreal v = m_velocity;
    const int n = qMax(1, int(std::ceil(dt * 480.0)));
    const qreal h = dt / n;
    for (int i = 0; i < n; ++i) {
        v += (-k * x - c * v) * h;
        x += v * h;
    }
    if (qAbs(x) < m_epsilon && qAbs(v) < m_epsilon * 60) {
        setVelocity(0);
        setValueInternal(m_target);
        if (m_inTick)
            m_ticker->stop(); // inside the driver's tick: stopping right away is safe
        else
            halt();
        Q_EMIT settled();
        return;
    }
    setVelocity(v);
    setValueInternal(m_target + x);
}
