// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The shell's preference files, seen from an app that cannot link the compositor core.
//
//   settings.json   shared key/value store (dotted keys, mode 0600). Every write re-reads the file and
//                   patches only the written key, so the shell's own keys survive; the shell watches it.
//   shell.conf      INI of ShellState (darkMode, appearanceMode, doNotDisturb, lowPowerMode, reduceMotion)
//   wallpaper.ini   INI of WallpaperStore (home, lock)
//
// In mock mode (or after setMemoryOnly(true)) nothing touches the disk: values live in memory.
class PrefsStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(QString configDir READ configDir WRITE setConfigDir NOTIFY configDirChanged)
    Q_PROPERTY(bool memoryOnly READ memoryOnly WRITE setMemoryOnly NOTIFY configDirChanged)

public:
    // The one the app and the QML singleton share. (No public default constructor: QML would use it
    // for the singleton instead of create() and end up with a second store.)
    static PrefsStore *instance();
    // A private store for tests (own directory, own memory).
    struct Standalone {};
    explicit PrefsStore(Standalone, QObject *parent = nullptr) : PrefsStore(parent) {}
    static PrefsStore *create(QQmlEngine *, QJSEngine *);

    int revision() const { return m_revision; }
    QString configDir() const { return m_dir; }
    void setConfigDir(const QString &dir);
    bool memoryOnly() const { return m_memoryOnly; }
    void setMemoryOnly(bool on);

    // settings.json, dotted keys ("display.autoLock").
    // `dependency` is ignored: pass PrefsStore.revision there so a QML binding re-evaluates on every change
    // (an unused `(PrefsStore.revision, ...)` comma expression is optimised away by the QML compiler).
    Q_INVOKABLE QVariant value(const QString &key, const QVariant &fallback = QVariant(), const QVariant &dependency = QVariant()) const;
    Q_INVOKABLE bool setValue(const QString &key, const QVariant &v);
    Q_INVOKABLE void remove(const QString &key);
    // notifications.previews as "always" | "unlocked" | "never". Older files store a bool there
    // (true -> "always", false -> "never"); it is read as such and replaced by the string on the next write.
    Q_INVOKABLE QString previewsMode(const QVariant &dependency = QVariant()) const;
    Q_INVOKABLE bool setPreviewsMode(const QString &mode);
    static QString previewsModeFrom(const QVariant &stored);
    QJsonObject document() const;

    // shell.conf / wallpaper.ini (flat keys). Bools are written as true/false.
    Q_INVOKABLE QVariant shellValue(const QString &key, const QVariant &fallback = QVariant(), const QVariant &dependency = QVariant()) const;
    // Bool view of a shell.conf key (INI stores bools as text).
    Q_INVOKABLE bool shellBool(const QString &key, bool fallback = false, const QVariant &dependency = QVariant()) const;
    Q_INVOKABLE void setShellValue(const QString &key, const QVariant &v);
    Q_INVOKABLE QString wallpaperId(const QString &variant, const QVariant &dependency = QVariant()) const;
    // variant: "home", "lock" or "both"; also recorded as wallpaper.home / wallpaper.lock in settings.json.
    Q_INVOKABLE void setWallpaper(const QString &variant, const QString &id);

    QString settingsPath() const;
    QString shellConfPath() const;
    QString wallpaperIniPath() const;

    // Shared by PasscodeStore: write a whole top-level object (re-reading the file first).
    bool writeTopLevel(const QString &key, const QJsonObject &obj);
    bool removeTopLevel(const QString &key);

Q_SIGNALS:
    void changed();
    void configDirChanged();

private:
    explicit PrefsStore(QObject *parent = nullptr);
    QJsonObject readFile(bool *ok = nullptr) const;
    bool writeFile(const QJsonObject &root);
    void reloadWatches();
    void bump();

    QString m_dir;
    bool m_memoryOnly = false;
    QJsonObject m_mem;                       // the document in memory-only mode
    QHash<QString, QVariant> m_memShell;     // shell.conf / wallpaper.ini in memory-only mode
    QFileSystemWatcher m_watcher;
    int m_revision = 0;
};
