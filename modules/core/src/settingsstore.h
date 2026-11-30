// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QStringList>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Shared key/value store backed by <Session.configDir>/settings.json (mode 0600,
// written atomically). Keys are dotted paths into the JSON document
// ("setup.language", "lock.timeout"); other keys in the file are preserved, so
// modules that still write their own sections (setup) stay compatible.
// Under Session.ephemeral (mock, tests) nothing touches the disk: the document
// lives in memory only.
//
// Convention: use "<module>.<name>"; the top-level key "passcode" belongs to Passcode.
class SettingsStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(bool persistent READ persistent NOTIFY pathChanged)

public:
    static SettingsStore *instance();
    static SettingsStore *create(QQmlEngine *, QJSEngine *);

    QString path() const { return m_path; }
    // Re-targets the store (tests, tools). An empty path makes it memory only.
    void setPath(const QString &path);
    bool persistent() const { return !m_path.isEmpty(); }

    Q_INVOKABLE QVariant value(const QString &key, const QVariant &defaultValue = QVariant()) const;
    Q_INVOKABLE bool contains(const QString &key) const;
    // Returns false when the file could not be written (the in-memory value is still set).
    Q_INVOKABLE bool setValue(const QString &key, const QVariant &value);
    Q_INVOKABLE void remove(const QString &key);
    // Immediate children of a dotted key ("" = top level).
    Q_INVOKABLE QStringList keys(const QString &group = QString()) const;
    // Re-read the file (another process or module changed it).
    Q_INVOKABLE void reload();

    // Raw access for C++ users (Passcode).
    QJsonObject document() const { return m_root; }

Q_SIGNALS:
    void pathChanged();
    // `key` is the dotted key that was written/removed (or "" after reload()).
    void changed(const QString &key);

private:
    explicit SettingsStore(QObject *parent = nullptr);
    bool save();

    QString m_path;
    QJsonObject m_root;
};
