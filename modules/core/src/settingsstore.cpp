// SPDX-License-Identifier: GPL-3.0-or-later
#include "settingsstore.h"

#include "session.h"

#include <QCoreApplication>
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
    m_flushTimer = new QTimer(this);
    m_flushTimer->setSingleShot(true);
    m_flushTimer->setInterval(2000);
    connect(m_flushTimer, &QTimer::timeout, this, &SettingsStore::flush);
    m_watcher = new QFileSystemWatcher(this);
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, &SettingsStore::onExternalChange);
    connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, &SettingsStore::onExternalChange);
    if (QCoreApplication::instance())
        connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this, &SettingsStore::flush);
    if (!Session::instance()->ephemeral())
        setPath(Session::instance()->configDir() + QStringLiteral("/settings.json"));
}

void SettingsStore::bump()
{
    ++m_revision;
    Q_EMIT revisionChanged();
}

void SettingsStore::setPath(const QString &path)
{
    if (m_path == path)
        return;
    flush();
    m_pending.clear();
    m_path = path;
    m_root = QJsonObject();
    m_corrupt = false;
    rewatch();
    reload();
    Q_EMIT pathChanged();
}

void SettingsStore::rewatch()
{
    // The directory watch stays in place while the path is the same: dropping and re-adding it on
    // every change lost a replace (QSaveFile rename) that landed in between, so a second external
    // write in quick succession went unnoticed. The file watch is renewed every time, since an
    // atomic replace leaves it on the old inode.
    const QString dir = m_path.isEmpty() ? QString() : QFileInfo(m_path).absolutePath();
    QStringList drop = m_watcher->files();
    for (const QString &d : m_watcher->directories())
        if (d != dir)
            drop << d;
    if (!drop.isEmpty())
        m_watcher->removePaths(drop);
    if (m_path.isEmpty())
        return;
    if (QFileInfo(dir).isDir() && !m_watcher->directories().contains(dir))
        m_watcher->addPath(dir);
    if (QFileInfo::exists(m_path))
        m_watcher->addPath(m_path);
}

QJsonObject SettingsStore::readFile(bool *ok) const
{
    *ok = true;
    QFile f(m_path);
    if (!f.exists())
        return {};
    if (!f.open(QIODevice::ReadOnly)) {
        *ok = false;
        return {};
    }
    const QByteArray data = f.readAll();
    if (data.trimmed().isEmpty())
        return {};
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        *ok = false;
        return {};
    }
    return doc.object();
}

void SettingsStore::reload()
{
    if (!m_path.isEmpty()) {
        bool ok = false;
        const QJsonObject fresh = readFile(&ok);
        if (ok) {
            m_corrupt = false;
            m_root = fresh;
            // Deferred writes not yet on disk stay visible.
            for (const Pending &p : std::as_const(m_pending))
                m_root = putPath(m_root, p.parts, 0, p.value);
        } else {
            if (!m_corrupt)
                qWarning("SettingsStore: %s does not parse; keeping it untouched, running memory-only",
                         qPrintable(m_path));
            m_corrupt = true;
        }
        rewatch();
    }
    bump();
    Q_EMIT changed(QString());
}

void SettingsStore::onExternalChange()
{
    const QJsonObject before = m_root;
    bool ok = false;
    const QJsonObject fresh = readFile(&ok);
    rewatch();
    if (!ok) {
        if (!m_corrupt)
            qWarning("SettingsStore: %s does not parse; keeping it untouched, running memory-only",
                     qPrintable(m_path));
        m_corrupt = true;
        return;
    }
    m_corrupt = false;
    QJsonObject merged = fresh;
    for (const Pending &p : std::as_const(m_pending))
        merged = putPath(merged, p.parts, 0, p.value);
    if (merged == before)
        return;
    m_root = merged;
    QStringList changedKeys;
    for (const QString &k : merged.keys())
        if (before.value(k) != merged.value(k))
            changedKeys << k;
    for (const QString &k : before.keys())
        if (!merged.contains(k))
            changedKeys << k;
    bump();
    for (const QString &k : std::as_const(changedKeys))
        Q_EMIT changed(k);
}

QVariant SettingsStore::value(const QString &key, const QVariant &defaultValue) const
{
    // A key nobody stored answers the device default (performance tier) before the caller's fallback.
    const auto d = m_defaults.constFind(key);
    return valueAt(split(key), d != m_defaults.constEnd() ? *d : defaultValue);
}

QVariant SettingsStore::defaultValue(const QString &key, const QVariant &fallback) const
{
    return m_defaults.value(key, fallback);
}

void SettingsStore::setDefaults(const QVariantMap &defaults)
{
    // Only settings.json keys (dotted); plain keys of a tier map belong to shell.conf (ShellState).
    QVariantMap mine;
    for (auto it = defaults.cbegin(); it != defaults.cend(); ++it)
        if (it.key().contains(QLatin1Char('.')))
            mine.insert(it.key(), it.value());
    if (mine == m_defaults)
        return;
    QStringList touched = mine.keys();
    for (auto it = m_defaults.cbegin(); it != m_defaults.cend(); ++it)
        if (!touched.contains(it.key()))
            touched << it.key();
    m_defaults = mine;
    bump();
    for (const QString &key : std::as_const(touched))
        if (!contains(key))
            Q_EMIT changed(key);
}

QVariant SettingsStore::valueAt(const QStringList &path, const QVariant &defaultValue) const
{
    const QJsonValue v = getPath(m_root, path);
    if (v.isUndefined() || v.isNull())
        return defaultValue;
    return v.toVariant();
}

bool SettingsStore::contains(const QString &key) const
{
    return !getPath(m_root, split(key)).isUndefined();
}

bool SettingsStore::write(const QStringList &parts, const QJsonValue &jv, bool deferred)
{
    if (parts.isEmpty())
        return false;
    if (getPath(m_root, parts) == jv)
        return true;
    m_root = putPath(m_root, parts, 0, jv);
    bool ok = true;
    if (!m_path.isEmpty()) {
        m_pending.append({parts, jv});
        if (deferred)
            m_flushTimer->start();
        else
            ok = persist();
    }
    bump();
    Q_EMIT changed(parts.join(QLatin1Char('.')));
    return ok;
}

bool SettingsStore::setValue(const QString &key, const QVariant &value, bool deferred)
{
    return write(split(key), QJsonValue::fromVariant(value), deferred);
}

bool SettingsStore::setValueAt(const QStringList &path, const QVariant &value, bool deferred)
{
    return write(path, QJsonValue::fromVariant(value), deferred);
}

void SettingsStore::remove(const QString &key)
{
    const QStringList parts = split(key);
    if (parts.isEmpty() || !contains(key))
        return;
    write(parts, QJsonValue::Undefined, false);
}

QStringList SettingsStore::keys(const QString &group) const
{
    const QJsonValue v = group.isEmpty() ? QJsonValue(m_root) : getPath(m_root, split(group));
    return v.isObject() ? v.toObject().keys() : QStringList();
}

void SettingsStore::flush()
{
    m_flushTimer->stop();
    if (!m_pending.isEmpty())
        persist();
}

// Read-modify-write: apply only our pending key paths onto the file as it is now.
bool SettingsStore::persist()
{
    if (m_path.isEmpty()) {
        m_pending.clear();
        return true;
    }
    bool ok = false;
    QJsonObject disk = readFile(&ok);
    if (!ok) {
        if (!m_corrupt)
            qWarning("SettingsStore: %s does not parse; not overwriting it (memory-only)", qPrintable(m_path));
        m_corrupt = true;
        return false; // pending writes are kept; a later good read applies them
    }
    m_corrupt = false;
    for (const Pending &p : std::as_const(m_pending))
        disk = putPath(disk, p.parts, 0, p.value);
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    f.write(QJsonDocument(disk).toJson(QJsonDocument::Indented));
    if (!f.commit())
        return false;
    m_pending.clear();
    m_root = disk;
    rewatch();
    return true;
}
