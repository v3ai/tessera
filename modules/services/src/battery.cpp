// SPDX-License-Identifier: GPL-3.0-or-later
#include "battery.h"

#include "hardwarekeys.h"
#include "registry.h"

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
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}
