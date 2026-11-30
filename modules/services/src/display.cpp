// SPDX-License-Identifier: GPL-3.0-or-later
#include "display.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

Display *Display::instance()
{
    static Display *s = new Display;
    return s;
}

Display *Display::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Display::Display(QObject *parent)
    : QObject(parent)
    , m_brightness(0.6)
    , m_autoBrightness(false)
    , m_nightShift(false)
    , m_available(true)
{
    Registry::instance()->registerObject(QStringLiteral("Display"), this);
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}
