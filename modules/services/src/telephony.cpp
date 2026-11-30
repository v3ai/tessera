// SPDX-License-Identifier: GPL-3.0-or-later
#include "telephony.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

Telephony *Telephony::instance()
{
    static Telephony *s = new Telephony;
    return s;
}

Telephony *Telephony::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Telephony::Telephony(QObject *parent)
    : QObject(parent)
    , m_available(true)
    , m_simPresent(true)
    , m_simLocked(false)
    , m_operatorName(QStringLiteral("Carrier"))
    , m_signalStrength(0.75)
    , m_technology(QStringLiteral("LTE"))
    , m_roaming(false)
    , m_callState(QStringLiteral("idle"))
    , m_unreadMessages(0)
{
    Registry::instance()->registerObject(QStringLiteral("Telephony"), this);
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}
