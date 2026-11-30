// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QDeadlineTimer>
#include <QTimer>
#include <QObject>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The device passcode: one owner for the setup assistant (writer) and the lock
// screen (verifier). Stored in SettingsStore under "passcode":
//   {"algo":"pbkdf2-sha256","iterations":100000,"salt":"<hex>","hash":"<hex>","length":6}
// (the format SetupStore already writes; the legacy "sha256-iter" still verifies).
//
// verify() applies a back-off against online guessing: after 5 consecutive
// wrong codes it refuses every attempt (even the right code) until lockedUntil
// (30 s, 60 s, then 5 min). The counters live in memory; a restart clears them.
// The lockout runs on a monotonic clock (wall-clock changes do not shorten or extend it);
// lockedUntil is derived from it. retryAfter ticks once a second while locked (retryAfterChanged)
// and fires once more when the lockout ends.
//
// verify() derives the key synchronously (~100 ms on a desktop, several times that on the phone) on
// the GUI thread, which is also the compositor thread; UI code should use verifyAsync().
class Passcode : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool isSet READ isSet NOTIFY isSetChanged)
    Q_PROPERTY(int length READ length NOTIFY lengthChanged)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY failedAttemptsChanged)
    Q_PROPERTY(QDateTime lockedUntil READ lockedUntil NOTIFY failedAttemptsChanged)
    // Seconds until another attempt is accepted (0 = now).
    Q_PROPERTY(int retryAfter READ retryAfter NOTIFY retryAfterChanged)

public:
    static Passcode *instance();
    static Passcode *create(QQmlEngine *, QJSEngine *);

    bool isSet() const;
    int length() const;
    int failedAttempts() const { return m_failed; }
    QDateTime lockedUntil() const;
    int retryAfter() const;

    // Digits only, 4 to 12 long (the setup assistant uses 6).
    Q_INVOKABLE bool set(const QString &code);
    Q_INVOKABLE bool verify(const QString &code);
    // Same check and back-off, but the key derivation runs on a worker thread; the result arrives as
    // verified(ok). A call while another is running, or while locked, answers verified(false) at once.
    Q_INVOKABLE void verifyAsync(const QString &code);
    Q_INVOKABLE void clear();
    // Same check against an arbitrary settings file, no back-off (tools).
    static bool verifyAt(const QString &path, const QString &code);

Q_SIGNALS:
    void isSetChanged();
    void lengthChanged();
    void failedAttemptsChanged();
    void retryAfterChanged();
    void verified(bool ok);

private:
    explicit Passcode(QObject *parent = nullptr);
    void resetAttempts();
    void applyResult(bool ok);
    void startLockout(int seconds);

    int m_failed = 0;
    QDeadlineTimer m_deadline{QDeadlineTimer::Forever};
    QTimer m_tick;
    bool m_wasSet = false;
    int m_lastLength = 6;
    bool m_verifying = false;
};
