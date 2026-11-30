// SPDX-License-Identifier: GPL-3.0-or-later
#include "battery.h"

#include "hardwarekeys.h"
#include "propwatcher.h"
#include "registry.h"
#include "session.h"
#include "sysbus.h"

#include <QJSEngine>

Battery *Battery::instance()
{
    static Battery *s = new Battery;
    return s;
}

Battery *Battery::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Battery::Battery(QObject *parent)
    : QObject(parent)
    , m_level(0.82)
    , m_charging(false)
    , m_pluggedIn(false)
    , m_timeToEmpty(6 * 3600)
    , m_timeToFull(0)
    , m_present(true)
{
    Registry::instance()->registerObject(QStringLiteral("Battery"), this);
    if (!Session::instance()->mock())
        startReal();
}

void Battery::startReal()
{
    delete m_watcher;
    // Nothing known until UPower answers: a phone without UPower reports no battery.
    m_level = 0;
    m_charging = m_pluggedIn = m_present = false;
    m_timeToEmpty = m_timeToFull = 0;
    m_backend = QStringLiteral("none");
    m_watcher = new PropWatcher(SysBus::connection(SysBus::System, QStringLiteral("battery")),
                                QStringLiteral("org.freedesktop.UPower"),
                                QStringLiteral("/org/freedesktop/UPower/devices/DisplayDevice"),
                                QStringLiteral("org.freedesktop.UPower.Device"), this);
    connect(m_watcher, &PropWatcher::changed, this, &Battery::apply);
    connect(m_watcher, &PropWatcher::availableChanged, this, [this] {
        const QString b = m_watcher->available() ? QStringLiteral("upower") : QStringLiteral("none");
        if (b != m_backend) {
            m_backend = b;
            Q_EMIT backendChanged();
        }
        if (!m_watcher->available() && m_present) {
            m_present = false;
            Q_EMIT presentChanged();
        }
    });
    Q_EMIT backendChanged();
    Q_EMIT levelChanged();
    Q_EMIT chargingChanged();
    Q_EMIT pluggedInChanged();
    Q_EMIT timeToEmptyChanged();
    Q_EMIT timeToFullChanged();
    Q_EMIT presentChanged();
}

void Battery::apply(const QVariantMap &p)
{
    if (m_backend != QLatin1String("upower")) {
        m_backend = QStringLiteral("upower");
        Q_EMIT backendChanged();
    }
    if (p.contains(QStringLiteral("IsPresent"))) {
        const bool v = p.value(QStringLiteral("IsPresent")).toBool();
        if (v != m_present) {
            m_present = v;
            Q_EMIT presentChanged();
        }
    }
    if (p.contains(QStringLiteral("Percentage"))) {
        const qreal v = qBound<qreal>(0, p.value(QStringLiteral("Percentage")).toDouble() / 100.0, 1);
        if (!qFuzzyCompare(1 + v, 1 + m_level)) {
            m_level = v;
            Q_EMIT levelChanged();
        }
    }
    if (p.contains(QStringLiteral("State"))) {
        // UPower: 1 charging, 2 discharging, 3 empty, 4 fully charged, 5/6 pending.
        const uint s = p.value(QStringLiteral("State")).toUInt();
        const bool charging = s == 1;
        const bool plugged = s == 1 || s == 4 || s == 5;
        if (charging != m_charging) {
            m_charging = charging;
            Q_EMIT chargingChanged();
        }
        if (plugged != m_pluggedIn) {
            m_pluggedIn = plugged;
            Q_EMIT pluggedInChanged();
        }
    }
    if (p.contains(QStringLiteral("TimeToEmpty"))) {
        const int v = int(p.value(QStringLiteral("TimeToEmpty")).toLongLong());
        if (v != m_timeToEmpty) {
            m_timeToEmpty = v;
            Q_EMIT timeToEmptyChanged();
        }
    }
    if (p.contains(QStringLiteral("TimeToFull"))) {
        const int v = int(p.value(QStringLiteral("TimeToFull")).toLongLong());
        if (v != m_timeToFull) {
            m_timeToFull = v;
            Q_EMIT timeToFullChanged();
        }
    }
}
