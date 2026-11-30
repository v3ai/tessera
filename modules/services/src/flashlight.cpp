// SPDX-License-Identifier: GPL-3.0-or-later
#include "flashlight.h"

#include "hardwarekeys.h"
#include "registry.h"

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
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}
