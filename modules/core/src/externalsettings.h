// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QTemporaryDir>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Test bench for "the Settings app changed a preference": plays the role of that other process.
//
// begin() points the real SettingsStore and ShellState at files in a fresh temporary directory (the
// stores stay the production ones, with their file watchers); the write*() calls then edit those files
// directly, as the Settings app's PrefsStore does (read the file, patch one key, replace it atomically),
// without telling the in-process singletons. Tests assert that the shell reacts through its watchers.
// end() restores the ephemeral, memory-only configuration.
class ExternalSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString dir READ dir NOTIFY activeChanged)
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    static ExternalSettings *instance();
    static ExternalSettings *create(QQmlEngine *, QJSEngine *);

    QString dir() const { return m_dir ? m_dir->path() : QString(); }
    bool active() const { return m_dir != nullptr; }

    Q_INVOKABLE bool begin();
    Q_INVOKABLE void end();
    // settings.json, dotted key; `null`/undefined removes it.
    Q_INVOKABLE bool writeJson(const QString &key, const QVariant &value);
    Q_INVOKABLE bool removeJson(const QString &key);
    // shell.conf (INI, flat keys).
    Q_INVOKABLE bool writeShellConf(const QString &key, const QVariant &value);
    // wallpaper.ini (what older Settings builds wrote).
    Q_INVOKABLE bool writeWallpaperIni(const QString &key, const QString &value);
    // Raw file content, to check what the shell wrote back.
    Q_INVOKABLE QVariant readJson(const QString &key, const QVariant &fallback = QVariant()) const;
    Q_INVOKABLE QVariant readShellConf(const QString &key, const QVariant &fallback = QVariant()) const;

Q_SIGNALS:
    void activeChanged();

private:
    ExternalSettings() = default;
    QTemporaryDir *m_dir = nullptr;
    QString m_oldStorePath;
    QString m_oldConfPath;
};
