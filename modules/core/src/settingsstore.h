// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QList>
#include <QTimer>
#include <QObject>
#include <QStringList>
#include <QVariant>
#include <QVariantMap>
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
// Other writers: every save is a read-modify-write of just the changed key path onto a
// fresh copy of the file, so sections written by someone else (SetupStore, another
// process) survive; the file is watched and external edits are picked up (changed(key)
// per top-level section). A file that does not parse is never overwritten: the store
// stays memory-only (warning logged) until a later read parses again.
//
// Convention: use "<module>.<name>"; the top-level key "passcode" belongs to Passcode.
// PITFALL: '.' separates path segments, so ids that contain dots (app ids, desktop ids)
// must NOT be used as a segment of a dotted key: they would create nested objects.
// Store such maps whole under one key, or use valueAt()/setValueAt() with a path list.
// QML bindings: read `SettingsStore.revision` in the binding to refresh on any change.
class SettingsStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(bool persistent READ persistent NOTIFY pathChanged)
    // Bumped on every change (including external reloads).
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    static SettingsStore *instance();
    static SettingsStore *create(QQmlEngine *, QJSEngine *);

    QString path() const { return m_path; }
    // Re-targets the store (tests, tools). An empty path makes it memory only.
    void setPath(const QString &path);
    bool persistent() const { return !m_path.isEmpty(); }

    // The stored value; without one the device default (setDefaults), else defaultValue.
    Q_INVOKABLE QVariant value(const QString &key, const QVariant &defaultValue = QVariant()) const;
    // Device defaults (DeviceCapabilities: the performance tier's values from assets/tiers.json). They
    // never write the file: a key the user set keeps its value. Keys without a '.' are ignored here.
    void setDefaults(const QVariantMap &defaults);
    QVariantMap defaults() const { return m_defaults; }
    // The default a key has on this device when nobody stored it (fallback when there is none).
    Q_INVOKABLE QVariant defaultValue(const QString &key, const QVariant &fallback = QVariant()) const;
    Q_INVOKABLE bool contains(const QString &key) const;
    // Returns false when the file could not be written (the in-memory value is still set).
    // deferred = persist after a short delay (2 s, flushed on exit) instead of right now: for
    // frequently written, non-critical data such as launch usage. The in-memory value is set at once.
    Q_INVOKABLE bool setValue(const QString &key, const QVariant &value, bool deferred = false);
    // Path-list variants: each element is one literal segment (may contain dots).
    Q_INVOKABLE QVariant valueAt(const QStringList &path, const QVariant &defaultValue = QVariant()) const;
    Q_INVOKABLE bool setValueAt(const QStringList &path, const QVariant &value, bool deferred = false);
    // Write pending deferred values now.
    Q_INVOKABLE void flush();
    Q_INVOKABLE void remove(const QString &key);
    // Immediate children of a dotted key ("" = top level).
    Q_INVOKABLE QStringList keys(const QString &group = QString()) const;
    // Re-read the file (another process or module changed it). Emits changed("").
    Q_INVOKABLE void reload();
    int revision() const { return m_revision; }

    // Raw access for C++ users (Passcode).
    QJsonObject document() const { return m_root; }

Q_SIGNALS:
    void pathChanged();
    // `key` is the dotted key that was written/removed (or "" after reload()).
    void changed(const QString &key);
    void revisionChanged();

private:
    explicit SettingsStore(QObject *parent = nullptr);
    struct Pending {
        QStringList parts;
        QJsonValue value; // Undefined = remove
    };
    bool write(const QStringList &parts, const QJsonValue &value, bool deferred);
    // Read the file. ok=false when it exists but does not parse to an object.
    QJsonObject readFile(bool *ok) const;
    bool persist();
    void onExternalChange();
    void rewatch();
    void bump();

    QString m_path;
    QJsonObject m_root;
    QVariantMap m_defaults;
    QList<Pending> m_pending;
    QTimer *m_flushTimer = nullptr;
    QFileSystemWatcher *m_watcher = nullptr;
    bool m_corrupt = false;
    int m_revision = 0;
};
