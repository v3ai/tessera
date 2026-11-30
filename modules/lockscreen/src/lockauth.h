// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Passcode verification for the lock screen.
//
//  - mock mode: the code is "123456" (mockCode); no system service is touched
//  - real mode: PAM service "tessera" (/etc/pam.d/tessera), run on a worker
//    thread so a slow stack never blocks the UI. If the service file or libpam
//    is missing the backend is "unavailable" and passcodeSet reads false, so a
//    misconfigured device can never lock the user out.
//  - escalating lockout: after 5 wrong codes the keypad is disabled for
//    30 s, then 1 min, 5 min, 15 min, 60 min (further failures stay at 60 min).
//    A correct code clears the counters.
class LockAuth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Whether unlocking asks for a passcode. Real mode: lockscreen.conf
    // [lock] passcode=true (and the PAM backend must be usable). Mock: false
    // unless TESSERA_MOCK_PASSCODE=1; tests and tessera-shot may assign it.
    Q_PROPERTY(bool passcodeSet READ passcodeSet WRITE setPasscodeSet NOTIFY passcodeSetChanged)
    Q_PROPERTY(QString backend READ backend CONSTANT) // "mock" | "pam" | "unavailable"
    Q_PROPERTY(QString mockCode READ mockCode CONSTANT)
    Q_PROPERTY(int digits READ digits CONSTANT)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY failedAttemptsChanged)
    Q_PROPERTY(bool lockedOut READ lockedOut NOTIFY lockoutChanged)
    Q_PROPERTY(int lockoutRemaining READ lockoutRemaining NOTIFY lockoutChanged) // seconds
    // Test hook: scales lockout durations (1 = real).
    Q_PROPERTY(qreal lockoutScale MEMBER m_lockoutScale NOTIFY lockoutChanged)

public:
    static LockAuth *instance();
    static LockAuth *create(QQmlEngine *, QJSEngine *);

    bool passcodeSet() const;
    void setPasscodeSet(bool on);
    QString backend() const { return m_backend; }
    QString mockCode() const { return QStringLiteral("123456"); }
    int digits() const { return 6; }
    bool busy() const { return m_busy; }
    int failedAttempts() const { return m_failed; }
    bool lockedOut() const;
    int lockoutRemaining() const;

    // Seconds of lockout imposed after the n-th consecutive failure (0 = none).
    Q_INVOKABLE static int lockoutSecondsFor(int failures);
    // Check a code; the result arrives through `verified(ok)`. Ignored while
    // busy or locked out.
    Q_INVOKABLE void verify(const QString &code);
    // Forget failures and lockout (tests, and after a successful unlock).
    Q_INVOKABLE void reset();

Q_SIGNALS:
    void passcodeSetChanged();
    void busyChanged();
    void failedAttemptsChanged();
    void lockoutChanged();
    void verified(bool ok);

private:
    explicit LockAuth(QObject *parent = nullptr);
    void finish(bool ok);
    static bool pamCheck(const QString &user, const QString &code);

    QString m_backend;
    bool m_passcodeSet = false;
    bool m_busy = false;
    int m_failed = 0;
    qreal m_lockoutScale = 1.0;
    QDateTime m_lockoutEnd;
    QTimer m_tick;
};
