// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// Haptic feedback for apps through feedbackd (org.sigxcpu.Feedback) on the
// session bus. In mock mode (TESSERA_MOCK=1, screenshot mode, no session bus)
// nothing is sent; events are still recorded so tests can assert on them.
class KitHaptics : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QString lastEvent READ lastEvent NOTIFY triggered)
    Q_PROPERTY(int eventCount READ eventCount NOTIFY triggered)

public:
    enum ImpactStyle { Light, Medium, Heavy, Soft, Rigid };
    Q_ENUM(ImpactStyle)
    enum NotificationType { Success, Warning, Error };
    Q_ENUM(NotificationType)

    explicit KitHaptics(QObject *parent = nullptr);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    QString lastEvent() const { return m_lastEvent; }
    int eventCount() const { return m_count; }

    // Rate limited: at most one tick per `selectionInterval` ms per source (extra ticks are
    // dropped, not queued, and not counted). Controls pass themselves; no source = one shared key.
    Q_INVOKABLE void selection(QObject *source = nullptr);
    Q_INVOKABLE void impact(int style = Medium);
    Q_INVOKABLE void notification(int type = Success);
    // Event name: selection, impact-<light|medium|heavy|soft|rigid>, notification-<...>;
    // "long-press" is an alias of impact-medium. Rate limited (see trigger()).
    Q_INVOKABLE void trigger(const QString &event);
    // Clears the recorded events and the rate limiter (tests).
    Q_INVOKABLE void reset();

Q_SIGNALS:
    void enabledChanged();
    void triggered(const QString &event);

private:
    void sendToFeedbackd(const QString &event);
    void emitEvent(const QString &event, bool sourcedSelection);

public:
    static constexpr int selectionInterval = 35;

private:
    bool m_enabled = true;
    bool m_mock = false;
    bool m_vibrateUnsupported = false;
    QString m_lastEvent;
    int m_count = 0;
    QElapsedTimer m_clock;
    qint64 m_lastAny = -1;
    QHash<QString, qint64> m_lastImpact;
    QHash<const QObject *, qint64> m_lastSelection;
};
