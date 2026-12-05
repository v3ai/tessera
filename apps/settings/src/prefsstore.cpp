// SPDX-License-Identifier: GPL-3.0-or-later
#include "prefsstore.h"

#include "kitdevice.h"

#include "common.h"

#include <QDir>
#include <QJSEngine>
#include <QFile>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QDebug>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>

PrefsStore *PrefsStore::instance()
{
    static PrefsStore *s = new PrefsStore;
    return s;
}

PrefsStore *PrefsStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

PrefsStore::PrefsStore(QObject *parent)
    : QObject(parent)
{
    m_dir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/tessera");
    m_memoryOnly = settingsapp::mockMode();
    reloadWatches();
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
        reloadWatches();
        bump();
    });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        reloadWatches();
        bump();
    });
}

void PrefsStore::bump()
{
    ++m_revision;
    Q_EMIT changed();
}

void PrefsStore::setConfigDir(const QString &dir)
{
    if (dir == m_dir)
        return;
    m_dir = dir;
    reloadWatches();
    Q_EMIT configDirChanged();
    bump();
}

void PrefsStore::setMemoryOnly(bool on)
{
    if (on == m_memoryOnly)
        return;
    m_memoryOnly = on;
    reloadWatches();
    Q_EMIT configDirChanged();
    bump();
}

void PrefsStore::reloadWatches()
{
    const QStringList old = m_watcher.files() + m_watcher.directories();
    if (!old.isEmpty())
        m_watcher.removePaths(old);
    if (m_memoryOnly)
        return;
    if (QDir(m_dir).exists())
        m_watcher.addPath(m_dir);
    for (const QString &f : {settingsPath(), shellConfPath(), wallpaperIniPath()})
        if (QFile::exists(f))
            m_watcher.addPath(f);
}

QString PrefsStore::settingsPath() const { return m_dir + QStringLiteral("/settings.json"); }
QString PrefsStore::shellConfPath() const { return m_dir + QStringLiteral("/shell.conf"); }
QString PrefsStore::wallpaperIniPath() const { return m_dir + QStringLiteral("/wallpaper.ini"); }

// A missing file is an empty document (ok). A file that exists but cannot be opened or parsed is NOT:
// ok=false, and every writer refuses to write, as the core SettingsStore does, so the passcode record
// and the rest survive until the file parses again.
QJsonObject PrefsStore::readFile(bool *ok) const
{
    if (ok)
        *ok = true;
    if (m_memoryOnly)
        return m_mem;
    QFile f(settingsPath());
    if (!f.exists())
        return {};
    auto fail = [&](const QString &why) {
        if (ok)
            *ok = false;
        qWarning().noquote() << "settings.json" << why << "- leaving it untouched";
        return QJsonObject();
    };
    if (!f.open(QIODevice::ReadOnly))
        return fail(QStringLiteral("cannot be read"));
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return fail(QStringLiteral("cannot be parsed"));
    return doc.object();
}

QJsonObject PrefsStore::document() const { return readFile(); }

bool PrefsStore::writeFile(const QJsonObject &root)
{
    if (m_memoryOnly) {
        m_mem = root;
        bump();
        return true;
    }
    QDir().mkpath(m_dir);
    QSaveFile f(settingsPath());
    f.setDirectWriteFallback(false);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    const bool ok = f.commit();
    QFile::setPermissions(settingsPath(), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    reloadWatches();
    bump();
    return ok;
}

QVariant PrefsStore::value(const QString &key, const QVariant &givenFallback, const QVariant &) const
{
    // A key nobody stored shows what the shell uses: the performance tier's default when it has one.
    const QVariant tierDefault = KitDevice::tierDefault(key);
    const QVariant fallback = tierDefault.isValid() ? tierDefault : givenFallback;
    const QStringList path = key.split(QLatin1Char('.'));
    QJsonValue v = readFile();
    for (const QString &seg : path) {
        if (!v.isObject())
            return fallback;
        v = v.toObject().value(seg);
    }
    if (v.isUndefined() || v.isNull())
        return fallback;
    return v.toVariant();
}

static QJsonObject setPath(QJsonObject obj, const QStringList &path, int i, const QJsonValue &v)
{
    const QString &seg = path.at(i);
    if (i == path.size() - 1) {
        obj[seg] = v;
        return obj;
    }
    obj[seg] = setPath(obj.value(seg).toObject(), path, i + 1, v);
    return obj;
}

static QJsonObject removePath(QJsonObject obj, const QStringList &path, int i)
{
    const QString &seg = path.at(i);
    if (i == path.size() - 1) {
        obj.remove(seg);
        return obj;
    }
    if (obj.value(seg).isObject())
        obj[seg] = removePath(obj.value(seg).toObject(), path, i + 1);
    return obj;
}

bool PrefsStore::setValue(const QString &key, const QVariant &v)
{
    // Re-read first: another writer (the shell, setup) may have changed other keys since we last looked.
    bool ok = false;
    const QJsonObject root = readFile(&ok);
    if (!ok)
        return false;
    return writeFile(setPath(root, key.split(QLatin1Char('.')), 0, QJsonValue::fromVariant(v)));
}

void PrefsStore::remove(const QString &key)
{
    bool ok = false;
    const QJsonObject root = readFile(&ok);
    if (ok)
        writeFile(removePath(root, key.split(QLatin1Char('.')), 0));
}

bool PrefsStore::writeTopLevel(const QString &key, const QJsonObject &obj)
{
    bool ok = false;
    QJsonObject root = readFile(&ok);
    if (!ok)
        return false;
    root[key] = obj;
    return writeFile(root);
}

bool PrefsStore::removeTopLevel(const QString &key)
{
    bool ok = false;
    QJsonObject root = readFile(&ok);
    if (!ok)
        return false;
    root.remove(key);
    return writeFile(root);
}

QVariant PrefsStore::shellValue(const QString &key, const QVariant &givenFallback, const QVariant &) const
{
    const QVariant tierDefault = KitDevice::tierDefault(key);
    const QVariant fallback = tierDefault.isValid() ? tierDefault : givenFallback;
    if (m_memoryOnly)
        return m_memShell.value(key, fallback);
    QSettings s(shellConfPath(), QSettings::IniFormat);
    return s.value(key, fallback);
}

bool PrefsStore::shellBool(const QString &key, bool fallback, const QVariant &) const
{
    const QVariant v = shellValue(key); // the tier default when the file has no value
    if (!v.isValid())
        return fallback;
    if (v.typeId() == QMetaType::Bool)
        return v.toBool();
    const QString s = v.toString().toLower();
    return s == QLatin1String("true") || s == QLatin1String("1");
}

void PrefsStore::setShellValue(const QString &key, const QVariant &v)
{
    if (m_memoryOnly) {
        m_memShell.insert(key, v);
        bump();
        return;
    }
    QDir().mkpath(m_dir);
    {
        QSettings s(shellConfPath(), QSettings::IniFormat);
        s.setValue(key, v);
        s.sync();
    }
    reloadWatches();
    bump();
}

QString PrefsStore::wallpaperId(const QString &variant, const QVariant &) const
{
    const QString fallback = QStringLiteral("dusk");
    if (m_memoryOnly)
        return m_memShell.value(QStringLiteral("wallpaper.") + variant, fallback).toString();
    QSettings s(wallpaperIniPath(), QSettings::IniFormat);
    return s.value(variant, fallback).toString();
}

void PrefsStore::setWallpaper(const QString &variant, const QString &id)
{
    const QStringList variants = variant == QLatin1String("both")
        ? QStringList{QStringLiteral("home"), QStringLiteral("lock")}
        : QStringList{variant};
    for (const QString &v : variants) {
        if (m_memoryOnly) {
            m_memShell.insert(QStringLiteral("wallpaper.") + v, id);
        } else {
            QDir().mkpath(m_dir);
            QSettings s(wallpaperIniPath(), QSettings::IniFormat);
            s.setValue(v, id);
            s.sync();
        }
        setValue(QStringLiteral("wallpaper.") + v, id);
    }
    reloadWatches();
    bump();
}

QString PrefsStore::previewsModeFrom(const QVariant &stored)
{
    if (stored.typeId() == QMetaType::Bool)
        return stored.toBool() ? QStringLiteral("always") : QStringLiteral("never");
    const QString s = stored.toString();
    if (s == QLatin1String("unlocked") || s == QLatin1String("never"))
        return s;
    return QStringLiteral("always");             // missing or unknown: the default
}

QString PrefsStore::previewsMode(const QVariant &) const
{
    return previewsModeFrom(value(QStringLiteral("notifications.previews")));
}

bool PrefsStore::setPreviewsMode(const QString &mode)
{
    if (mode != QLatin1String("always") && mode != QLatin1String("unlocked") && mode != QLatin1String("never"))
        return false;
    return setValue(QStringLiteral("notifications.previews"), mode);
}

