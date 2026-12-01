// SPDX-License-Identifier: GPL-3.0-or-later
// AlertScheduler — alerts that apps schedule and the shell delivers while the
// app is closed (apps-productivity SHELL-1: Clock alarms and timers, Reminders
// due dates, Calendar alerts). OWNED BY CORE (shell).
//
// D-Bus (session bus, only while tessera is the compositor and not in mock mode):
//   name org.tessera.Alerts, object /org/tessera/Alerts, interface org.tessera.Alerts
//     Schedule(s appId, s alertId, s when, a{sv} options) -> b
//         when: ISO 8601 date-time; without an offset it is local wall-clock time.
//         options: title (s), body (s), uri (s, handed to the app when the
//         notification is tapped, see ShellLauncher::normalizedUri), repeat (s:
//         "", "daily", "weekdays", "weekly"), urgent (b: critical urgency, for alarms).
//         Scheduling an existing (appId, alertId) replaces it.
//     Cancel(s appId, s alertId) -> b
//     CancelAll(s appId) -> i              number removed
//     Pending(s appId) -> as               alert ids, soonest first
//     signal Fired(s appId, s alertId)     a running app may take over (full-screen alarm)
// When an alert is due the shell posts a notification for the app (appId,
// category "x-tessera.alert", default action "Open"); tapping it launches the
// app with the alert's uri (AppModel.launchWithUrl) or plainly. Repeating alerts
// move to their next occurrence. Alerts are kept in <dataDir>/alerts.json and
// survive restarts; ones missed while the shell was down fire late when they are
// at most kLateGraceMs old and are dropped otherwise.
// Not covered: waking the phone from suspend at the alert time (needs an RTC
// wake alarm from the system; Clock's systemd units stay the fallback there).
#pragma once

#include <QDBusConnection>
#include <QDateTime>
#include <QHash>
#include <QList>
#include <QObject>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantMap>

class AlertScheduler : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Alerts")
    Q_PROPERTY(bool exported READ exported WRITE setExported NOTIFY exportedChanged)
    Q_PROPERTY(bool registered READ registered NOTIFY registeredChanged)
    // JSON file the alerts live in; "" keeps them in memory (mock mode default).
    Q_PROPERTY(QString storePath READ storePath WRITE setStorePath NOTIFY storePathChanged)
    Q_PROPERTY(int count READ count NOTIFY changed)

public:
    static constexpr int kMaxPerApp = 64;
    static constexpr int kMaxTotal = 512;
    static constexpr qint64 kLateGraceMs = 12 * 3600 * 1000LL;
    static constexpr int kMaxPollMs = 60 * 1000; // catch clock changes / resume within a minute

    struct Alert {
        QString appId;
        QString id;
        QDateTime when; // next occurrence
        QString repeat;
        QString title;
        QString body;
        QString uri;
        bool urgent = false;
    };

    explicit AlertScheduler(QObject *parent = nullptr);
    ~AlertScheduler() override;

    bool exported() const { return m_exported; }
    void setExported(bool on);
    bool registered() const { return m_registered; }
    bool registerOn(const QDBusConnection &bus);
    void unregister();

    QString storePath() const { return m_storePath; }
    void setStorePath(const QString &path);
    int count() const { return int(m_alerts.size()); }

    // The first occurrence after `after` of a series that started at `start`
    // (start itself when it is later). Invalid for an unknown repeat.
    static QDateTime nextOccurrence(const QDateTime &start, const QString &repeat, const QDateTime &after);
    // "" when the when-string is not an ISO 8601 date-time.
    static QDateTime parseWhen(const QString &when);

    // Test clock: ms since epoch, 0 = real time. Re-plans the timer.
    Q_INVOKABLE void setNow(qint64 msecs);
    // Deliver everything due at the (test) clock's now; returns how many fired.
    Q_INVOKABLE int deliverDue();
    Q_INVOKABLE QVariantMap alert(const QString &appId, const QString &alertId) const;
    // Notification id -> alert, for taps ("" appId when unknown).
    Q_INVOKABLE QVariantMap alertForNotification(int notificationId) const;
    Q_INVOKABLE bool openFromNotification(int notificationId);

public Q_SLOTS:
    Q_SCRIPTABLE bool Schedule(const QString &appId, const QString &alertId, const QString &when,
                               const QVariantMap &options);
    Q_SCRIPTABLE bool Cancel(const QString &appId, const QString &alertId);
    Q_SCRIPTABLE int CancelAll(const QString &appId);
    Q_SCRIPTABLE QStringList Pending(const QString &appId) const;

Q_SIGNALS:
    Q_SCRIPTABLE void Fired(const QString &appId, const QString &alertId);
    void exportedChanged();
    void registeredChanged();
    void storePathChanged();
    void changed();
    // A notification was posted for an alert (tests).
    void delivered(const QString &appId, const QString &alertId, int notificationId);

private:
    QDateTime now() const;
    int indexOf(const QString &appId, const QString &alertId) const;
    void load();
    void save() const;
    void plan();
    void deliver(const Alert &a, bool late);
    void updateRegistration();

    QList<Alert> m_alerts;
    QHash<int, Alert> m_byNotification;
    QTimer m_timer;
    QString m_storePath;
    qint64 m_nowOverride = 0;
    bool m_exported = false;
    bool m_registered = false;
    QString m_busName;
};
