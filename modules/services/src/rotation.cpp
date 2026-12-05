// SPDX-License-Identifier: GPL-3.0-or-later
#include "rotation.h"
#include "devicecapabilities.h"

#include "propwatcher.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"
#include "sysbus.h"

#include <QJSEngine>

namespace {
const QString kService = QStringLiteral("net.hadess.SensorProxy");
const QString kPath = QStringLiteral("/net/hadess/SensorProxy");
} // namespace

Rotation *Rotation::instance()
{
    static Rotation *s = new Rotation;
    return s;
}

Rotation *Rotation::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Rotation::Rotation(QObject *parent)
    : QObject(parent)
    , m_available(true)
    , m_orientation(0)
{
    Registry::instance()->registerObject(QStringLiteral("Rotation"), this);
    if (!Session::instance()->mock())
        startReal();
    else
        m_available = DeviceCapabilities::instance()->hasAccelerometer(); // TESSERA_FAKE_CAPS=accelerometer=0
}

int Rotation::degreesFor(const QString &o)
{
    if (o == QLatin1String("normal"))
        return 0;
    if (o == QLatin1String("right-up"))
        return 90;
    if (o == QLatin1String("bottom-up"))
        return 180;
    if (o == QLatin1String("left-up"))
        return 270;
    return -1;
}

void Rotation::startReal()
{
    delete m_sensor;
    m_claimed = false;
    m_backend = QStringLiteral("none");
    m_available = false;
    m_orientation = 0;
    m_sensor = new PropWatcher(SysBus::connection(SysBus::System, QStringLiteral("rotation")), kService, kPath, kService, this);
    connect(m_sensor, &PropWatcher::changed, this, [this] { sync(); });
    connect(m_sensor, &PropWatcher::availableChanged, this, [this] {
        m_claimed = false; // a restarted proxy has forgotten our claim
        sync();
    });
    // The orientation lock and a dark screen release / reclaim the sensor.
    connect(ShellState::instance(), &ShellState::rotationLockedChanged, this, &Rotation::sync, Qt::UniqueConnection);
    connect(ShellState::instance(), &ShellState::screenOnChanged, this, &Rotation::sync, Qt::UniqueConnection);
    Q_EMIT backendChanged();
    Q_EMIT availableChanged();
    Q_EMIT orientationChanged();
}

void Rotation::sync()
{
    const bool has = m_sensor->available() && m_sensor->value(QStringLiteral("HasAccelerometer")).toBool()
                     && DeviceCapabilities::instance()->hasAccelerometer();
    const QString backend = has ? QStringLiteral("sensorproxy") : QStringLiteral("none");
    if (backend != m_backend) {
        m_backend = backend;
        Q_EMIT backendChanged();
    }
    if (has != m_available) {
        m_available = has;
        Q_EMIT availableChanged();
    }
    const bool locked = ShellState::instance()->property("rotationLocked").toBool();
    // A claimed accelerometer streams reports through iio-sensor-proxy (and wakes the
    // sensor hub) many times a second; nothing turns while the screen is off.
    const bool screenOn = ShellState::instance()->property("screenOn").toBool();
    const bool want = has && !locked && screenOn;
    if (want && !m_claimed) {
        m_sensor->call(QStringLiteral("ClaimAccelerometer"));
        m_claimed = true;
    } else if (!want && m_claimed) {
        m_sensor->call(QStringLiteral("ReleaseAccelerometer"));
        m_claimed = false;
    }
    if (!has || locked || !screenOn)
        return;
    const int deg = degreesFor(m_sensor->value(QStringLiteral("AccelerometerOrientation")).toString());
    if (deg < 0)
        return;
    if (deg != m_orientation) {
        m_orientation = deg;
        Q_EMIT orientationChanged();
    }
    if (ShellState::instance()->property("orientation").toInt() != deg)
        ShellState::instance()->setProperty("orientation", deg);
}
