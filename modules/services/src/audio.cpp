// SPDX-License-Identifier: GPL-3.0-or-later
#include "audio.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

Audio *Audio::instance()
{
    static Audio *s = new Audio;
    return s;
}

Audio *Audio::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Audio::Audio(QObject *parent)
    : QObject(parent)
    , m_volume(0.5)
    , m_muted(false)
    , m_silentMode(false)
    , m_outputName(QStringLiteral("Speaker"))
    , m_step(1.0 / 16.0)
{
    Registry::instance()->registerObject(QStringLiteral("Audio"), this);
    connect(HardwareKeys::instance(), &HardwareKeys::volumeUp, this, &Audio::volumeUp);
    connect(HardwareKeys::instance(), &HardwareKeys::volumeDown, this, &Audio::volumeDown);
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}

void Audio::volumeUp()
{
    setProperty("muted", false);
    setProperty("volume", qMin<qreal>(1.0, m_volume + m_step));
}

void Audio::volumeDown()
{
    setProperty("volume", qMax<qreal>(0.0, m_volume - m_step));
}
