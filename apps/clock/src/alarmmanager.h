// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QHash>
#include <QList>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Plays the alarm tone in a loop through whatever player the system has (pw-play, paplay,
// aplay). No player available: silent (haptics and the screen still alert). Mock: records only.
class AlarmSound : public QObject
{
    Q_OBJECT
public:
    explicit AlarmSound(bool mock, QObject *parent = nullptr);
    void start();
    void stop();
    bool playing() const { return m_playing; }

private:
    void launch();
    bool m_mock;
    bool m_playing = false;
    QString m_player;
    QString m_file;
    QProcess m_proc;
    QTimer m_killTimer;
};

// Alarms: storage (JSON), next-fire computation, ringing/snooze state, optional systemd --user
// timers so an alarm can start the app when it is closed. Timers (countdowns) call ringTimer()
// to share the same full-screen alert, sound and notification.
//
// Mock mode (TESSERA_MOCK=1 / screenshots): seeded alarms, nothing written, no process, no
// D-Bus; `events` records what would have happened ("sound:start", "notify:<title>", ...).
class AlarmManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList alarms READ alarms NOTIFY alarmsChanged)
    Q_PROPERTY(QVariantMap ring READ ring NOTIFY ringChanged)
    Q_PROPERTY(bool ringing READ ringing NOTIFY ringChanged)
    Q_PROPERTY(qint64 nextFireMs READ nextFireMs NOTIFY alarmsChanged)
    Q_PROPERTY(QStringList events READ events NOTIFY eventsChanged)
    Q_PROPERTY(int snoozeMinutes READ snoozeMinutes CONSTANT)
    Q_PROPERTY(bool primary READ primary CONSTANT)
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Clock")

public:
    struct Options {
        bool mock = false;
        QString storePath;   // JSON file; empty = no persistence (mock) or the AppData default
        QString unitDir;     // systemd user unit directory; empty = XDG default (skipped in mock)
        QString zone;        // local time zone id; empty = system
        QString exe;         // program started by the timer units
        bool systemctl = true;
        bool seed = false;   // seed the mock alarms
        bool autoTick = true;
        bool dbus = false;   // own the session bus name (single instance, hand-off from a second one)
    };

    explicit AlarmManager(QObject *parent = nullptr);
    explicit AlarmManager(const Options &opts, QObject *parent = nullptr);

    QVariantList alarms() const { return m_alarms; }
    QVariantMap ring() const { return m_ring; }
    bool ringing() const { return !m_ring.isEmpty(); }
    qint64 nextFireMs() const;
    QStringList events() const { return m_events; }
    int snoozeMinutes() const { return 9; }
    bool soundPlaying() const { return m_sound.playing(); }
    // False when another Clock process already owns the session bus name.
    bool primary() const { return m_primary; }

    // Alarm maps: {id, hour, minute, days:[1..7], label, enabled, snooze}.
    Q_INVOKABLE QString addAlarm(const QVariantMap &alarm);
    Q_INVOKABLE void updateAlarm(const QVariantMap &alarm);
    Q_INVOKABLE void removeAlarm(const QString &id);
    Q_INVOKABLE void setEnabled(const QString &id, bool on);
    Q_INVOKABLE QVariantMap alarm(const QString &id) const;
    // Next fire of one alarm (0 = never / disabled).
    Q_INVOKABLE qint64 nextFireOf(const QString &id) const;

    // Fire everything due at `ms` (the app calls it every second with the wall clock).
    Q_INVOKABLE void checkAt(qint64 ms);
    // Ring now, or queue behind the alert that is already showing.
    Q_INVOKABLE void ringAlarm(const QString &id);
    // The unit-started path (--alarm=<id>): ring and run the same bookkeeping as checkAt
    // (one-time alarm off, next fire recomputed, snooze cleared). Ignored if it just fired.
    Q_INVOKABLE void fireAlarm(const QString &id);
    // Timers (countdowns): persisted so they survive the app. The page owns the list and hands it over.
    Q_INVOKABLE QVariantList timers() const { return m_timers; }
    Q_INVOKABLE void setTimers(const QVariantList &timers);
    Q_INVOKABLE void fireTimer(const QString &id);              // started by --timer=<id>
    Q_INVOKABLE void timerDone(const QString &id, const QString &label);
    // Second instance: tell the running one (kind "alarm" / "timer") and let the caller exit.
    Q_INVOKABLE bool handOff(const QString &kind, const QString &id);
    Q_INVOKABLE void ringTimer(const QString &title);
    Q_INVOKABLE void stopRinging();
    Q_INVOKABLE void snoozeRinging();
    Q_INVOKABLE qint64 nowMs() const;
    Q_INVOKABLE void clearEvents();

    // Rewrites the systemd --user units for the enabled alarms (done automatically on change).
    void reschedule();
    QString unitDir() const { return m_opts.unitDir; }

public slots:
    Q_SCRIPTABLE void RingAlarm(const QString &id) { fireAlarm(id); }
    Q_SCRIPTABLE void RingTimer(const QString &id) { fireTimer(id); }

signals:
    void timersChanged();   // changed from outside the page (a unit-started timer)
    void alarmsChanged();
    void ringChanged();
    void eventsChanged();

private:
    void load(bool all = true);
    void reloadIfStale();
    void save();
    bool consume(const QString &id, qint64 ms);   // bookkeeping after an alarm went off
    bool recentlyFired(const QString &key, qint64 ms);
    void enqueue(const QVariantMap &ring);
    void changed();
    int indexOf(const QString &id) const;
    void recomputeNext(const QString &id, qint64 from);
    void startRing(const QVariantMap &ring);
    void notify(const QString &title, const QString &body);
    void record(const QString &e);

    Options m_opts;
    bool m_mock = false;
    QVariantList m_alarms;
    QVariantMap m_ring;
    QHash<QString, qint64> m_next;
    QHash<QString, qint64> m_snoozed;
    QStringList m_events;
    AlarmSound m_sound;
    QTimer m_timer;
    QVariantList m_timers;
    QHash<QString, qint64> m_lastFired;
    QList<QVariantMap> m_pending;
    bool m_primary = true;
    QDateTime m_stamp;
    QHash<QString, QByteArray> m_unitText; // base name -> timer + service text last written
    QStringList m_scheduled; // ids that currently have a unit on disk
};
