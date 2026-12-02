// SPDX-License-Identifier: GPL-3.0-or-later
#include "media.h"

#include "dbussignal.h"
#include "propwatcher.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"
#include "sysbus.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusVariant>
#include <QDateTime>
#include <QJSEngine>
#include <QTimer>

#include <cmath>

namespace {
const QString kPrefix = QStringLiteral("org.mpris.MediaPlayer2.");
const QString kPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString kIRoot = QStringLiteral("org.mpris.MediaPlayer2");
const QString kIPlayer = QStringLiteral("org.mpris.MediaPlayer2.Player");
} // namespace

struct Media::Player {
    PropWatcher *player = nullptr;
    PropWatcher *root = nullptr;
    qint64 lastPlaying = 0; // order in which players started playing
};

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
    // Local clock between D-Bus polls. The position is shown in whole seconds, so it ticks
    // once a second, exactly when the next whole second of the track begins (every change
    // re-renders the shell, also where the position is not on screen). It re-syncs with the
    // player every 5 s, on Seeked and on wake, and stands still while the screen is off.
    m_positionTimer = new QTimer(this);
    m_positionTimer->setSingleShot(true);
    m_positionTimer->setTimerType(Qt::PreciseTimer);
    connect(m_positionTimer, &QTimer::timeout, this, &Media::tickPosition);
    connect(ShellState::instance(), &ShellState::screenOnChanged, this, [this] {
        const bool wasTicking = m_positionTimer->isActive();
        updateTicker();
        if (!wasTicking && m_positionTimer->isActive())
            pollPosition();   // the player went on while we did not count
    });
    if (!Session::instance()->mock())
        startReal();
}

template<class T>
void Media::setIf(T &member, const T &v, void (Media::*sig)())
{
    if (member == v)
        return;
    member = v;
    Q_EMIT(this->*sig)();
}

// ---- controls ------------------------------------------------------------------

void Media::playPause()
{
    if (m_backend == QLatin1String("mock")) {
        setProperty("playing", !m_playing);
        return;
    }
    if (auto *p = m_players.value(m_active))
        p->player->call(QStringLiteral("PlayPause"));
}

void Media::next()
{
    if (auto *p = m_players.value(m_active))
        p->player->call(QStringLiteral("Next"));
}

void Media::previous()
{
    if (auto *p = m_players.value(m_active))
        p->player->call(QStringLiteral("Previous"));
}

void Media::seek(qreal seconds)
{
    if (m_backend == QLatin1String("mock")) {
        setIf(m_position, qBound<qreal>(0, seconds, m_length), &Media::positionChanged);
        return;
    }
    auto *p = m_players.value(m_active);
    if (!p || m_trackId.isEmpty())
        return;
    p->player->call(QStringLiteral("SetPosition"),
                    {QVariant::fromValue(QDBusObjectPath(m_trackId)), qint64(qMax<qreal>(0, seconds) * 1e6)});
    setIf(m_position, qMax<qreal>(0, seconds), &Media::positionChanged);
}

// ---- MPRIS ---------------------------------------------------------------------

void Media::startReal()
{
    m_positionTimer->stop();
    for (Player *p : std::as_const(m_players)) {
        delete p->player;
        delete p->root;
        delete p;
    }
    m_players.clear();
    m_active.clear();
    m_trackId.clear();
    m_backend = QStringLiteral("mpris");
    m_hasPlayer = m_playing = m_canGoNext = m_canGoPrevious = false;
    m_title = m_artist = m_album = m_artUrl = m_playerName = QString();
    m_position = m_length = 0;
    Q_EMIT backendChanged();
    Q_EMIT hasPlayerChanged();
    Q_EMIT playingChanged();
    Q_EMIT titleChanged();
    Q_EMIT artistChanged();
    Q_EMIT albumChanged();
    Q_EMIT artUrlChanged();
    Q_EMIT playerNameChanged();
    Q_EMIT positionChanged();
    Q_EMIT lengthChanged();
    Q_EMIT canGoNextChanged();
    Q_EMIT canGoPreviousChanged();

    QDBusConnection bus = SysBus::connection(SysBus::Session, QStringLiteral("media"));
    if (!bus.isConnected() || !bus.interface())
        return;
    // startReal() may run again (tests, bus restart): QtDBus refuses a second identical
    // connection, so drop the previous one first.
    const QString dbus = QStringLiteral("org.freedesktop.DBus");
    const QString dbusPath = QStringLiteral("/org/freedesktop/DBus");
    bus.disconnect(QString(), kPath, kIPlayer, QStringLiteral("Seeked"), this, SLOT(onSeeked()));
    bus.disconnect(dbus, dbusPath, dbus, QStringLiteral("NameOwnerChanged"), this, SLOT(onNameOwner(QDBusMessage)));
    DBusSignal::connect(bus, QString(), kPath, kIPlayer, QStringLiteral("Seeked"), this, SLOT(onSeeked()));
    DBusSignal::connect(bus, dbus, dbusPath, dbus, QStringLiteral("NameOwnerChanged"), this,
                        SLOT(onNameOwner(QDBusMessage)));
    auto *w = new QDBusPendingCallWatcher(bus.interface()->asyncCall(QStringLiteral("ListNames")), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QStringList> r = *w;
        if (r.isError())
            return;
        for (const QString &n : r.value())
            if (n.startsWith(kPrefix) && !m_players.contains(n))
                addPlayer(n);
    });
}

void Media::onNameOwner(const QDBusMessage &msg)
{
    const QString name = msg.arguments().value(0).toString();
    const QString newOwner = msg.arguments().value(2).toString();
    if (!name.startsWith(kPrefix))
        return;
    if (newOwner.isEmpty())
        removePlayer(name);
    else if (!m_players.contains(name))
        addPlayer(name);
}

void Media::addPlayer(const QString &name)
{
    QDBusConnection bus = SysBus::connection(SysBus::Session, QStringLiteral("media"));
    auto *p = new Player;
    p->player = new PropWatcher(bus, name, kPath, kIPlayer, this);
    p->root = new PropWatcher(bus, name, kPath, kIRoot, this);
    m_players.insert(name, p);
    connect(p->player, &PropWatcher::changed, this, [this, name](const QVariantMap &c) {
        Player *p = m_players.value(name);
        if (!p)
            return;
        if (c.contains(QStringLiteral("PlaybackStatus")) && c.value(QStringLiteral("PlaybackStatus")).toString() == QLatin1String("Playing"))
            p->lastPlaying = QDateTime::currentMSecsSinceEpoch();
        playerChanged(name);
    });
    connect(p->player, &PropWatcher::availableChanged, this, [this, name] { playerChanged(name); });
    connect(p->root, &PropWatcher::changed, this, [this, name] { playerChanged(name); });
}

void Media::removePlayer(const QString &name)
{
    Player *p = m_players.take(name);
    if (!p)
        return;
    p->player->deleteLater();
    p->root->deleteLater();
    delete p;
    pickActive();
    showActive();
}

void Media::playerChanged(const QString &name)
{
    Q_UNUSED(name)
    pickActive();
    showActive();
}

void Media::pickActive()
{
    // The player that started playing last wins; otherwise keep the current
    // one, otherwise the first by name.
    QString best;
    qint64 bestT = 0;
    for (auto it = m_players.cbegin(); it != m_players.cend(); ++it) {
        const Player *p = it.value();
        if (!p->player->available())
            continue;
        if (p->player->value(QStringLiteral("PlaybackStatus")).toString() == QLatin1String("Playing")
            && (best.isEmpty() || p->lastPlaying > bestT)) {
            best = it.key();
            bestT = p->lastPlaying;
        }
    }
    if (best.isEmpty() && m_players.contains(m_active) && m_players.value(m_active)->player->available())
        best = m_active;
    if (best.isEmpty()) {
        QStringList names;
        for (auto it = m_players.cbegin(); it != m_players.cend(); ++it)
            if (it.value()->player->available())
                names << it.key();
        names.sort();
        if (!names.isEmpty())
            best = names.first();
    }
    m_active = best;
}

void Media::showActive()
{
    const Player *p = m_players.value(m_active);
    const bool has = p != nullptr;
    setIf(m_hasPlayer, has, &Media::hasPlayerChanged);
    if (!has) {
        m_positionTimer->stop();
        setIf(m_playing, false, &Media::playingChanged);
        setIf(m_title, QString(), &Media::titleChanged);
        setIf(m_artist, QString(), &Media::artistChanged);
        setIf(m_album, QString(), &Media::albumChanged);
        setIf(m_artUrl, QString(), &Media::artUrlChanged);
        setIf(m_playerName, QString(), &Media::playerNameChanged);
        setIf(m_canGoNext, false, &Media::canGoNextChanged);
        setIf(m_canGoPrevious, false, &Media::canGoPreviousChanged);
        setIf(m_position, qreal(0), &Media::positionChanged);
        setIf(m_length, qreal(0), &Media::lengthChanged);
        m_trackId.clear();
        return;
    }
    const QVariantMap md = p->player->value(QStringLiteral("Metadata")).toMap();
    const QVariantList artists = md.value(QStringLiteral("xesam:artist")).toList();
    QStringList names;
    for (const QVariant &a : artists)
        names << a.toString();
    const QString identity = p->root->value(QStringLiteral("Identity")).toString();

    setIf(m_playing, p->player->value(QStringLiteral("PlaybackStatus")).toString() == QLatin1String("Playing"), &Media::playingChanged);
    setIf(m_title, md.value(QStringLiteral("xesam:title")).toString(), &Media::titleChanged);
    setIf(m_artist, names.join(QStringLiteral(", ")), &Media::artistChanged);
    setIf(m_album, md.value(QStringLiteral("xesam:album")).toString(), &Media::albumChanged);
    setIf(m_artUrl, md.value(QStringLiteral("mpris:artUrl")).toString(), &Media::artUrlChanged);
    setIf(m_playerName, identity.isEmpty() ? m_active.mid(kPrefix.size()) : identity, &Media::playerNameChanged);
    setIf(m_canGoNext, p->player->value(QStringLiteral("CanGoNext")).toBool(), &Media::canGoNextChanged);
    setIf(m_canGoPrevious, p->player->value(QStringLiteral("CanGoPrevious")).toBool(), &Media::canGoPreviousChanged);
    setIf(m_length, md.value(QStringLiteral("mpris:length")).toLongLong() / 1e6, &Media::lengthChanged);
    const QVariant tid = md.value(QStringLiteral("mpris:trackid"));
    m_trackId = tid.canConvert<QDBusObjectPath>() ? tid.value<QDBusObjectPath>().path() : tid.toString();
    if (p->player->properties().contains(QStringLiteral("Position")))
        setIf(m_position, p->player->value(QStringLiteral("Position")).toLongLong() / 1e6, &Media::positionChanged);
    pollPosition();
    updateTicker();
}

void Media::updateTicker()
{
    if (m_backend != QLatin1String("mpris") || !m_playing || !m_hasPlayer
        || !ShellState::instance()->property("screenOn").toBool()) {
        m_positionTimer->stop();
        return;
    }
    if (!m_positionTimer->isActive())
        m_clock.restart();
    scheduleTick();
}

void Media::scheduleTick()
{
    // Just past the next whole second of the track (5 ms late rather than a hair early).
    const qreal frac = m_position - std::floor(m_position);
    const int ms = int(std::ceil((1.0 - frac) * 1000.0)) + 5;
    m_positionTimer->start(qBound(20, ms, 1005));
}

void Media::tickPosition()
{
    const qreal dt = m_clock.restart() / 1000.0;
    if (!m_playing)
        return;
    setIf(m_position, m_length > 0 ? qMin(m_length, m_position + dt) : m_position + dt, &Media::positionChanged);
    if (++m_ticks % 5 == 0)
        pollPosition();
    scheduleTick();
}

void Media::onSeeked()
{
    pollPosition();
}

void Media::pollPosition()
{
    const Player *p = m_players.value(m_active);
    if (!p)
        return;
    const QString name = m_active;
    QDBusMessage m = QDBusMessage::createMethodCall(name, kPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("Get"));
    m << kIPlayer << QStringLiteral("Position");
    auto *w = new QDBusPendingCallWatcher(
        SysBus::connection(SysBus::Session, QStringLiteral("media")).asyncCall(m, 2000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, name](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QDBusVariant> r = *w;
        if (r.isError() || name != m_active)
            return;
        m_clock.restart();
        setIf(m_position, r.value().variant().toLongLong() / 1e6, &Media::positionChanged);
        if (m_positionTimer->isActive())
            scheduleTick();   // realign with the player's own second boundaries
    });
}
