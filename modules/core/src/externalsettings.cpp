// SPDX-License-Identifier: GPL-3.0-or-later
#include "externalsettings.h"

#include "settingsstore.h"
#include "shellstate.h"

#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QJSValue>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSettings>

namespace {
QJsonObject putPath(QJsonObject node, const QStringList &parts, int i, const QJsonValue &value)
{
    if (i == parts.size() - 1) {
        if (value.isUndefined() || value.isNull())
            node.remove(parts.at(i));
        else
            node[parts.at(i)] = value;
        return node;
    }
    node[parts.at(i)] = putPath(node.value(parts.at(i)).toObject(), parts, i + 1, value);
    return node;
}
} // namespace

ExternalSettings *ExternalSettings::instance()
{
    static ExternalSettings *s = new ExternalSettings;
    return s;
}

ExternalSettings *ExternalSettings::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

bool ExternalSettings::begin()
{
    if (m_dir)
        end();
    m_dir = new QTemporaryDir;
    if (!m_dir->isValid()) {
        delete m_dir;
        m_dir = nullptr;
        return false;
    }
    m_oldStorePath = SettingsStore::instance()->path();
    m_oldConfPath = ShellState::instance()->configFile();
    SettingsStore::instance()->setPath(m_dir->filePath(QStringLiteral("settings.json")));
    ShellState::instance()->setConfigFile(m_dir->filePath(QStringLiteral("shell.conf")));
    Q_EMIT activeChanged();
    return true;
}

void ExternalSettings::end()
{
    if (!m_dir)
        return;
    SettingsStore::instance()->setPath(m_oldStorePath);
    ShellState::instance()->setConfigFile(m_oldConfPath);
    delete m_dir;
    m_dir = nullptr;
    Q_EMIT activeChanged();
}

bool ExternalSettings::writeJson(const QString &key, const QVariant &value)
{
    if (!m_dir)
        return false;
    const QString path = m_dir->filePath(QStringLiteral("settings.json"));
    QJsonObject root;
    QFile in(path);
    if (in.open(QIODevice::ReadOnly))
        root = QJsonDocument::fromJson(in.readAll()).object();
    in.close();
    QVariant plain = value;
    if (plain.metaType() == QMetaType::fromType<QJSValue>())
        plain = plain.value<QJSValue>().toVariant(); // JS objects/arrays arrive wrapped
    root = putPath(root, key.split(QLatin1Char('.')), 0, plain.isValid() ? QJsonValue::fromVariant(plain) : QJsonValue());
    QSaveFile out(path);
    out.setDirectWriteFallback(false);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    return out.commit();
}

bool ExternalSettings::removeJson(const QString &key)
{
    return writeJson(key, QVariant());
}

bool ExternalSettings::writeShellConf(const QString &key, const QVariant &value)
{
    if (!m_dir)
        return false;
    // Like another process would: patch a private copy through its own QSettings, then replace the file
    // atomically. Writing through a QSettings on the real path would update the in-process QConfFile that
    // ShellState shares, hiding a stale-cache bug (the shell must notice the change on disk itself).
    const QString path = m_dir->filePath(QStringLiteral("shell.conf"));
    const QString tmp = path + QStringLiteral(".tmp");
    QFile::remove(tmp);
    if (QFileInfo::exists(path) && !QFile::copy(path, tmp))
        return false;
    {
        QSettings s(tmp, QSettings::IniFormat);
        s.setValue(key, value);
        s.sync();
        if (s.status() != QSettings::NoError)
            return false;
    }
    QFile in(tmp);
    if (!in.open(QIODevice::ReadOnly))
        return false;
    QSaveFile out(path);
    out.setDirectWriteFallback(false);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write(in.readAll());
    in.close();
    QFile::remove(tmp);
    return out.commit();
}

bool ExternalSettings::writeWallpaperIni(const QString &key, const QString &value)
{
    if (!m_dir)
        return false;
    QSettings s(m_dir->filePath(QStringLiteral("wallpaper.ini")), QSettings::IniFormat);
    s.setValue(key, value);
    s.sync();
    return s.status() == QSettings::NoError;
}

QVariant ExternalSettings::readJson(const QString &key, const QVariant &fallback) const
{
    if (!m_dir)
        return fallback;
    QFile in(m_dir->filePath(QStringLiteral("settings.json")));
    if (!in.open(QIODevice::ReadOnly))
        return fallback;
    QJsonValue v = QJsonDocument::fromJson(in.readAll()).object();
    for (const QString &seg : key.split(QLatin1Char('.')))
        v = v.toObject().value(seg);
    return v.isUndefined() || v.isNull() ? fallback : v.toVariant();
}

QVariant ExternalSettings::readShellConf(const QString &key, const QVariant &fallback) const
{
    if (!m_dir)
        return fallback;
    QSettings s(m_dir->filePath(QStringLiteral("shell.conf")), QSettings::IniFormat);
    return s.value(key, fallback);
}
