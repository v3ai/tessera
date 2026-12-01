// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QImage>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <memory>

class QQmlEngine;
class QJSEngine;

namespace settingsapp {

// What the Face Unlock & Passcode page needs from the shell (docs/specs/biometrics.md 3.3,
// org.tessera.Auth1). Implementations:
//   mock    TESSERA_MOCK=1: in-memory code 123456, scripted enrolment with a generated preview
//   dbus    org.tessera.Auth1 on the session bus (the shell's AuthService)
//   legacy  a shell without Auth1: the old pbkdf2 record through PasscodeStore (no face unlock)
class AuthBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    // GetState keys: passcodeEnabled, passcodeKind, passcodeLength, formatKnown, backend, legacyRecord,
    // failedAttempts, retryAfter, faceAvailable, faceEnrolled, faceEnabled, requireBlink, openOnMatch,
    // faceNeedsReenrol.
    virtual QVariantMap state() const = 0;
    virtual void refresh() {}
    virtual void verifyPasscode(const QString &code) = 0;                                     // -> verified
    virtual void changePasscode(const QString &oldCode, const QString &newCode, const QString &kind) = 0; // -> changeFinished
    virtual void setPasscodeEnabled(const QString &token, bool on) = 0;                       // -> done("passcodeEnabled")
    virtual void setFaceOptions(const QString &token, const QVariantMap &opts) = 0;           // -> done("faceOptions")
    virtual void resetFace(const QString &token) = 0;                                         // -> done("resetFace")
    virtual void enrolBegin(const QString &token) = 0;     // -> enrolStarted(session) or enrolFinished(0, false, reason)
    virtual void enrolNextScan(uint session) = 0;
    virtual void enrolCancel(uint session) = 0;
    virtual void enrolCommit(uint session) = 0;
    // Mock only: override state keys ({"passcodeEnabled": false, ...}), "enrolFail": reason, "code": "...".
    virtual void reset(const QVariantMap &) {}
Q_SIGNALS:
    void stateChanged();
    void verified(bool ok, const QString &token, int retryAfter);
    void changeFinished(bool ok, const QString &error);
    void done(const QString &op, bool ok, const QString &error);
    void enrolStarted(uint session);
    // ticks: 72 bytes, non-zero = lit. guidance: 6.8 codes; "scanComplete" when the scan is finished.
    void enrolProgress(uint session, uint scan, const QByteArray &ticks, const QString &guidance);
    void enrolPreview(uint session, const QByteArray &jpeg);
    void enrolFinished(uint session, bool ok, const QString &reason);
};

std::unique_ptr<AuthBackend> makeMockAuthBackend();
std::unique_ptr<AuthBackend> makeDbusAuthBackend();
std::unique_ptr<AuthBackend> makeLegacyAuthBackend();

} // namespace settingsapp

// QML singleton for PasscodePage, PasscodeSheet and FaceEnrolSheet. Holds the page token (300 s, from a
// correct VerifyPasscode), the live retry countdown and the enrolment state; the latest preview frame is
// served as image://face/preview/<serial> (memory only, dropped when the enrolment ends).
class AuthClient : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY changed)                   // mock | pam | ... | legacy
    Q_PROPERTY(bool passcodeEnabled READ passcodeEnabled NOTIFY changed)
    Q_PROPERTY(QString passcodeKind READ passcodeKind NOTIFY changed)         // digits | custom
    Q_PROPERTY(int passcodeLength READ passcodeLength NOTIFY changed)         // 4 / 6, 0 for custom
    Q_PROPERTY(bool formatKnown READ formatKnown NOTIFY changed)
    Q_PROPERTY(bool legacyRecord READ legacyRecord NOTIFY changed)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY changed)
    Q_PROPERTY(int retryAfter READ retryAfter NOTIFY retryChanged)            // seconds, counts down
    Q_PROPERTY(bool faceAvailable READ faceAvailable NOTIFY changed)
    Q_PROPERTY(bool faceEnrolled READ faceEnrolled NOTIFY changed)
    Q_PROPERTY(bool faceEnabled READ faceEnabled NOTIFY changed)
    Q_PROPERTY(bool requireBlink READ requireBlink NOTIFY changed)
    Q_PROPERTY(bool openOnMatch READ openOnMatch NOTIFY changed)
    Q_PROPERTY(bool faceNeedsReenrol READ faceNeedsReenrol NOTIFY changed)
    // Turning the passcode on asks for the account password first (Auth1); the legacy record does not.
    Q_PROPERTY(bool needsAccountPassword READ needsAccountPassword NOTIFY changed)
    Q_PROPERTY(bool hasToken READ hasToken NOTIFY tokenChanged)
    Q_PROPERTY(QString busy READ busy NOTIFY changed)                         // verify | change | ... | ""
    // Enrolment: idle | starting | scanning | scanDone | committing | done | failed
    Q_PROPERTY(QString enrolState READ enrolState NOTIFY enrolChanged)
    Q_PROPERTY(int enrolScan READ enrolScan NOTIFY enrolChanged)
    Q_PROPERTY(QVariantList enrolTicks READ enrolTicks NOTIFY enrolChanged)   // 72 bools
    Q_PROPERTY(int enrolLit READ enrolLit NOTIFY enrolChanged)
    Q_PROPERTY(QString enrolGuidance READ enrolGuidance NOTIFY enrolChanged)
    Q_PROPERTY(QString enrolError READ enrolError NOTIFY enrolChanged)
    Q_PROPERTY(int previewSerial READ previewSerial NOTIFY previewChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)

public:
    static AuthClient *instance();
    static AuthClient *create(QQmlEngine *engine, QJSEngine *);
    // Tests: a client over explicit backends (fallback = the legacy one, may be null).
    AuthClient(std::unique_ptr<settingsapp::AuthBackend> primary, std::unique_ptr<settingsapp::AuthBackend> fallback,
               QObject *parent = nullptr);
    ~AuthClient() override;

    QString backend() const;
    bool passcodeEnabled() const { return st(QStringLiteral("passcodeEnabled")).toBool(); }
    QString passcodeKind() const;
    int passcodeLength() const;
    bool formatKnown() const { return st(QStringLiteral("formatKnown")).toBool(); }
    bool legacyRecord() const { return st(QStringLiteral("legacyRecord")).toBool(); }
    int failedAttempts() const { return st(QStringLiteral("failedAttempts")).toInt(); }
    int retryAfter() const;
    bool faceAvailable() const { return st(QStringLiteral("faceAvailable")).toBool(); }
    bool faceEnrolled() const { return st(QStringLiteral("faceEnrolled")).toBool(); }
    bool faceEnabled() const { return st(QStringLiteral("faceEnabled")).toBool(); }
    bool requireBlink() const { return st(QStringLiteral("requireBlink")).toBool(); }
    bool openOnMatch() const { return st(QStringLiteral("openOnMatch")).toBool(); }
    bool faceNeedsReenrol() const { return st(QStringLiteral("faceNeedsReenrol")).toBool(); }
    bool needsAccountPassword() const;
    bool hasToken() const;
    QString busy() const { return m_busy; }
    QString enrolState() const { return m_enrolState; }
    int enrolScan() const { return m_enrolScan; }
    QVariantList enrolTicks() const;
    int enrolLit() const;
    QString enrolGuidance() const { return m_guidance; }
    QString enrolError() const { return m_enrolError; }
    int previewSerial() const { return m_previewSerial; }
    QImage preview() const { return m_preview; }
    bool mock() const { return m_mock; }

    // Answers verifyFinished(ok, retryAfter); a correct code stores the page token.
    Q_INVOKABLE void verify(const QString &code);
    // Answers changeFinished(ok, error): wrongOld | delayed | invalidNew | rejected | helperMissing | system.
    Q_INVOKABLE void changeCode(const QString &oldCode, const QString &newCode, const QString &kind);
    // These need the token (except where the spec says otherwise); answer actionFinished(op, ok, error).
    Q_INVOKABLE void setPasscodeEnabled(bool on);
    Q_INVOKABLE void setFaceOption(const QString &key, bool on);
    Q_INVOKABLE void resetFace();
    Q_INVOKABLE void forgetToken();
    // Does this face option change need the passcode first? (turning face unlock off or blink on needs none)
    Q_INVOKABLE bool faceOptionNeedsToken(const QString &key, bool on) const;
    Q_INVOKABLE void refresh();

    Q_INVOKABLE void enrolStart();
    Q_INVOKABLE void enrolContinue();
    Q_INVOKABLE void enrolCancel();
    Q_INVOKABLE void enrolReset();       // back to idle after done / failed

    // Code rules shared by the sheet (and tests): 4..32 digits; "digits" needs exactly 4 or 6.
    Q_INVOKABLE static bool validNewCode(const QString &code, const QString &kind);
    // The spec's weak-code list: all digits equal, ascending / descending runs, a repeated half
    // (147147), repeated pairs (121212).
    Q_INVOKABLE static bool isWeakCode(const QString &code);

    // Mock only (tests, screenshots).
    Q_INVOKABLE void mockReset(const QVariantMap &state = QVariantMap());

Q_SIGNALS:
    void changed();
    void retryChanged();
    void tokenChanged();
    void enrolChanged();
    void previewChanged();
    void verifyFinished(bool ok, int retryAfter);
    void changeFinished(bool ok, const QString &error);
    void actionFinished(const QString &op, bool ok, const QString &error);

private:
    explicit AuthClient(QObject *parent = nullptr);
    void init();
    void hook(settingsapp::AuthBackend *b);
    settingsapp::AuthBackend *active() const;
    QVariant st(const QString &key) const;
    void syncRetry();
    void setEnrolState(const QString &s);
    void clearEnrol();

    std::unique_ptr<settingsapp::AuthBackend> m_primary;
    std::unique_ptr<settingsapp::AuthBackend> m_fallback;
    QString m_token;
    QElapsedTimer m_tokenAge;
    QTimer m_tokenTimer;
    QTimer m_retryTimer;
    qint64 m_retryDeadline = 0;          // ms on m_clock
    QElapsedTimer m_clock;
    QString m_busy;
    bool m_mock = false;

    uint m_session = 0;
    QString m_enrolState = QStringLiteral("idle");
    int m_enrolScan = 0;
    QByteArray m_ticks;
    QString m_guidance;
    QString m_enrolError;
    QImage m_preview;
    int m_previewSerial = 0;
};
