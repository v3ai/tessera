// SPDX-License-Identifier: GPL-3.0-or-later
#include "musicplayer.h"

#include "mpris.h"

#include <QAudioOutput>
#include <QMediaPlayer>
#include <QSettings>
#include <QUrl>
#include <algorithm>

namespace {
constexpr int kTickMs = 250;
}

MusicPlayer::MusicPlayer(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    m_tick.setInterval(kTickMs);
    connect(&m_tick, &QTimer::timeout, this, [this] { advance(kTickMs); });
    if (!m_mock) {
        QSettings st(QStringLiteral("tessera"), QStringLiteral("music"));
        m_volume = std::clamp(st.value(QStringLiteral("volume"), m_volume).toDouble(), 0.0, 1.0);
        startMpris();
    }
}

MusicPlayer::~MusicPlayer() = default;

void MusicPlayer::setMock(bool on)
{
    if (m_mock == on)
        return;
    stop();
    m_mock = on;
    Q_EMIT mockChanged();
}

void MusicPlayer::startMpris()
{
    if (m_mpris)
        return;
    m_mpris = new MprisService(this);
    m_mpris->start();
}

QVariantMap MusicPlayer::current() const
{
    return m_current >= 0 && m_current < m_queue.size() ? m_queue.at(m_current).toMap() : QVariantMap();
}

QVariantList MusicPlayer::upNext() const
{
    QVariantList out;
    for (int i = m_cursor + 1; m_cursor >= 0 && i < m_order.size(); ++i)
        out << m_queue.at(m_order.at(i));
    return out;
}

bool MusicPlayer::hasNext() const
{
    return m_cursor >= 0 && (m_cursor + 1 < m_order.size() || m_repeat == RepeatAll);
}

bool MusicPlayer::hasPrevious() const
{
    return m_cursor >= 0;
}

// ------------------------------------------------------------------ queue

void MusicPlayer::seedRandom(quint32 seed)
{
    m_rng = seed ? seed : 1;
}

void MusicPlayer::rebuildOrder()
{
    m_order.resize(m_queue.size());
    for (int i = 0; i < m_order.size(); ++i)
        m_order[i] = i;
    if (m_shuffle) {
        // Fisher-Yates over everything except the current track, which stays first.
        QVector<int> rest;
        for (int i : std::as_const(m_order))
            if (i != m_current)
                rest << i;
        for (int i = rest.size() - 1; i > 0; --i) {
            m_rng ^= m_rng << 13;
            m_rng ^= m_rng >> 17;
            m_rng ^= m_rng << 5;
            std::swap(rest[i], rest[m_rng % quint32(i + 1)]);
        }
        m_order.clear();
        if (m_current >= 0)
            m_order << m_current;
        m_order += rest;
        m_cursor = m_current >= 0 ? 0 : -1;
    } else {
        m_cursor = m_current;
    }
}

void MusicPlayer::playTracks(const QVariantList &tracks, int startIndex)
{
    if (tracks.isEmpty())
        return;
    m_queue = tracks;
    m_current = std::clamp(startIndex, 0, int(tracks.size()) - 1);
    m_failures = 0;
    rebuildOrder();
    Q_EMIT queueChanged();
    loadCurrent(true);
}

void MusicPlayer::shuffleTracks(const QVariantList &tracks)
{
    if (tracks.isEmpty())
        return;
    m_rng ^= m_rng << 13;
    m_rng ^= m_rng >> 17;
    m_rng ^= m_rng << 5;
    if (!m_shuffle) {
        m_shuffle = true;
        Q_EMIT shuffleChanged();
    }
    playTracks(tracks, int(m_rng % quint32(tracks.size())));
}

void MusicPlayer::setShuffle(bool on)
{
    if (m_shuffle == on)
        return;
    m_shuffle = on;
    rebuildOrder();
    Q_EMIT shuffleChanged();
    Q_EMIT queueChanged();
}

void MusicPlayer::setRepeat(int r)
{
    r = std::clamp(r, 0, 2);
    if (m_repeat == r)
        return;
    m_repeat = r;
    Q_EMIT repeatChanged();
    Q_EMIT queueChanged();
}

void MusicPlayer::cycleRepeat()
{
    setRepeat((m_repeat + 1) % 3);
}

void MusicPlayer::enqueueNext(const QVariantMap &track)
{
    if (track.isEmpty())
        return;
    if (m_queue.isEmpty()) {
        playTracks({track});
        return;
    }
    m_queue << track;
    m_order.insert(m_cursor + 1, int(m_queue.size()) - 1);
    Q_EMIT queueChanged();
}

void MusicPlayer::enqueueLast(const QVariantMap &track)
{
    if (track.isEmpty())
        return;
    if (m_queue.isEmpty()) {
        playTracks({track});
        return;
    }
    m_queue << track;
    m_order << int(m_queue.size()) - 1;
    Q_EMIT queueChanged();
}

void MusicPlayer::removeUpNext(int pos)
{
    const int at = m_cursor + 1 + pos;
    if (pos < 0 || m_cursor < 0 || at >= m_order.size())
        return;
    const int q = m_order.at(at);
    m_order.removeAt(at);
    m_queue.removeAt(q);
    for (int &o : m_order)
        if (o > q)
            --o;
    if (m_current > q)
        --m_current;
    Q_EMIT queueChanged();
    Q_EMIT currentChanged();
}

void MusicPlayer::moveUpNext(int from, int to)
{
    const int n = m_order.size() - (m_cursor + 1);
    if (m_cursor < 0 || from < 0 || to < 0 || from >= n || to >= n || from == to)
        return;
    m_order.move(m_cursor + 1 + from, m_cursor + 1 + to);
    Q_EMIT queueChanged();
}

void MusicPlayer::jumpToUpNext(int pos)
{
    const int at = m_cursor + 1 + pos;
    if (pos < 0 || m_cursor < 0 || at >= m_order.size())
        return;
    goTo(at, true);
}

void MusicPlayer::clearUpNext()
{
    if (m_cursor < 0 || m_cursor + 1 >= m_order.size())
        return;
    // Keep only the current track in the queue.
    const QVariant cur = m_queue.at(m_current);
    m_queue = {cur};
    m_current = 0;
    m_order = {0};
    m_cursor = 0;
    Q_EMIT queueChanged();
    Q_EMIT currentChanged();
}

// ------------------------------------------------------------------ transport

void MusicPlayer::goTo(int cursor, bool startPlaying)
{
    m_cursor = cursor;
    m_current = m_order.at(cursor);
    Q_EMIT queueChanged();
    loadCurrent(startPlaying);
}

void MusicPlayer::loadCurrent(bool startPlaying)
{
    const QVariantMap t = current();
    m_error.clear();
    Q_EMIT errorChanged();
    setPosition(0);
    setDuration(t.value(QStringLiteral("duration")).toLongLong());
    Q_EMIT currentChanged();
    if (!m_mock) {
        ensureEngine();
        m_engine->setSource(QUrl(t.value(QStringLiteral("url")).toString()));
        if (startPlaying)
            m_engine->play();
    }
    setPlaying(startPlaying);
}

void MusicPlayer::ensureEngine()
{
    if (m_engine)
        return;
    m_engine = new QMediaPlayer(this);
    m_audio = new QAudioOutput(this);
    m_audio->setVolume(float(m_volume));
    m_engine->setAudioOutput(m_audio);
    connect(m_engine, &QMediaPlayer::positionChanged, this, [this](qint64 p) { setPosition(p); });
    connect(m_engine, &QMediaPlayer::durationChanged, this, [this](qint64 d) {
        if (d > 0)
            setDuration(d);
    });
    connect(m_engine, &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus s) {
        if (s == QMediaPlayer::EndOfMedia)
            ended();
        else if (s == QMediaPlayer::LoadedMedia || s == QMediaPlayer::BufferedMedia)
            m_failures = 0;
    });
    connect(m_engine, &QMediaPlayer::errorOccurred, this, [this](QMediaPlayer::Error, const QString &msg) {
        failed(msg);
    });
}

void MusicPlayer::failed(const QString &message)
{
    m_error = message.isEmpty() ? QStringLiteral("Cannot play this file") : message;
    Q_EMIT errorChanged();
    setPlaying(false);
    // Skip unplayable files, but not forever.
    if (++m_failures < m_queue.size() && hasNext())
        QTimer::singleShot(0, this, [this] { next(); });
}

void MusicPlayer::setPlaying(bool on)
{
    if (m_playing != on) {
        m_playing = on;
        Q_EMIT playingChanged();
    }
    if (m_mock) {
        const bool frozen = qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
        if (on && !frozen)
            m_tick.start();
        else
            m_tick.stop();
    }
}

void MusicPlayer::setPosition(qint64 ms)
{
    if (m_position == ms)
        return;
    m_position = ms;
    Q_EMIT positionChanged();
}

void MusicPlayer::setDuration(qint64 ms)
{
    if (m_duration == ms)
        return;
    m_duration = ms;
    Q_EMIT durationChanged();
}

void MusicPlayer::play()
{
    if (m_current < 0)
        return;
    if (!m_mock && m_engine)
        m_engine->play();
    else if (!m_mock)
        loadCurrent(true);
    // Replaying the last track after the queue ended.
    if (m_mock && m_duration > 0 && m_position >= m_duration)
        setPosition(0);
    setPlaying(true);
}

void MusicPlayer::pause()
{
    if (!m_playing)
        return;
    if (m_engine)
        m_engine->pause();
    setPlaying(false);
}

void MusicPlayer::toggle()
{
    if (m_playing)
        pause();
    else
        play();
}

void MusicPlayer::stop()
{
    if (m_engine)
        m_engine->stop();
    m_queue.clear();
    m_order.clear();
    m_cursor = m_current = -1;
    setPlaying(false);
    setPosition(0);
    setDuration(0);
    Q_EMIT queueChanged();
    Q_EMIT currentChanged();
}

void MusicPlayer::next()
{
    if (m_cursor < 0)
        return;
    if (m_cursor + 1 < m_order.size()) {
        goTo(m_cursor + 1, true);
    } else if (m_repeat == RepeatAll) {
        if (m_shuffle) {
            const int last = m_current;
            rebuildOrder();
            // Do not repeat the same track back to back when there is a choice.
            if (m_order.size() > 1 && m_order.first() == last) {
                std::swap(m_order[0], m_order[1]);
            }
            m_cursor = 0;
            m_current = m_order.first();
            Q_EMIT queueChanged();
            loadCurrent(true);
        } else {
            goTo(0, true);
        }
    } else {
        // End of queue: stop on the last track, rewound.
        if (m_engine)
            m_engine->pause();
        setPlaying(false);
        seek(0);
    }
}

void MusicPlayer::previous()
{
    if (m_cursor < 0)
        return;
    if (m_position > 3000 || m_cursor == 0) {
        if (m_cursor == 0 && m_position <= 3000 && m_repeat == RepeatAll && m_order.size() > 1) {
            goTo(m_order.size() - 1, m_playing);
            return;
        }
        seek(0);
        return;
    }
    goTo(m_cursor - 1, true);
}

void MusicPlayer::seek(qint64 ms)
{
    if (m_current < 0)
        return;
    ms = std::clamp<qint64>(ms, 0, m_duration > 0 ? m_duration : ms);
    if (m_engine)
        m_engine->setPosition(ms);
    setPosition(ms);
    Q_EMIT seeked(ms);
}

void MusicPlayer::setVolume(qreal v)
{
    v = std::clamp<qreal>(v, 0.0, 1.0);
    if (qFuzzyCompare(m_volume, v))
        return;
    m_volume = v;
    if (m_audio)
        m_audio->setVolume(float(v));
    Q_EMIT volumeChanged();
    if (!m_mock)
        QSettings(QStringLiteral("tessera"), QStringLiteral("music")).setValue(QStringLiteral("volume"), v);
}

void MusicPlayer::ended()
{
    if (m_repeat == RepeatOne) {
        seek(0);
        if (m_engine)
            m_engine->play();
        setPlaying(true);
        return;
    }
    next();
}

void MusicPlayer::advance(qint64 ms)
{
    if (!m_mock || !m_playing || m_current < 0)
        return;
    const qint64 p = m_position + ms;
    if (m_duration > 0 && p >= m_duration) {
        setPosition(m_duration);
        ended();
        return;
    }
    setPosition(p);
}
