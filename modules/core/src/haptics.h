// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// UI-facing haptics API (taptic-style vocabulary). Talks to feedbackd on the
// session bus (org.sigxcpu.Feedback; Haptic.Vibrate patterns with a fallback to
// TriggerFeedback events). In mock mode nothing is sent; events are only
// recorded in lastEvent/eventCount so tests can assert on them.
// The services module may install a `backend` object with an invokable
// `trigger(string event)`; when set, all events go there instead.
//
// Rate limiting (motion spec 6.4): a `selection` closer than 35 ms to the previous haptic and an
// `impact` within 50 ms of the previous impact of the same style are dropped (not recorded, not
// played, `droppedCount` counts them). Notifications are never dropped. On by default except in mock
// mode, where nothing reaches a motor and tests count every request (set `rateLimited` to test it).
class Haptics : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QString lastEvent READ lastEvent NOTIFY triggered)
    Q_PROPERTY(int eventCount READ eventCount NOTIFY triggered)
    Q_PROPERTY(QObject *backend READ backend WRITE setBackend NOTIFY backendChanged)
    Q_PROPERTY(bool rateLimited READ rateLimited WRITE setRateLimited NOTIFY rateLimitedChanged)
    Q_PROPERTY(int droppedCount READ droppedCount NOTIFY dropped)

public:
    enum Impact { Light, Medium, Heavy, Soft, Rigid };
    Q_ENUM(Impact)
    enum Notification { Success, Warning, Error };
    Q_ENUM(Notification)

    static Haptics *instance();
    static Haptics *create(QQmlEngine *, QJSEngine *);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    QString lastEvent() const { return m_lastEvent; }
    int eventCount() const { return m_eventCount; }
    QObject *backend() const { return m_backend; }
    void setBackend(QObject *backend);
    bool rateLimited() const { return m_rateLimited; }
    void setRateLimited(bool on);
    int droppedCount() const { return m_droppedCount; }

    // The feedbackd waveform of an event: [{magnitude, duration}, ...] (empty for unknown events).
    // "long-press" is an alias of "impact-medium".
    Q_INVOKABLE static QVariantList pattern(const QString &event);
    // Forget the rate-limit history (tests).
    Q_INVOKABLE void resetRateLimit();
    // Rate-limit decision at time `nowMs` (ms on any monotonic clock); records the event when allowed.
    bool admit(const QString &event, qint64 nowMs);

    // Picker ticks, toggles, slider detents.
    Q_INVOKABLE void selection();
    // Collisions / snaps. style: Haptics.Light | Medium | Heavy | Soft | Rigid
    Q_INVOKABLE void impact(int style = Medium);
    // Task outcomes. type: Haptics.Success | Warning | Error
    Q_INVOKABLE void notification(int type = Success);
    // Raw event name: "selection", "impact-light", ..., "notification-error", "long-press".
    Q_INVOKABLE void trigger(const QString &event);

Q_SIGNALS:
    void enabledChanged();
    void backendChanged();
    void rateLimitedChanged();
    void triggered(const QString &event);
    void dropped(const QString &event);

private:
    explicit Haptics(QObject *parent = nullptr);
    void sendToFeedbackd(const QString &event);

    bool m_enabled = true;
    bool m_rateLimited = true;
    int m_droppedCount = 0;
    qint64 m_lastAny = -1;
    QHash<QString, qint64> m_lastImpact;
    QElapsedTimer m_clock;
    bool m_vibrateUnsupported = false;
    QString m_lastEvent;
    int m_eventCount = 0;
    QPointer<QObject> m_backend;
};
