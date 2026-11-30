// SPDX-License-Identifier: GPL-3.0-or-later
#include "display.h"

#include "hardwarekeys.h"
#include "propwatcher.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"
#include "sysbus.h"

#include <QJSEngine>
#include <QTimer>
#include <QtMath>

namespace {
const QString kSensorService = QStringLiteral("net.hadess.SensorProxy");
const QString kSensorPath = QStringLiteral("/net/hadess/SensorProxy");
} // namespace

DisplayService *DisplayService::instance()
{
    static DisplayService *s = new DisplayService;
    return s;
}

DisplayService *DisplayService::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

DisplayService::DisplayService(QObject *parent)
    : QObject(parent)
    , m_brightness(0.6)
    , m_autoBrightness(false)
    , m_nightShift(false)
    , m_available(true)
{
    Registry::instance()->registerObject(QStringLiteral("Display"), this);
    // Slider drags change brightness every frame; write the sysfs value at most every 30 ms.
    m_writeTimer = new QTimer(this);
    m_writeTimer->setSingleShot(true);
    m_writeTimer->setInterval(30);
    connect(m_writeTimer, &QTimer::timeout, this, [this] {
        if (m_dev.valid())
            SysfsLed::writeBrightness(m_dev, qMax(1, qRound(m_brightness * m_dev.max)));
    });
    m_glideTimer = new QTimer(this);
    m_glideTimer->setInterval(40);
    connect(m_glideTimer, &QTimer::timeout, this, &DisplayService::glide);

    connect(ShellState::instance(), &ShellState::lowPowerModeChanged, this, [this] {
        if (m_sensor && m_autoBrightness)
            sensorChanged();
    });
    if (!Session::instance()->mock())
        startReal();
}

qreal DisplayService::brightnessForLux(qreal lux)
{
    const qreal t = qLn(1 + qMax<qreal>(0, lux)) / qLn(1 + 3000.0);
    return qBound<qreal>(0.08, 0.08 + 0.92 * t, 1.0);
}

void DisplayService::startReal()
{
    m_glideTimer->stop();
    delete m_sensor;
    m_sensor = nullptr;
    m_claimed = false;
    m_dev = SysfsLed::findBacklight();
    m_backend = m_dev.valid() ? QStringLiteral("sysfs") : QStringLiteral("none");
    m_available = m_dev.valid();
    if (m_dev.valid()) {
        const int raw = SysfsLed::readBrightness(m_dev);
        m_brightness = raw >= 0 ? qBound<qreal>(0, qreal(raw) / m_dev.max, 1) : 0.6;
    }
    m_lightSensor = false;
    m_lux = 0;
    m_sensor = new PropWatcher(SysBus::connection(SysBus::System, QStringLiteral("display")), kSensorService,
                               kSensorPath, kSensorService, this);
    connect(m_sensor, &PropWatcher::changed, this, [this] { sensorChanged(); });
    connect(m_sensor, &PropWatcher::availableChanged, this, [this] {
        m_claimed = false; // a restarted proxy has forgotten our claim
        sensorChanged();
    });
    Q_EMIT backendChanged();
    Q_EMIT availableChanged();
    Q_EMIT brightnessChanged();
    Q_EMIT lightSensorChanged();
    Q_EMIT ambientLuxChanged();
}

void DisplayService::apply(qreal b, bool fromUser)
{
    b = qBound<qreal>(0, b, 1);
    if (!qFuzzyCompare(1 + b, 1 + m_brightness)) {
        m_brightness = b;
        Q_EMIT brightnessChanged();
        if (m_backend == QLatin1String("sysfs"))
            m_writeTimer->start();
    }
    Q_UNUSED(fromUser)
}

void DisplayService::setBrightness(qreal b)
{
    // The user takes the wheel: the sensor curve resumes on the next big light change.
    m_target = qBound<qreal>(0, b, 1);
    m_glideTimer->stop();
    apply(b, true);
}

void DisplayService::setAutoBrightness(bool a)
{
    if (a == m_autoBrightness)
        return;
    m_autoBrightness = a;
    Q_EMIT autoBrightnessChanged();
    updateClaim();
    if (a && m_lightSensor)
        sensorChanged();
}

void DisplayService::updateClaim()
{
    if (!m_sensor || !m_sensor->available())
        return;
    const bool want = m_autoBrightness && m_lightSensor;
    if (want && !m_claimed) {
        m_sensor->call(QStringLiteral("ClaimLight"));
        m_claimed = true;
    } else if (!want && m_claimed) {
        m_sensor->call(QStringLiteral("ReleaseLight"));
        m_claimed = false;
    }
}

void DisplayService::sensorChanged()
{
    const bool has = m_sensor->available() && m_sensor->value(QStringLiteral("HasAmbientLight")).toBool();
    if (has != m_lightSensor) {
        m_lightSensor = has;
        Q_EMIT lightSensorChanged();
    }
    updateClaim();
    const qreal level = m_sensor->value(QStringLiteral("LightLevel")).toDouble();
    if (!qFuzzyCompare(1 + level, 1 + m_lux)) {
        m_lux = level;
        Q_EMIT ambientLuxChanged();
    }
    if (m_autoBrightness && m_lightSensor && m_claimed) {
        const bool lux = m_sensor->value(QStringLiteral("LightLevelUnit")).toString() != QLatin1String("vendor");
        qreal target = lux ? brightnessForLux(level) : qBound<qreal>(0.08, level / 100.0, 1.0);
        // Low Power Mode: the automatic curve runs 20 % dimmer.
        if (ShellState::instance()->property("lowPowerMode").toBool())
            target *= 0.8;
        // Hysteresis: ignore flicker below 4 %.
        if (qAbs(target - m_target) > 0.04 || !m_glideTimer->isActive()) {
            if (qAbs(target - m_brightness) > 0.02) {
                m_target = target;
                m_glideTimer->start();
            }
        }
    }
}

void DisplayService::glide()
{
    const qreal d = m_target - m_brightness;
    if (qAbs(d) < 0.01) {
        apply(m_target, false);
        m_glideTimer->stop();
        return;
    }
    apply(m_brightness + d * 0.15, false);
}
