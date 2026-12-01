// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
struct pam_message;
struct pam_response;

// Passcode verification for the lock screen (docs/specs/biometrics.md 4).
//
//  - mock mode: the code is "123456" (mockCode), known format 6 digits; no system service is touched
//  - real mode: PAM service "tessera" (/etc/pam.d/tessera), run on a worker
//    thread so a slow stack never blocks the UI. If the service file or libpam
//    is missing the backend is "unavailable" and passcodeSet reads false, so a
//    misconfigured device can never lock the user out. pam_unix's own fail delay
//    is switched off (PAM_FAIL_DELAY): the escalating delays below replace it.
//  - format: "digits" (4 or 6, the pad submits itself on the last digit) or "custom" (OK key).
//    Stored in settings.json `passcodeFormat` (never the code). Unknown on a fresh install:
//    6 digits are assumed (`formatKnown` false), the pad offers "Passcode Options" after two
//    failures, and a correct code teaches the format (`learnFormat`).
//  - escalating delays (4.6): after the 5th consecutive failure 1 min, 6th 5 min,
//    7th and 8th 15 min, from the 9th on 1 h. A correct code clears the counters.
//  - services' PasscodeAuth (Tessera.Services, spec 3.6): when that singleton exists, LockAuth
//    forwards every property and call to it (same API, one counter shared with Settings);
//    `setDelegate` is the hook, `delegated` tells which path is live.
class LockAuth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Whether unlocking asks for a passcode. Real mode: lockscreen.conf
    // [lock] passcode=true (and the PAM backend must be usable). Mock: false
    // unless TESSERA_MOCK_PASSCODE=1; tests and tessera-shot may assign it.
    Q_PROPERTY(bool passcodeSet READ passcodeSet WRITE setPasscodeSet NOTIFY passcodeSetChanged)
    Q_PROPERTY(QString backend READ backend NOTIFY passcodeSetChanged) // "mock" | "pam" | "unavailable"
    // True when the user asked for a passcode but the backend cannot enforce it
    // (no PAM service / libpam): settings UIs should warn, the device is NOT locked by code.
    Q_PROPERTY(bool unavailable READ unavailable NOTIFY passcodeSetChanged)
    Q_PROPERTY(bool degraded READ degraded NOTIFY passcodeSetChanged)
    Q_PROPERTY(QString mockCode READ mockCode CONSTANT)
    // Digits the pad collects in "digits" mode (4 or 6).
    Q_PROPERTY(int digits READ digits NOTIFY formatChanged)
    // "digits" | "custom" (the format in effect, including a choice made for this session).
    Q_PROPERTY(QString kind READ kind NOTIFY formatChanged)
    // False while the format is assumed (nothing stored yet). Writable as a test hook.
    Q_PROPERTY(bool formatKnown READ formatKnown WRITE setFormatKnown NOTIFY formatChanged)
    // The format chosen through "Passcode Options" for this session ("" none, "digits4",
    // "digits6", "custom"); cleared when a correct code teaches the format.
    Q_PROPERTY(QString sessionFormat READ sessionFormat NOTIFY formatChanged)
    // kind == "custom": no auto-submit, an OK key submits, dots grow with input.
    // Writable as a test hook (true = custom for this session, false = back to the stored format).
    Q_PROPERTY(bool variableLength READ variableLength WRITE setVariableLength NOTIFY variableLengthChanged)
    // The legacy pbkdf2 record (settings.json `passcode`, core Passcode) is what unlocks (4.8).
    Q_PROPERTY(bool legacyRecord READ legacyRecord NOTIFY passcodeSetChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY failedAttemptsChanged)
    Q_PROPERTY(bool lockedOut READ lockedOut NOTIFY lockoutChanged)
    Q_PROPERTY(int lockoutRemaining READ lockoutRemaining NOTIFY lockoutChanged) // seconds
    // Test hook: scales lockout durations (1 = real).
    Q_PROPERTY(qreal lockoutScale READ lockoutScale WRITE setLockoutScale NOTIFY lockoutChanged)
    // True while services' PasscodeAuth answers (see setDelegate).
    Q_PROPERTY(bool delegated READ delegated NOTIFY passcodeSetChanged)

public:
    static LockAuth *instance();
    static LockAuth *create(QQmlEngine *, QJSEngine *);

    bool passcodeSet() const;
    void setPasscodeSet(bool on);
    QString backend() const;
    bool unavailable() const { return backend() == QLatin1String("unavailable"); }
    bool degraded() const;
    QString mockCode() const { return QStringLiteral("123456"); }
    // Length of the code the pad collects: the shared passcode record's when there is one,
    // else the stored / chosen / assumed format's (4 or 6).
    int digits() const;
    QString kind() const;
    bool formatKnown() const;
    void setFormatKnown(bool known);
    QString sessionFormat() const { return m_session; }
    bool variableLength() const;
    // True while the device passcode set through Settings / the setup assistant (the shared `passcode`
    // record in settings.json, core `Passcode`) is what unlocks: it takes over from PAM / mock.
    static bool recordSet();
    bool legacyRecord() const { return recordSet(); }
    void setVariableLength(bool on);
    bool busy() const;
    int failedAttempts() const;
    bool lockedOut() const;
    int lockoutRemaining() const;
    qreal lockoutScale() const;
    void setLockoutScale(qreal s);
    bool delegated() const { return !m_delegate.isNull(); }

    // Milliseconds left of a persisted lockout. Pure (no clock access) so it can be
    // unit-tested. Same boot: the saved end on CLOCK_BOOTTIME, clamped to the step
    // for `failed` so no corrupt value can extend it. A different boot (boottime
    // restarted, wall clock untrusted): the full step again, never the wall clock.
    static qint64 restoredRemainingMs(int failed, qreal scale, const QString &savedBootId,
                                      const QString &currentBootId, qint64 savedEndMs, qint64 nowMs);
    // Test hook: replace the monotonic clock (ms). nullptr restores CLOCK_BOOTTIME.
    static void setClockForTesting(qint64 (*clock)());

    // Seconds of delay imposed after the n-th consecutive failure (0 = none): 4.6.
    Q_INVOKABLE static int lockoutSecondsFor(int failures);
    /// Startup value of passcodeSet: the configured value if present, else on when the PAM backend works.
    static bool initialPasscodeSet(const QString &backend, const QVariant &configured);
    // The stored format value for a correct code of this length (4.1): 4 or 6 digits -> digits,
    // anything else -> custom. {"kind","length","learned":true}.
    static QVariantMap formatForLength(int length);
    // Check a code; the result arrives through `verified(ok)`. Ignored while
    // busy or locked out.
    Q_INVOKABLE void verify(const QString &code);
    // Forget failures and lockout. Only a correct code does this in production
    // (locking the screen must NOT clear a lockout); also a test hook.
    Q_INVOKABLE void reset();
    // After a correct code while the format is not known: store its format (only the length).
    Q_INVOKABLE void learnFormat(const QString &code);
    // "Passcode Options": use this format for the rest of the session ("digits", 4 | 6) or
    // ("custom"). Does not store anything.
    Q_INVOKABLE void chooseFormat(const QString &kind, int length = 6);
    Q_INVOKABLE void clearSessionFormat();

    // Forward everything to services' PasscodeAuth (nullptr = own backend). Public for tests.
    void setDelegate(QObject *delegate);

    // PAM conversation (public so it can be unit-tested with a stub message
    // list). `data` is a const QByteArray* holding the secret. Answers
    // password/echo prompts, ignores info/error text, fails on anything else.
    static int pamConverse(int n, const struct pam_message **msg, struct pam_response **resp, void *data);
    // PAM_FAIL_DELAY callback: no delay (Tessera has its own escalation, 4.2).
    static void pamNoDelay(int retval, unsigned usecDelay, void *appdata);

Q_SIGNALS:
    void passcodeSetChanged();
    void busyChanged();
    void failedAttemptsChanged();
    void lockoutChanged();
    void variableLengthChanged();
    void formatChanged();
    void verified(bool ok);

private Q_SLOTS:
    void onDelegateChanged();
    void onDelegateVerified(bool ok);

private:
    explicit LockAuth(QObject *parent = nullptr);
    void finish(bool ok);
    void loadState();
    void saveState() const;
    void loadFormat();
    void emitFormat();
    static bool pamCheck(const QString &user, const QString &code);

    QString m_backend;
    bool m_passcodeSet = false;
    bool m_busy = false;
    int m_failed = 0;
    qreal m_lockoutScale = 1.0;
    // Stored format (own backend): kind, digits, known.
    QString m_kind = QStringLiteral("digits");
    int m_digits = 6;
    bool m_known = false;
    // Session override: "" | "digits4" | "digits6" | "custom".
    QString m_session;
    // Test hook: formatKnown forced false while a delegate reports true.
    bool m_forceUnknown = false;
    qint64 m_lockoutEndMs = 0; // monotonic (CLOCK_BOOTTIME) ms; 0 = none
    QTimer m_tick;
    QPointer<QObject> m_delegate;
    QList<QMetaObject::Connection> m_delegateConns;
};
