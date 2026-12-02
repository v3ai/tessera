// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QProcess;
class QQmlEngine;
class QJSEngine;
struct pam_message;
struct pam_response;

// The lock code (docs/specs/biometrics.md part B, 3.6): it is the Unix account password of the user
// running the shell, checked through PAM service "tessera" on a worker thread.
//
//  - backend "pam" (libpam + /etc/pam.d/tessera), "mock" (code 123456 in memory, TESSERA_MOCK) or
//    "unavailable" (never locks anybody out: passcodeSet reads false)
//  - legacy pbkdf2 record (settings.json "passcode", core Passcode) takes precedence while it exists
//    (4.8); changeCode() deletes it after a successful change
//  - format (4.1): settings.json "passcodeFormat" = {"kind":"digits","length":4|6} or
//    {"kind":"custom"} (+ "learned":true). Never the code. Unknown -> assumed digits/6
//  - escalating delays (4.6) shared by the lock screen and Settings: 5 failures 1 min, 6: 5 min,
//    7-8: 15 min, 9+: 1 h. Persisted in auth-state.json on CLOCK_BOOTTIME + boot id
//  - changeCode(old, new, kind) runs the setuid helper tessera-chauthtok (4.5)
//
// LockAuth (lockscreen) forwards to this object and keeps its own QML API.
class PasscodeAuth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged) // "mock" | "pam" | "unavailable"
    // Whether unlocking asks for the code (settings.json "passcodeEnabled"; migrated once from
    // lockscreen.conf [lock] passcode). True while a legacy record exists. Writable (tests, LockAuth).
    Q_PROPERTY(bool passcodeSet READ passcodeSet WRITE setPasscodeSet NOTIFY passcodeSetChanged)
    Q_PROPERTY(bool passcodeEnabled READ passcodeEnabled NOTIFY passcodeSetChanged)
    Q_PROPERTY(bool unavailable READ unavailable NOTIFY backendChanged)
    // The user wants a passcode but the backend cannot enforce it (no PAM): Settings warns.
    Q_PROPERTY(bool degraded READ degraded NOTIFY passcodeSetChanged)
    Q_PROPERTY(bool legacyRecord READ legacyRecord NOTIFY formatChanged)
    Q_PROPERTY(QString kind READ kind NOTIFY formatChanged)              // "digits" | "custom"
    Q_PROPERTY(int digits READ digits NOTIFY formatChanged)              // 4 or 6 (6 when unknown)
    Q_PROPERTY(bool formatKnown READ formatKnown NOTIFY formatChanged)   // false = assumed digits/6
    // kind === "custom" (OK key on the pad). Writable test hook: a session format override.
    Q_PROPERTY(bool variableLength READ variableLength WRITE setVariableLength NOTIFY formatChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY failedAttemptsChanged)
    Q_PROPERTY(bool lockedOut READ lockedOut NOTIFY lockoutChanged)
    Q_PROPERTY(int lockoutRemaining READ lockoutRemaining NOTIFY lockoutChanged) // seconds
    // Test hook: scales delays (1 = real).
    Q_PROPERTY(qreal lockoutScale READ lockoutScale WRITE setLockoutScale NOTIFY lockoutChanged)
    Q_PROPERTY(QString mockCode READ mockCode NOTIFY mockCodeChanged)

public:
    static PasscodeAuth *instance();
    static PasscodeAuth *create(QQmlEngine *, QJSEngine *);

    QString backend() const { return m_backend; }
    bool unavailable() const { return m_backend == QLatin1String("unavailable"); }
    bool passcodeSet() const;
    bool passcodeEnabled() const { return m_enabled; }
    void setPasscodeSet(bool on);
    bool degraded() const { return m_enabled && unavailable() && !legacyRecord(); }
    bool legacyRecord() const;
    QString kind() const;
    int digits() const;
    bool formatKnown() const;
    bool variableLength() const { return kind() == QLatin1String("custom"); }
    void setVariableLength(bool on);
    bool busy() const { return m_busy; }
    int failedAttempts() const { return m_failed; }
    bool lockedOut() const;
    int lockoutRemaining() const;
    qreal lockoutScale() const { return m_lockoutScale; }
    void setLockoutScale(qreal s);
    QString mockCode() const { return m_mockCode; }

    // Seconds of delay after the n-th consecutive failure (0 = none): 0,0,0,0,60,300,900,900,3600...
    Q_INVOKABLE static int lockoutSecondsFor(int failures);
    // Remaining delay after a restart. Same boot: the saved end, clamped to the step. Another boot
    // (CLOCK_BOOTTIME restarted, the wall clock is never trusted): the full step again.
    static qint64 restoredRemainingMs(int failed, qreal scale, const QString &savedBootId,
                                      const QString &currentBootId, qint64 savedEndMs, qint64 nowMs);
    // Startup value of passcodeEnabled: the configured value if any, else on when PAM works.
    static bool initialEnabled(const QString &backend, const QVariant &configured);

    // Check a code; the answer arrives through verified(ok). Ignored while busy or delayed.
    Q_INVOKABLE void verify(const QString &code);
    // Same, with a per-call answer (Auth1). The callback runs on the GUI thread; `ran` is false
    // when nothing was checked (busy or delayed: ok is false then and no attempt is counted).
    void verifyWith(const QString &code, std::function<void(bool ok, bool ran)> done);
    // Change the code (= account password) and store the format. `kind`: "digits" (4 or 6 digits)
    // or "custom" (4..32 digits). Answer: changeFinished(ok, error) with error "" | "wrongOld" |
    // "delayed" | "invalidNew" | "rejected" | "helperMissing" | "system" | "busy".
    Q_INVOKABLE void changeCode(const QString &oldCode, const QString &newCode, const QString &kind);
    void changeCodeWith(const QString &oldCode, const QString &newCode, const QString &kind,
                        std::function<void(bool ok, const QString &error)> done);
    // After a correct code while the format is not known: store the format of `code` (only its
    // length: 4 or 6 -> digits, anything else -> custom, "learned": true).
    Q_INVOKABLE void learnFormat(const QString &code);
    // The pad's "Passcode Options" sheet: use this format for this session (not stored).
    // kind "digits" + length 4|6, or "custom". An empty kind drops the override.
    Q_INVOKABLE void setSessionFormat(const QString &kind, int length = 6);
    // Test hook: forget the stored format (back to assumed digits/6).
    Q_INVOKABLE void clearFormat();
    // Forget failures and delays. Only a correct code does this in production; also a test hook.
    Q_INVOKABLE void reset();
    // Validation of a new code for `kind` (4.5 step 1).
    static bool validNewCode(const QString &code, const QString &kind);

    // Where the helper lives: $TESSERA_CHAUTHTOK, else <libexecdir>/tessera/tessera-chauthtok.
    static QString helperPath();
    // Re-read failures and the delay from AuthState (tests, after AuthState::setPath()).
    void reloadState();
    // Tests: a fake helper and a backend without touching PAM. "" restores the defaults.
    void setHelperPathForTesting(const QString &path) { m_helperOverride = path; }
    void setBackendForTesting(const QString &backend);
    // Tests: read the PAM service "tessera" from this directory instead of /etc/pam.d ("" = the
    // system's). C++ only; ignored without pam_start_confdir (Linux-PAM < 1.4).
    static void setPamConfDirForTesting(const QString &dir);

    // PAM conversation (helpers/pamconv.c, shared with tessera-chauthtok). `data` points at a
    // struct tessera_pam_secrets. Public for tests.
    static int pamConverse(int n, const struct pam_message **msg, struct pam_response **resp, void *data);
    // Installs the no-op PAM_FAIL_DELAY callback on a pam handle (Tessera applies its own delays).
    // Returns false without PAM. Public for tests.
    static bool disablePamFailDelay(void *pamHandle);
    static void *pamFailDelayCallback();

Q_SIGNALS:
    void backendChanged();
    void passcodeSetChanged();
    void formatChanged();
    void busyChanged();
    void failedAttemptsChanged();
    void lockoutChanged();
    void mockCodeChanged();
    void verified(bool ok);
    void changeFinished(bool ok, const QString &error);
    // Anything Auth1 GetState reports changed.
    void stateChanged();

private:
    explicit PasscodeAuth(QObject *parent = nullptr);
    void loadState();
    void saveState();
    void migrate();
    void countFailure();
    void finishVerify(bool ok, const std::function<void(bool, bool)> &done);
    void setBusy(bool b);
    void storeFormat(const QString &kind, int length, bool learned);
    QVariantMap storedFormat() const;
    static bool pamCheck(const QString &user, const QByteArray &code);

    QString m_backend;
    bool m_enabled = false;
    bool m_busy = false;
    int m_failed = 0;
    qreal m_lockoutScale = 1.0;
    qint64 m_lockoutEndMs = 0; // CLOCK_BOOTTIME ms, 0 = none
    QString m_mockCode = QStringLiteral("123456");
    QString m_sessionKind; // "" = none
    int m_sessionLength = 6;
    bool m_formatForgotten = false;
    QString m_helperOverride;
    QPointer<QProcess> m_helper;
    QTimer m_tick;
    QTimer m_endTimer;
    void startTick();
    void stopTick();
};
