// SPDX-License-Identifier: GPL-3.0-or-later
#include "display.h"
#include "devicecapabilities.h"

#include "hardwarekeys.h"
#include "propwatcher.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"
#include "sysbus.h"
#include "telephony.h"

#include <QFileSystemWatcher>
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
    // External changes (power button menu, other tools): sysfs rarely notifies, so watch and
    // poll slowly, only while the panel is lit (rereadBrightness ignores a dark panel anyway).
    m_pollTimer = new QTimer(this);
    m_pollTimer->setInterval(5000);
    connect(m_pollTimer, &QTimer::timeout, this, &DisplayService::rereadBrightness);

    connect(ShellState::instance(), &ShellState::lowPowerModeChanged, this, [this] {
        if (m_sensor && m_autoBrightness)
            sensorChanged();
    });
    connect(ShellState::instance(), &ShellState::screenOnChanged, this, &DisplayService::activeChanged);
    connect(Telephony::instance(), &Telephony::callStateChanged, this, &DisplayService::updateProximity);
    if (!Session::instance()->mock())
        startReal();
}

bool DisplayService::callLive() const
{
    const QString s = Telephony::instance()->callState();
    return s == u"dialing" || s == u"active" || s == u"held";
}

bool DisplayService::simulateProximity(bool near)
{
    if (m_backend != u"mock" || !DeviceCapabilities::instance()->hasProximity())
        return false;
    const bool changed = !m_proxSensor || near != m_proxNear;
    m_proxSensor = true;
    m_proxNear = near;
    if (changed)
        Q_EMIT proximityChanged();
    updateProximity();
    return true;
}

void DisplayService::holdProximity(bool hold)
{
    if (hold == m_proxHeld)
        return;
    m_proxHeld = hold;
    updateProximity();
}

// Claim the sensor only while a call is live or FaceAuth holds it (it costs power), and blank
// the panel while something is near it during a call.
void DisplayService::updateProximity()
{
    const bool live = callLive();
    if (m_sensor && m_sensor->available()) {
        // The profile or the probe may say there is none even when the proxy lists one.
        const bool has = m_sensor->value(QStringLiteral("HasProximity")).toBool()
                         && DeviceCapabilities::instance()->hasProximity();
        if (has != m_proxSensor) {
            m_proxSensor = has;
            Q_EMIT proximityChanged();
        }
        const bool want = (live || m_proxHeld) && has;
        if (want && !m_proxClaimed) {
            m_sensor->call(QStringLiteral("ClaimProximity"));
            m_proxClaimed = true;
        } else if (!want && m_proxClaimed) {
            m_sensor->call(QStringLiteral("ReleaseProximity"));
            m_proxClaimed = false;
        }
        const bool near = m_sensor->value(QStringLiteral("ProximityNear")).toBool();
        if (near != m_proxNear) {
            m_proxNear = near;
            Q_EMIT proximityChanged();
        }
    }
    const bool blank = live && m_proxSensor && m_proxNear;
    if (blank == m_proxBlanked)
        return;
    const bool wasDark = m_blanked || m_proxBlanked;
    m_proxBlanked = blank;
    applyDark(wasDark);
    Q_EMIT blankedByProximityChanged();
}

void DisplayService::applyDark(bool wasDark)
{
    const bool dark = m_blanked || m_proxBlanked;
    if (dark && !wasDark && m_dev.valid()) {
        // Take the panel dark ourselves; m_brightness stays as the level to restore.
        m_writeTimer->stop();
        m_glideTimer->stop();
        SysfsLed::writeBrightness(m_dev, 0);
    }
    activeChanged();
}

bool DisplayService::active() const
{
    return !m_blanked && !m_proxBlanked && ShellState::instance()->property("screenOn").toBool();
}

void DisplayService::setPanelBlanked(bool blanked)
{
    if (blanked == m_blanked)
        return;
    const bool wasDark = m_blanked || m_proxBlanked;
    m_blanked = blanked;
    applyDark(wasDark);
}

void DisplayService::activeChanged()
{
    const bool now = active();
    if (now == m_wasActive)
        return;
    m_wasActive = now;
    if (!now) {
        m_writeTimer->stop();
        m_glideTimer->stop();
        m_pollTimer->stop();
        updateClaim();   // no light reports while dark
        return;
    }
    if (m_watcher)
        m_pollTimer->start();
    // Wake: put our own level back, then look at the light again (it may have changed in the pocket).
    if (m_dev.valid())
        SysfsLed::writeBrightness(m_dev, qMax(1, qRound(m_brightness * m_dev.max)));
    m_sensorTarget = -1;
    if (m_sensor && m_autoBrightness)
        sensorChanged();
}

qreal DisplayService::brightnessForLux(qreal lux)
{
    const qreal t = qLn(1 + qMax<qreal>(0, lux)) / qLn(1 + 3000.0);
    return qBound<qreal>(0.08, 0.08 + 0.92 * t, 1.0);
}

void DisplayService::rereadBrightness()
{
    // Ignore while we are writing or gliding ourselves, or while the panel is off (it reads 0 then).
    if (!m_dev.valid() || !active() || m_writeTimer->isActive() || m_glideTimer->isActive())
        return;
    const int raw = SysfsLed::readBrightness(m_dev);
    if (raw < 0)
        return;
    const qreal b = qBound<qreal>(0, qreal(raw) / m_dev.max, 1);
    // Within one raw step of what we last wrote is our own echo.
    if (qAbs(b - m_brightness) * m_dev.max < 1.5)
        return;
    m_brightness = m_target = b;
    Q_EMIT brightnessChanged();
}

void DisplayService::startReal()
{
    m_glideTimer->stop();
    m_pollTimer->stop();
    delete m_watcher;
    m_watcher = nullptr;
    m_manual = false;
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
    if (m_dev.valid()) {
        m_target = m_brightness;
        m_watcher = new QFileSystemWatcher({m_dev.dir + QStringLiteral("/brightness")}, this);
        connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &f) {
            if (m_watcher && !m_watcher->files().contains(f))
                m_watcher->addPath(f);
            rereadBrightness();
        });
        if (active())
            m_pollTimer->start();
    }
    m_lightSensor = false;
    m_lux = 0;
    m_sensor = new PropWatcher(SysBus::connection(SysBus::System, QStringLiteral("display")), kSensorService,
                               kSensorPath, kSensorService, this);
    connect(m_sensor, &PropWatcher::changed, this, [this] {
        sensorChanged();
        updateProximity();
    });
    connect(m_sensor, &PropWatcher::availableChanged, this, [this] {
        m_claimed = false; // a restarted proxy has forgotten our claims
        m_proxClaimed = false;
        sensorChanged();
        updateProximity();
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
        if (m_backend == QLatin1String("sysfs") && active())
            m_writeTimer->start();
    }
    Q_UNUSED(fromUser)
}

void DisplayService::setBrightness(qreal b)
{
    // The user takes the wheel: the sensor curve resumes on the next big light change.
    m_target = qBound<qreal>(0, b, 1);
    m_glideTimer->stop();
    // The manual level sticks until the light changes substantially.
    m_manual = m_autoBrightness;
    m_manualLux = m_lux;
    apply(b, true);
}

void DisplayService::setAutoBrightness(bool a)
{
    if (a == m_autoBrightness)
        return;
    // No ambient light sensor on this phone: brightness stays manual, whoever asks.
    if (a && !DeviceCapabilities::instance()->hasAmbientLight())
        return;
    m_autoBrightness = a;
    m_manual = false;
    m_sensorTarget = -1;
    Q_EMIT autoBrightnessChanged();
    updateClaim();
    if (a && m_lightSensor)
        sensorChanged();
}

void DisplayService::updateClaim()
{
    if (!m_sensor || !m_sensor->available())
        return;
    // The light sensor reports many times a second while claimed: only while the panel is lit.
    const bool want = m_autoBrightness && m_lightSensor && active();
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
    const bool has = m_sensor->available() && m_sensor->value(QStringLiteral("HasAmbientLight")).toBool()
                     && DeviceCapabilities::instance()->hasAmbientLight();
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
    if (m_autoBrightness && m_lightSensor && m_claimed && active()) {
        const bool lux = m_sensor->value(QStringLiteral("LightLevelUnit")).toString() != QLatin1String("vendor");
        qreal target = lux ? brightnessForLux(level) : qBound<qreal>(0.08, level / 100.0, 1.0);
        // Low Power Mode: the automatic curve runs 20 % dimmer.
        if (ShellState::instance()->property("lowPowerMode").toBool())
            target *= 0.8;
        if (m_manual) {
            // Resume the sensor curve only after a >30 % ambient light change.
            if (qAbs(level - m_manualLux) <= 0.3 * qMax<qreal>(m_manualLux, 10.0))
                return;
            m_manual = false;
            m_sensorTarget = -1;
        }
        // Hysteresis against the last sensor target (not the current, possibly user-set, level).
        if (m_sensorTarget < 0 || qAbs(target - m_sensorTarget) > 0.04) {
            m_sensorTarget = target;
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
