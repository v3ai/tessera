// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Module-local store of the first-run assistant: language, region,
// appearance choice and the lock passcode, kept in <configDir>/settings.json
// (keys of other writers in that file are preserved).
//
//   { "setup":    { "language": "en", "region": "DE", "appearance": "auto", "complete": true },
//     "passcode": { "algo": "pbkdf2-sha256", "iterations": N, "salt": hex, "hash": hex, "length": 6 } }
//
// The passcode is only ever stored salted and iterated-hashed. Lock screens
// verify with SetupStore::verifyAt(path, code) until a shared service exists
// (docs/core-requests/setup.md).
//
// `path` defaults to the config file, or to "" (memory only) in an ephemeral
// session. Setting a path explicitly always persists there.
class SetupStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(QString region READ region WRITE setRegion NOTIFY regionChanged)
    Q_PROPERTY(QString appearance READ appearance WRITE setAppearance NOTIFY appearanceChanged) // light|dark|auto
    Q_PROPERTY(bool complete READ complete WRITE setComplete NOTIFY completeChanged)
    Q_PROPERTY(bool passcodeSet READ passcodeSet NOTIFY passcodeSetChanged)
    Q_PROPERTY(QVariantList languages READ languages CONSTANT) // [{code, name}] native names
    Q_PROPERTY(QVariantList regions READ regions CONSTANT)     // [{code, name}]

public:
    explicit SetupStore(QObject *parent = nullptr);

    QString path() const { return m_path; }
    void setPath(const QString &p);
    QString language() const { return m_language; }
    void setLanguage(const QString &v);
    QString region() const { return m_region; }
    void setRegion(const QString &v);
    QString appearance() const { return m_appearance; }
    void setAppearance(const QString &v);
    bool complete() const { return m_complete; }
    void setComplete(bool v);
    bool passcodeSet() const { return m_passcodeSet; }
    QVariantList languages() const;
    QVariantList regions() const;

    // Stores a 6 digit passcode. False (nothing stored) for any other input.
    Q_INVOKABLE bool setPasscode(const QString &code);
    Q_INVOKABLE bool verifyPasscode(const QString &code) const;
    Q_INVOKABLE void clearPasscode();
    Q_INVOKABLE void reload();

    // Verify against the settings file at `path` (for other modules/tests).
    Q_INVOKABLE static bool verifyAt(const QString &path, const QString &code);

Q_SIGNALS:
    void pathChanged();
    void languageChanged();
    void regionChanged();
    void appearanceChanged();
    void completeChanged();
    void passcodeSetChanged();

private:
    void save();
    QString m_path;
    QString m_language = QStringLiteral("en");
    QString m_region = QStringLiteral("US");
    QString m_appearance = QStringLiteral("light");
    bool m_complete = false;
    bool m_passcodeSet = false;
    QByteArray m_salt, m_hash;
    int m_iterations = 0;
    QString m_algo = QStringLiteral("pbkdf2-sha256");
};
