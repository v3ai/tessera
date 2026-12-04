// SPDX-License-Identifier: GPL-3.0-or-later
#include "parallax.h"

#include "registry.h"
#include "session.h"

#include <QAccelerometer>
#include <QJSEngine>
#include <QtMath>

namespace {
constexpr qreal kFullTilt = 4.0;   // m/s^2 away from rest that gives +-1 (about 24 degrees)
constexpr qreal kBaseTauMs = 2500; // rest-pose adaptation
constexpr qreal kSmoothTauMs = 150; // output low-pass (hand tremor is 6-12 Hz; a deliberate tilt is slower)
constexpr int kActiveHz = 20;
constexpr int kIdleHz = 4;         // after kIdleMs without a deliberate movement
constexpr qreal kIdleMs = 2000;
// Dead band: the smoothed tilt must leave the last published tilt by this much (about 1.6 degrees,
// 0.065 of the range) before anything is published at all. Hand tremor and sensor noise stay inside
// it, so a phone held in a hand redraws nothing; once a real tilt starts the output follows
// continuously until it has been steady for kSettleMs, then the dead band closes again.
constexpr qreal kDeadBand = 0.065;
constexpr qreal kSettleMs = 300;
// Smallest change that is published, and the longest rate: every published change repaints the
// scene. 0.03 of the range is about a physical pixel on the FP4 (the wallpaper snaps to whole
// pixels itself, so nothing below 0.5 px ever moves it and glides between publishes); at most 20
// publishes a second (one per active sensor sample). The smoothed value underneath stays
// continuous, so nothing drifts.
constexpr qreal kPublishStep = 0.03;
constexpr qreal kPublishMinMs = 50;
}

Parallax *Parallax::instance()
{
    static Parallax *s = new Parallax;
    return s;
}

Parallax *Parallax::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Parallax::Parallax(QObject *parent)
    : QObject(parent)
{
    Registry::instance()->registerObject(QStringLiteral("Parallax"), this);
}

void Parallax::setAvailable(bool on)
{
    if (m_available == on)
        return;
    m_available = on;
    Q_EMIT availableChanged();
}

void Parallax::retain()
{
    if (++m_users == 1)
        setEnabled(true);
}

void Parallax::release()
{
    if (m_users > 0 && --m_users == 0)
        setEnabled(false);
}

void Parallax::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    Q_EMIT enabledChanged();
    if (on) {
        startSensor();
    } else {
        // Output holds its last value (the wallpaper springs its gain to 0
        // rather than snapping); the rest pose re-learns on the next start.
        stopSensor();
        m_haveBase = false;
    }
}

void Parallax::startSensor()
{
    // Mock mode (tests, screenshots) never touches real hardware.
    if (m_simulated || Session::instance()->mock())
        return;
    if (!m_sensor) {
        m_sensor = new QAccelerometer(this);
        m_sensor->setAccelerationMode(QAccelerometer::Combined);
        m_sensor->setDataRate(kActiveHz);
        connect(m_sensor, &QAccelerometer::readingChanged, this, [this] {
            auto *r = m_sensor->reading();
            const qint64 us = qint64(r->timestamp());
            const qreal dt = m_lastUs ? qreal(us - m_lastUs) / 1000.0 : 33.0;
            m_lastUs = us;
            feed(r->x(), r->y(), qBound<qreal>(1, dt, 500));
        });
    }
    // connectToBackend() fails quietly when no sensor plugin/service exists.
    if (!m_sensor->isConnectedToBackend() && !m_sensor->connectToBackend()) {
        setAvailable(false);
        return;
    }
    m_lastUs = 0;
    m_idle = false;
    m_lastMoveMs = m_nowMs;
    m_sensor->setDataRate(kActiveHz);
    setAvailable(m_sensor->start());
}

// Drop to a trickle when the phone is not being tilted on purpose, back to full rate on a tilt.
void Parallax::updateRate()
{
    const bool idle = !m_tracking && m_nowMs - m_lastMoveMs > kIdleMs;
    if (idle == m_idle)
        return;
    m_idle = idle;
    Q_EMIT idleChanged();
    if (!m_sensor || !m_sensor->isActive())
        return;
    m_sensor->stop();
    m_sensor->setDataRate(idle ? kIdleHz : kActiveHz);
    m_sensor->start();
    m_lastUs = 0;
}

void Parallax::stopSensor()
{
    if (m_sensor && m_sensor->isActive())
        m_sensor->stop();
}

void Parallax::recenter()
{
    m_haveBase = false;
    m_tracking = false;
    m_sx = m_sy = 0;
    if (m_x != 0 || m_y != 0) {
        m_x = m_y = 0;
        Q_EMIT changed();
    }
}

void Parallax::simulate(bool available)
{
    m_simulated = true;
    setAvailable(available);
    recenter();
}

void Parallax::feed(qreal ax, qreal ay, qreal dtMs)
{
    if (!m_available)
        return;
    if (!m_haveBase) {
        m_baseX = ax;
        m_baseY = ay;
        m_haveBase = true;
    }
    const qreal ab = 1 - qExp(-dtMs / kBaseTauMs);
    m_baseX += (ax - m_baseX) * ab;
    m_baseY += (ay - m_baseY) * ab;
    const qreal tx = qBound<qreal>(-1, (ax - m_baseX) / kFullTilt, 1);
    const qreal ty = qBound<qreal>(-1, (ay - m_baseY) / kFullTilt, 1);
    const qreal as = 1 - qExp(-dtMs / kSmoothTauMs);
    m_sx += (tx - m_sx) * as;
    m_sy += (ty - m_sy) * as;
    m_sincePublishMs += dtMs;
    m_nowMs += dtMs;
    const qreal dev = qMax(qAbs(m_sx - m_x), qAbs(m_sy - m_y));
    if (!m_tracking) {
        if (dev >= kDeadBand) {
            m_tracking = true;
            m_settledMs = 0;
        }
    } else if (dev < kPublishStep) {
        m_settledMs += dtMs;
        if (m_settledMs >= kSettleMs)
            m_tracking = false;
    } else {
        m_settledMs = 0;
    }
    if (m_tracking) {
        m_lastMoveMs = m_nowMs;
        if (m_sincePublishMs >= kPublishMinMs && dev >= kPublishStep) {
            m_sincePublishMs = 0;
            m_x = m_sx;
            m_y = m_sy;
            Q_EMIT changed();
        }
    }
    updateRate();
}
