// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusMessage>
#include <QHash>
#include <QElapsedTimer>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class PropWatcher;

class QQmlEngine;
class QTimer;
class QJSEngine;

// Now-playing for the active MPRIS player (real backend: org.mpris.MediaPlayer2.* on the session bus).
// Registered in Registry as "Media".
class Media : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged) // "mock" or "mpris"
    Q_PROPERTY(bool hasPlayer MEMBER m_hasPlayer NOTIFY hasPlayerChanged)
    Q_PROPERTY(bool playing MEMBER m_playing NOTIFY playingChanged)
    Q_PROPERTY(QString title MEMBER m_title NOTIFY titleChanged)
    Q_PROPERTY(QString artist MEMBER m_artist NOTIFY artistChanged)
    Q_PROPERTY(QString album MEMBER m_album NOTIFY albumChanged)
    Q_PROPERTY(QString artUrl MEMBER m_artUrl NOTIFY artUrlChanged)
    Q_PROPERTY(QString playerName MEMBER m_playerName NOTIFY playerNameChanged)
    Q_PROPERTY(qreal position MEMBER m_position NOTIFY positionChanged) // seconds
    Q_PROPERTY(qreal length MEMBER m_length NOTIFY lengthChanged) // seconds
    Q_PROPERTY(bool canGoNext MEMBER m_canGoNext NOTIFY canGoNextChanged)
    Q_PROPERTY(bool canGoPrevious MEMBER m_canGoPrevious NOTIFY canGoPreviousChanged)

public:
    static Media *instance();
    static Media *create(QQmlEngine *, QJSEngine *);
    // "mock" or "mpris".
    QString backend() const { return m_backend; }
    Q_INVOKABLE void playPause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    // Seek the active player to `seconds` (needs a player that exposes a track id).
    Q_INVOKABLE void seek(qreal seconds);
    // (Re)connect to MPRIS players on the session bus; mock values are dropped.
    void startReal();

Q_SIGNALS:
    void backendChanged();
    void hasPlayerChanged();
    void playingChanged();
    void titleChanged();
    void artistChanged();
    void albumChanged();
    void artUrlChanged();
    void playerNameChanged();
    void positionChanged();
    void lengthChanged();
    void canGoNextChanged();
    void canGoPreviousChanged();

private Q_SLOTS:
    void onSeeked();
    void onNameOwner(const QDBusMessage &msg);

private:
    struct Player;
    void addPlayer(const QString &name);
    void removePlayer(const QString &name);
    void playerChanged(const QString &name);
    void pickActive();
    void showActive();
    void pollPosition();
    void tickPosition();
    void updateTicker();
    void scheduleTick();
    QElapsedTimer m_clock;
    int m_ticks = 0;
    template<class T> void setIf(T &member, const T &v, void (Media::*sig)());
    QHash<QString, Player *> m_players;
    QString m_active;
    QString m_trackId;
    QTimer *m_positionTimer = nullptr;
    explicit Media(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    bool m_hasPlayer;
    bool m_playing;
    QString m_title;
    QString m_artist;
    QString m_album;
    QString m_artUrl;
    QString m_playerName;
    qreal m_position;
    qreal m_length;
    bool m_canGoNext;
    bool m_canGoPrevious;
};
