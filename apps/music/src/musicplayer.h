// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <QtQml/qqmlregistration.h>

class QAudioOutput;
class QMediaPlayer;
class MprisService;

// Playback queue + engine, exposed to QML as the singleton `Player`.
//
// The queue is a list of track maps (see MusicLibrary). Shuffle plays them in a random order
// that starts with the current track; repeat is 0 off / 1 all / 2 one. The engine is a
// QMediaPlayer created on first use; in mock mode (TESSERA_MOCK=1) a timer advances `position`
// instead so that everything is deterministic and silent. The MPRIS2 service (see mpris.h)
// exports this object on the session bus so the shell's lock screen and Control Center can
// control playback.
class MusicPlayer : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Player)
    QML_SINGLETON

    Q_PROPERTY(bool mock READ mock WRITE setMock NOTIFY mockChanged)
    Q_PROPERTY(QVariantList queue READ queue NOTIFY queueChanged)
    Q_PROPERTY(QVariantList upNext READ upNext NOTIFY queueChanged)
    Q_PROPERTY(int queueIndex READ queueIndex NOTIFY currentChanged)
    Q_PROPERTY(QVariantMap current READ current NOTIFY currentChanged)
    Q_PROPERTY(bool active READ active NOTIFY currentChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(qint64 position READ position NOTIFY positionChanged)
    Q_PROPERTY(qint64 duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(qreal volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(bool shuffle READ shuffle WRITE setShuffle NOTIFY shuffleChanged)
    Q_PROPERTY(int repeat READ repeat WRITE setRepeat NOTIFY repeatChanged)
    Q_PROPERTY(bool hasNext READ hasNext NOTIFY queueChanged)
    Q_PROPERTY(bool hasPrevious READ hasPrevious NOTIFY queueChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    enum Repeat { RepeatOff, RepeatAll, RepeatOne };
    Q_ENUM(Repeat)

    explicit MusicPlayer(QObject *parent = nullptr);
    ~MusicPlayer() override;

    bool mock() const { return m_mock; }
    void setMock(bool on);
    QVariantList queue() const { return m_queue; }
    QVariantList upNext() const;
    int queueIndex() const { return m_current; }
    QVariantMap current() const;
    bool active() const { return m_current >= 0; }
    bool playing() const { return m_playing; }
    qint64 position() const { return m_position; }
    qint64 duration() const { return m_duration; }
    qreal volume() const { return m_volume; }
    void setVolume(qreal v);
    bool shuffle() const { return m_shuffle; }
    void setShuffle(bool on);
    int repeat() const { return m_repeat; }
    void setRepeat(int r);
    bool hasNext() const;
    bool hasPrevious() const;
    QString error() const { return m_error; }

    // Replace the queue with `tracks` and start at `startIndex`. With shuffle on the start track is
    // still played first.
    Q_INVOKABLE void playTracks(const QVariantList &tracks, int startIndex = 0);
    // Like playTracks() but starts at a random track and turns shuffle on.
    Q_INVOKABLE void shuffleTracks(const QVariantList &tracks);
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void toggle();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void seek(qint64 ms);
    Q_INVOKABLE void cycleRepeat();
    Q_INVOKABLE void enqueueNext(const QVariantMap &track);
    Q_INVOKABLE void enqueueLast(const QVariantMap &track);
    // `pos` indexes `upNext`.
    Q_INVOKABLE void removeUpNext(int pos);
    Q_INVOKABLE void moveUpNext(int from, int to);
    Q_INVOKABLE void jumpToUpNext(int pos);
    Q_INVOKABLE void clearUpNext();
    // Seed the shuffle RNG (tests).
    Q_INVOKABLE void seedRandom(quint32 seed);
    // Mock mode only: pretend `ms` of playback happened.
    Q_INVOKABLE void advance(qint64 ms);

Q_SIGNALS:
    void mockChanged();
    void queueChanged();
    void currentChanged();
    void playingChanged();
    void positionChanged();
    void durationChanged();
    void volumeChanged();
    void shuffleChanged();
    void repeatChanged();
    void errorChanged();
    void seeked(qint64 ms);     // position jumped (user seek, restart), for MPRIS Seeked

private:
    void rebuildOrder();
    void goTo(int cursor, bool startPlaying);
    void loadCurrent(bool startPlaying);
    void setPlaying(bool on);
    void setPosition(qint64 ms);
    void setDuration(qint64 ms);
    void ended();
    void ensureEngine();
    void failed(const QString &message);
    void startMpris();

    bool m_mock = false;
    QVariantList m_queue;
    QVector<int> m_order;           // play order: indexes into m_queue
    int m_cursor = -1;              // position in m_order
    int m_current = -1;             // index in m_queue (= m_order[m_cursor])
    bool m_playing = false;
    qint64 m_position = 0;
    qint64 m_duration = 0;
    qreal m_volume = 0.8;
    bool m_shuffle = false;
    int m_repeat = RepeatOff;
    QString m_error;
    int m_failures = 0;
    quint32 m_rng = 0x9E3779B9u;
    QTimer m_tick;
    QMediaPlayer *m_engine = nullptr;
    QAudioOutput *m_audio = nullptr;
    MprisService *m_mpris = nullptr;
};
