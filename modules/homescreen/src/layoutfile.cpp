// SPDX-License-Identifier: GPL-3.0-or-later
#include "layoutfile.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>

void LayoutFile::setPath(const QString &p)
{
    if (m_path == p)
        return;
    m_path = p;
    Q_EMIT pathChanged();
}

QString LayoutFile::load() const
{
    if (m_path.isEmpty())
        return {};
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll());
}

bool LayoutFile::save(const QString &json) const
{
    if (m_path.isEmpty())
        return false;
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(json.toUtf8());
    return f.commit();
}

bool LayoutFile::remove() const
{
    return !m_path.isEmpty() && QFile::remove(m_path);
}
