// SPDX-License-Identifier: GPL-3.0-or-later
#include "mpris.h"

#include "musicplayer.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QRegularExpression>

const QString MprisService::kService = QStringLiteral("org.mpris.MediaPlayer2.tessera.music");
const QString MprisService::kPath = QStringLiteral("/org/mpris/MediaPlayer2");

namespace {
const QString kPlayerIface = QStringLiteral("org.mpris.MediaPlayer2.Player");
const QString kNoTrack = QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack");
}

QStringList MprisRootAdaptor::supportedMimeTypes() const
{
    return {QStringLiteral("audio/mpeg"), QStringLiteral("audio/flac"), QStringLiteral("audio/ogg"),
            QStringLiteral("audio/mp4"), QStringLiteral("audio/x-wav")};
}

// ------------------------------------------------------------------ service

MprisService::MprisService(MusicPlayer *player)
    : QObject(player)
    , m_player(player)
{
}

bool MprisService::start()
{
    if (m_registered)
        return true;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return false;
    new MprisRootAdaptor(this);
    m_adaptor = new MprisPlayerAdaptor(this);
    if (!bus.registerService(kService) || !bus.registerObject(kPath, this))
        return false;
    m_registered = true;

    MusicPlayer *p = m_player;
    connect(p, &MusicPlayer::playingChanged, this, [this] { notify({QStringLiteral("PlaybackStatus"), QStringLiteral("CanPause"), QStringLiteral("CanPlay")}); });
    connect(p, &MusicPlayer::currentChanged, this, [this] {
        notify({QStringLiteral("Metadata"), QStringLiteral("PlaybackStatus"), QStringLiteral("CanGoNext"), QStringLiteral("CanGoPrevious"),
                QStringLiteral("CanPlay"), QStringLiteral("CanPause"), QStringLiteral("CanSeek")});
    });
    connect(p, &MusicPlayer::durationChanged, this, [this] { notify({QStringLiteral("Metadata")}); });
    connect(p, &MusicPlayer::queueChanged, this, [this] { notify({QStringLiteral("CanGoNext"), QStringLiteral("CanGoPrevious")}); });
    connect(p, &MusicPlayer::volumeChanged, this, [this] { notify({QStringLiteral("Volume")}); });
    connect(p, &MusicPlayer::shuffleChanged, this, [this] { notify({QStringLiteral("Shuffle")}); });
    connect(p, &MusicPlayer::repeatChanged, this, [this] { notify({QStringLiteral("LoopStatus")}); });
    connect(p, &MusicPlayer::seeked, this, &MprisService::seeked);
    return true;
}

QVariantMap MprisService::metadataFor(const QVariantMap &t, qint64 lengthMs)
{
    QVariantMap m;
    if (t.isEmpty()) {
        m[QStringLiteral("mpris:trackid")] = QVariant::fromValue(QDBusObjectPath(kNoTrack));
        return m;
    }
    QString id = t.value(QStringLiteral("id")).toString();
    id.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_]")), QStringLiteral("_"));
    m[QStringLiteral("mpris:trackid")] = QVariant::fromValue(QDBusObjectPath(QStringLiteral("/org/tessera/Music/track/") + id));
    m[QStringLiteral("mpris:length")] = qlonglong(lengthMs) * 1000;
    const QString art = t.value(QStringLiteral("art")).toString();
    if (!art.isEmpty())
        m[QStringLiteral("mpris:artUrl")] = art;
    m[QStringLiteral("xesam:title")] = t.value(QStringLiteral("title")).toString();
    m[QStringLiteral("xesam:artist")] = QStringList{t.value(QStringLiteral("artist")).toString()};
    m[QStringLiteral("xesam:album")] = t.value(QStringLiteral("album")).toString();
    m[QStringLiteral("xesam:albumArtist")] = QStringList{t.value(QStringLiteral("albumArtist")).toString()};
    if (t.value(QStringLiteral("track")).toInt() > 0)
        m[QStringLiteral("xesam:trackNumber")] = t.value(QStringLiteral("track")).toInt();
    const QString url = t.value(QStringLiteral("url")).toString();
    if (!url.isEmpty())
        m[QStringLiteral("xesam:url")] = url;
    return m;
}

QString MprisService::statusFor(bool active, bool playing)
{
    return !active ? QStringLiteral("Stopped") : playing ? QStringLiteral("Playing") : QStringLiteral("Paused");
}

QString MprisService::loopFor(int repeat)
{
    return repeat == MusicPlayer::RepeatOne ? QStringLiteral("Track") : repeat == MusicPlayer::RepeatAll ? QStringLiteral("Playlist") : QStringLiteral("None");
}

int MprisService::repeatFor(const QString &loop)
{
    return loop == QLatin1String("Track") ? MusicPlayer::RepeatOne : loop == QLatin1String("Playlist") ? MusicPlayer::RepeatAll : MusicPlayer::RepeatOff;
}

void MprisService::notify(const QStringList &names)
{
    if (!m_registered || !m_adaptor)
        return;
    QVariantMap changed;
    for (const QString &n : names) {
        const QVariant v = m_adaptor->property(n.toLatin1().constData());
        if (v.isValid())
            changed.insert(n, v);
    }
    QDBusMessage sig = QDBusMessage::createSignal(kPath, QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"));
    sig << kPlayerIface << changed << QStringList();
    QDBusConnection::sessionBus().send(sig);
}

void MprisService::seeked(qint64 ms)
{
    if (!m_registered)
        return;
    QDBusMessage sig = QDBusMessage::createSignal(kPath, kPlayerIface, QStringLiteral("Seeked"));
    sig << qlonglong(ms) * 1000;
    QDBusConnection::sessionBus().send(sig);
}

// ------------------------------------------------------------------ Player adaptor

MprisPlayerAdaptor::MprisPlayerAdaptor(MprisService *svc)
    : QDBusAbstractAdaptor(svc)
    , m_svc(svc)
    , m_player(svc->player())
{
}

QString MprisPlayerAdaptor::playbackStatus() const { return MprisService::statusFor(m_player->active(), m_player->playing()); }
QString MprisPlayerAdaptor::loopStatus() const { return MprisService::loopFor(m_player->repeat()); }
void MprisPlayerAdaptor::setLoopStatus(const QString &s) { m_player->setRepeat(MprisService::repeatFor(s)); }
bool MprisPlayerAdaptor::shuffle() const { return m_player->shuffle(); }
void MprisPlayerAdaptor::setShuffle(bool on) { m_player->setShuffle(on); }
QVariantMap MprisPlayerAdaptor::metadata() const { return MprisService::metadataFor(m_player->current(), m_player->duration()); }
double MprisPlayerAdaptor::volume() const { return m_player->volume(); }
void MprisPlayerAdaptor::setVolume(double v) { m_player->setVolume(v); }
qlonglong MprisPlayerAdaptor::position() const { return qlonglong(m_player->position()) * 1000; }
bool MprisPlayerAdaptor::canGoNext() const { return m_player->hasNext(); }
bool MprisPlayerAdaptor::canGoPrevious() const { return m_player->hasPrevious(); }
bool MprisPlayerAdaptor::canPlay() const { return m_player->active(); }
bool MprisPlayerAdaptor::canPause() const { return m_player->active(); }
bool MprisPlayerAdaptor::canSeek() const { return m_player->active(); }

void MprisPlayerAdaptor::Next() { m_player->next(); }
void MprisPlayerAdaptor::Previous() { m_player->previous(); }
void MprisPlayerAdaptor::Pause() { m_player->pause(); }
void MprisPlayerAdaptor::PlayPause() { m_player->toggle(); }
void MprisPlayerAdaptor::Stop() { m_player->pause(); m_player->seek(0); }
void MprisPlayerAdaptor::Play() { m_player->play(); }
void MprisPlayerAdaptor::Seek(qlonglong offsetUs) { m_player->seek(m_player->position() + offsetUs / 1000); }
void MprisPlayerAdaptor::SetPosition(const QDBusObjectPath &trackId, qlonglong positionUs)
{
    const QVariantMap md = metadata();
    if (md.value(QStringLiteral("mpris:trackid")).value<QDBusObjectPath>() == trackId)
        m_player->seek(positionUs / 1000);
}
