// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Now-playing for the active MPRIS player (real backend: org.mpris.MediaPlayer2.* on the session bus).
// Registered in Registry as "Media".
class Media : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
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
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }
    Q_INVOKABLE void playPause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();

Q_SIGNALS:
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

private:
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
