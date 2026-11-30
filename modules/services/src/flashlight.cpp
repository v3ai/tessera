// SPDX-License-Identifier: GPL-3.0-or-later
#include "flashlight.h"

#include "registry.h"
#include "session.h"

#include <QCoreApplication>
#include <QJSEngine>

Flashlight *Flashlight::instance()
{
    static Flashlight *s = new Flashlight;
    return s;
}

Flashlight *Flashlight::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Flashlight::Flashlight(QObject *parent)
    : QObject(parent)
    , m_available(true)
    , m_on(false)
    , m_intensity(1.0)
{
    Registry::instance()->registerObject(QStringLiteral("Flashlight"), this);
    if (!Session::instance()->mock()) {
        startReal();
        // Never leave the torch burning behind a quit or crash-restart.
        connect(qApp, &QCoreApplication::aboutToQuit, this, [this] {
            if (m_on && m_dev.valid())
                SysfsLed::writeBrightness(m_dev, 0);
        });
    }
}

void Flashlight::startReal()
{
    if (m_on && m_dev.valid())
        SysfsLed::writeBrightness(m_dev, 0);
    m_dev = SysfsLed::findTorch();
    m_available = m_dev.valid();
    m_backend = m_available ? QStringLiteral("sysfs") : QStringLiteral("none");
    m_on = false;
    Q_EMIT backendChanged();
    Q_EMIT availableChanged();
    Q_EMIT onChanged();
}

void Flashlight::write()
{
    if (!m_dev.valid())
        return;
    const int v = m_on ? qMax(1, qRound(m_intensity * m_dev.max)) : 0;
    SysfsLed::writeBrightness(m_dev, v);
}

void Flashlight::setOn(bool on)
{
    if (on == m_on)
        return;
    if (m_backend == QLatin1String("none") && on)
        return; // no LED: stay off rather than pretend
    m_on = on;
    if (m_backend == QLatin1String("sysfs"))
        write();
    Q_EMIT onChanged();
}

void Flashlight::setIntensity(qreal i)
{
    i = qBound<qreal>(0, i, 1);
    if (qFuzzyCompare(1 + i, 1 + m_intensity))
        return;
    m_intensity = i;
    if (m_backend == QLatin1String("sysfs") && m_on)
        write();
    Q_EMIT intensityChanged();
}
