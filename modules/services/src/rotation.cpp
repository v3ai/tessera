// SPDX-License-Identifier: GPL-3.0-or-later
#include "rotation.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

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
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}
