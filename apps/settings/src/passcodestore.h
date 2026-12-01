// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The device passcode record, written in exactly the shell's format (modules/core Passcode):
//   settings.json  "passcode": {"algo":"pbkdf2-sha256","iterations":100000,"salt":"<hex>","hash":"<hex>","length":6}
// PBKDF2-HMAC-SHA256, 16 byte random salt, 32 byte key, digits only, 4 to 12 long. The legacy
// "sha256-iter" record still verifies. Only the "passcode" key is touched (see PrefsStore).
//
// verify() runs the key derivation on a worker thread and answers with verified(ok). After 5 wrong
// codes in a row it refuses attempts for 30 s, then 60 s, then 5 min, like the lock screen. The counter and
// the deadline (wall clock) are kept in settings.json under "passcodeBackoff", so relaunching Settings does
// not reset them.
class PasscodeStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool isSet READ isSet NOTIFY changed)
    Q_PROPERTY(int length READ length NOTIFY changed)
    Q_PROPERTY(int retryAfter READ retryAfter NOTIFY retryAfterChanged)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY retryAfterChanged)

public:
    static PasscodeStore *instance();
    static PasscodeStore *create(QQmlEngine *, QJSEngine *);

    bool isSet() const;
    int length() const;
    int retryAfter() const;
    int failedAttempts() const { return m_failed; }

    Q_INVOKABLE bool validCode(const QString &code) const;
    Q_INVOKABLE bool set(const QString &code);
    // Key derivation on a worker thread (100k PBKDF2 rounds would stall the UI); answers with setFinished(ok).
    Q_INVOKABLE void setAsync(const QString &code);
    Q_INVOKABLE void verify(const QString &code);
    // Synchronous (tests, tools): same check and back-off.
    Q_INVOKABLE bool verifySync(const QString &code);
    Q_INVOKABLE void clear();
    // Re-read the persisted counter and deadline (done once at start-up; tests use it to emulate a relaunch).
    void reloadBackoff();

    // The pure part, usable without a store: derive the record / check a record.
    static QJsonObject makeRecord(const QString &code, const QByteArray &salt = QByteArray());
    static bool checkRecord(const QJsonObject &record, const QString &code);

Q_SIGNALS:
    void changed();
    void retryAfterChanged();
    void verified(bool ok);
    void setFinished(bool ok);

private:
    explicit PasscodeStore(QObject *parent = nullptr);
    void applyResult(bool ok);
    void saveBackoff();
    bool store(const QJsonObject &record);

    int m_failed = 0;
    qint64 m_lockedUntilMs = 0;   // wall clock, ms since the epoch (0 = not locked)
    bool m_busy = false;
};
