// SPDX-License-Identifier: GPL-3.0-or-later
#include "settingsstore.h"

#include "session.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonDocument>
#include <QSaveFile>

namespace {
QJsonValue getPath(const QJsonObject &root, const QStringList &parts)
{
    QJsonValue v = root;
    for (const QString &p : parts) {
        if (!v.isObject())
            return QJsonValue::Undefined;
        v = v.toObject().value(p);
    }
    return v;
}

QJsonObject putPath(QJsonObject node, const QStringList &parts, int i, const QJsonValue &value)
{
    if (i == parts.size() - 1) {
        if (value.isUndefined())
            node.remove(parts.at(i));
        else
            node[parts.at(i)] = value;
        return node;
    }
    const QJsonValue child = node.value(parts.at(i));
    if (value.isUndefined() && !child.isObject())
        return node; // nothing to remove
    node[parts.at(i)] = putPath(child.isObject() ? child.toObject() : QJsonObject(), parts, i + 1, value);
    return node;
}

QStringList split(const QString &key)
{
    return key.split(QLatin1Char('.'), Qt::SkipEmptyParts);
}
} // namespace

SettingsStore *SettingsStore::instance()
{
    static SettingsStore *s = new SettingsStore;
    return s;
}

SettingsStore *SettingsStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

SettingsStore::SettingsStore(QObject *parent)
    : QObject(parent)
{
    if (!Session::instance()->ephemeral())
        setPath(Session::instance()->configDir() + QStringLiteral("/settings.json"));
}

void SettingsStore::setPath(const QString &path)
{
    if (m_path == path)
        return;
    m_path = path;
    m_root = QJsonObject();
    reload();
    Q_EMIT pathChanged();
}

void SettingsStore::reload()
{
    if (!m_path.isEmpty()) {
        QFile f(m_path);
        if (f.open(QIODevice::ReadOnly))
            m_root = QJsonDocument::fromJson(f.readAll()).object();
        else
            m_root = QJsonObject();
    }
    Q_EMIT changed(QString());
}

QVariant SettingsStore::value(const QString &key, const QVariant &defaultValue) const
{
    const QJsonValue v = getPath(m_root, split(key));
    if (v.isUndefined() || v.isNull())
        return defaultValue;
    return v.toVariant();
}

bool SettingsStore::contains(const QString &key) const
{
    return !getPath(m_root, split(key)).isUndefined();
}

bool SettingsStore::setValue(const QString &key, const QVariant &value)
{
    const QStringList parts = split(key);
    if (parts.isEmpty())
        return false;
    const QJsonValue jv = QJsonValue::fromVariant(value);
    if (getPath(m_root, parts) == jv)
        return true;
    m_root = putPath(m_root, parts, 0, jv);
    const bool ok = save();
    Q_EMIT changed(key);
    return ok;
}

void SettingsStore::remove(const QString &key)
{
    const QStringList parts = split(key);
    if (parts.isEmpty() || !contains(key))
        return;
    m_root = putPath(m_root, parts, 0, QJsonValue::Undefined);
    save();
    Q_EMIT changed(key);
}

QStringList SettingsStore::keys(const QString &group) const
{
    const QJsonValue v = group.isEmpty() ? QJsonValue(m_root) : getPath(m_root, split(group));
    return v.isObject() ? v.toObject().keys() : QStringList();
}

bool SettingsStore::save()
{
    if (m_path.isEmpty())
        return true;
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    f.write(QJsonDocument(m_root).toJson(QJsonDocument::Indented));
    return f.commit();
}
