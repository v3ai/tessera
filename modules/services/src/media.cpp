// SPDX-License-Identifier: GPL-3.0-or-later
#include "media.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

Media *Media::instance()
{
    static Media *s = new Media;
    return s;
}

Media *Media::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Media::Media(QObject *parent)
    : QObject(parent)
    , m_hasPlayer(true)
    , m_playing(false)
    , m_title(QStringLiteral("Morning Drive"))
    , m_artist(QStringLiteral("The Placeholders"))
    , m_album(QStringLiteral("Mock Sessions"))
    , m_artUrl(QString())
    , m_playerName(QStringLiteral("Music"))
    , m_position(42.0)
    , m_length(215.0)
    , m_canGoNext(true)
    , m_canGoPrevious(true)
{
    Registry::instance()->registerObject(QStringLiteral("Media"), this);
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}

void Media::playPause()
{
    setProperty("playing", !m_playing); // TODO(services): MPRIS PlayPause
}

void Media::next()
{
    // TODO(services): MPRIS Next
}

void Media::previous()
{
    // TODO(services): MPRIS Previous
}
