// SPDX-License-Identifier: GPL-3.0-or-later
#include "searchhistory.h"

#include "common.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

SearchHistory::SearchHistory(QObject *parent)
    : QObject(parent)
{
    if (!settingsapp::mockMode())
        setFile(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/search.json"));
}

void SearchHistory::setFile(const QString &path)
{
    m_file = path;
    m_recents.clear();
    load();
    Q_EMIT changed();
}

void SearchHistory::load()
{
    if (m_file.isEmpty())
        return;
    QFile f(m_file);
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonArray arr = QJsonDocument::fromJson(f.readAll()).array();
    for (const auto &v : arr)
        if (v.isObject() && m_recents.size() < limit())
            m_recents << v.toObject().toVariantMap();
}

void SearchHistory::save() const
{
    if (m_file.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_file).absolutePath());
    QSaveFile f(m_file);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonArray::fromVariantList(m_recents)).toJson(QJsonDocument::Compact));
    f.commit();
}

void SearchHistory::add(const QVariantMap &entry)
{
    const QString title = entry.value(QStringLiteral("title")).toString();
    const QString panel = entry.value(QStringLiteral("panel")).toString();
    if (title.isEmpty())
        return;
    for (int i = m_recents.size() - 1; i >= 0; --i) {
        const QVariantMap e = m_recents.at(i).toMap();
        if (e.value(QStringLiteral("title")).toString() == title && e.value(QStringLiteral("panel")).toString() == panel)
            m_recents.removeAt(i);
    }
    QVariantMap clean = entry;
    clean.remove(QStringLiteral("rank"));
    m_recents.prepend(clean);
    while (m_recents.size() > limit())
        m_recents.removeLast();
    save();
    Q_EMIT changed();
}

void SearchHistory::removeAt(int index)
{
    if (index < 0 || index >= m_recents.size())
        return;
    m_recents.removeAt(index);
    save();
    Q_EMIT changed();
}

void SearchHistory::clear()
{
    m_recents.clear();
    save();
    Q_EMIT changed();
}
