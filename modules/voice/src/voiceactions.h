// VoiceActions: the parts of what Vera does that need data or a clock of their own.
//   * apps: fuzzy "open <name>" against AppModel
//   * contacts: the shared address book (vCards in $XDG_DATA_HOME/tessera/contacts, written by the
//     Contacts app; a small demo book in mock mode when that folder has none)
//   * timers and alarms: kept by Vera herself (the Clock app has no outside entry point), saved in
//     settings.json under "voice.timers", rung through fired() (the overlay shows and speaks it)
// Everything else (Wi-Fi, flashlight, volume ...) is done from QML against the service singletons.
#pragma once

#include <QDateTime>
#include <QObject>
#include <QBuffer>
#include <QDBusUnixFileDescriptor>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QAudioSink;
class QQmlEngine;
class QJSEngine;

class VoiceActions : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int timerCount READ timerCount NOTIFY timersChanged)
    Q_PROPERTY(bool ringing READ ringing NOTIFY ringingChanged)

public:
    explicit VoiceActions(QObject *parent = nullptr);
    static VoiceActions *instance();
    static VoiceActions *create(QQmlEngine *, QJSEngine *);

    // ---- apps
    // {appId, name, score, ambiguous} of the best app for a spoken name; {} when nothing is close.
    Q_INVOKABLE QVariantMap resolveApp(const QString &spoken) const;
    // The app that handles `mime` or whose id/name matches one of `names`, "" when none.
    Q_INVOKABLE QString appFor(const QStringList &names, const QString &mime = QString()) const;

    // ---- contacts
    // Matches sorted by score: [{name, number, uid, score}], only those >= threshold.
    Q_INVOKABLE QVariantList findContacts(const QString &spoken, qreal threshold = 0.78) const;
    // "mom I'll be late" -> {contact, message}: the longest leading words that name a contact.
    Q_INVOKABLE QVariantMap splitRecipient(const QString &rest) const;
    Q_INVOKABLE int contactCount() const;
    // Tests: read vCards from here instead of the user's address book (empty: default again).
    Q_INVOKABLE void setContactsDir(const QString &path);
    // Emergency numbers may be dialed from the lock screen.
    Q_INVOKABLE bool isEmergencyNumber(const QString &number) const;

    // ---- timers and alarms
    int timerCount() const { return m_entries.size(); }
    // kind "timer" | "alarm"; returns {id, kind, endMs, seconds}.
    Q_INVOKABLE QVariantMap addTimer(int seconds, const QString &kind = QStringLiteral("timer"), const QString &label = QString());
    // Seconds from `now` to the next clock reading hour:minute; with `ambiguous` (hour 1..12 without
    // am/pm) the nearer of hour and hour + 12.
    Q_INVOKABLE int secondsUntil(const QDateTime &now, int hour, int minute, bool ambiguous) const;
    // Cancels every timer (kind "timer"), alarm (kind "alarm") or both (""); returns how many.
    Q_INVOKABLE int cancelAll(const QString &kind = QString());
    Q_INVOKABLE QVariantList timers() const;
    // Seconds left on the soonest timer of `kind`, -1 when none.
    Q_INVOKABLE int secondsLeft(const QString &kind = QStringLiteral("timer")) const;
    // Entries that came due while the shell was not running: [{kind, seconds, lateSec}] to ring now with
    // "missed" wording (at most 2 h late); older ones are announced as a notification here. Call once at
    // start; each entry is reported once.
    Q_INVOKABLE QVariantList takeMissed();
    // Tests: forget the in-memory entries and read "voice.timers" again, as after a restart.
    Q_INVOKABLE void reload();

    // ---- ringing: a looped two-tone beep through pw-play, paplay or aplay (no player: silent), until stopped
    bool ringing() const { return m_ringing; }
    Q_INVOKABLE void startRinging();
    Q_INVOKABLE void stopRinging();
    Q_INVOKABLE int ringStarts() const { return m_ringStarts; }
    // The tone is being played right now (false while the audio output fails; haptics and screen go on).
    Q_INVOKABLE bool playerRunning() const { return m_playing; }
    Q_INVOKABLE int playAttempts() const { return m_playAttempts; }
    // Tests: make audio output fail (the retry is throttled to one per second).
    Q_INVOKABLE void setPlaybackFailsForTesting(bool fails) { m_failPlayback = fails; }

    // The phone resumed from suspend (also screen on): ring what came due meanwhile, re-arm the rest.
    Q_INVOKABLE void resumed();
    // A logind sleep inhibitor is held because something is due within 12 h.
    Q_INVOKABLE bool sleepInhibited() const { return m_inhibiting; }
    // Tests: pretend `ms` of wall-clock time passed while the monotonic timer stood still.
    Q_INVOKABLE void shiftEntriesForTesting(qint64 ms);

    // ---- a notification through org.freedesktop.Notifications (the shell's own server); in mock mode only recorded
    Q_INVOKABLE void notify(const QString &summary, const QString &body);
    Q_INVOKABLE QString lastNotification() const { return m_lastNotification; }
    Q_INVOKABLE int notificationCount() const { return m_notifications; }

    // Tests: ring an entry now.
    Q_INVOKABLE void fireNow(const QString &id);
    Q_INVOKABLE void clearTimers();

Q_SIGNALS:
    void timersChanged();
    void ringingChanged();
    void fired(const QString &kind, const QString &label, int seconds);

private Q_SLOTS:
    void onPrepareForSleep(bool starting);

private:
    struct Contact {
        QString uid, name, nick, number;
    };
    struct Entry {
        QString id, kind, label;
        qint64 endMs = 0;
        int seconds = 0;
    };
    void loadContacts() const;
    QString contactsPath() const;
    void persist();
    void restore();
    void reschedule();
    void ring(const Entry &e);

    mutable QList<Contact> m_contacts;
    mutable qint64 m_contactsStamp = -1;
    mutable QString m_contactsLoadedFrom;
    QString m_contactsDirOverride;
    QList<Entry> m_entries;
    QVariantList m_missed;      // [{kind, seconds, lateSec}]
    QVariantList m_tooOld;      // [{kind, endMs}] announced by notification
    bool m_ringing = false;
    int m_ringStarts = 0;
    QAudioSink *m_sink = nullptr;
    QBuffer m_pcm;
    QTimer m_retry;
    bool m_playing = false;
    bool m_failPlayback = false;
    int m_playAttempts = 0;
    bool m_inhibiting = false;
    QDBusUnixFileDescriptor m_sleepFd;
    QString m_lastNotification;
    int m_notifications = 0;
    void playLoop();
    void fireDue();
    void updateSleepInhibitor();
    QTimer m_timer;
    int m_nextId = 1;
};
