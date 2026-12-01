// SPDX-License-Identifier: GPL-3.0-or-later
#include "iconresolver.h"

#include "safefile.h"

#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QMutexLocker>
#include <QRegularExpression>
#include <QStandardPaths>

IconResolver *IconResolver::instance()
{
    static IconResolver r;
    return &r;
}

IconResolver::IconResolver()
{
    QStringList dataDirs = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    for (const QString &d : std::as_const(dataDirs)) {
        m_iconDirs << d + QStringLiteral("/icons");
        m_pixmapDirs << d + QStringLiteral("/pixmaps");
    }
    m_iconDirs.prepend(QDir::homePath() + QStringLiteral("/.icons"));
    m_iconDirs.removeDuplicates();
    m_pixmapDirs.removeDuplicates();
    const QString env = qEnvironmentVariable("TESSERA_ICON_THEME");
    if (!env.isEmpty())
        m_themes << env;
    m_themes << QStringLiteral("Adwaita") << QStringLiteral("breeze") << QStringLiteral("hicolor");
    m_themes.removeDuplicates();
}

void IconResolver::setSearchRoots(const QStringList &iconDirs, const QStringList &pixmapDirs)
{
    QMutexLocker lock(&m_mutex);
    m_iconDirs = iconDirs;
    m_pixmapDirs = pixmapDirs;
    m_index.clear();
}

// Higher is better: scalable beats any bitmap, bigger bitmaps beat smaller.
static int scoreFor(const QString &path)
{
    if (path.endsWith(QLatin1String(".svg")) || path.endsWith(QLatin1String(".svgz")))
        return path.contains(QLatin1String("/symbolic/")) ? 900 : 1000;
    static const QRegularExpression re(QStringLiteral("/(\\d+)x\\d+(@(\\d+))?/"));
    const auto m = re.match(path);
    if (m.hasMatch()) {
        int s = m.captured(1).toInt();
        if (m.hasCaptured(3))
            s *= m.captured(3).toInt();
        return qMin(s, 899);
    }
    return 1;
}

void IconResolver::indexTheme(const QString &theme)
{
    QHash<QString, QString> idx;
    QHash<QString, int> best;
    for (const QString &root : std::as_const(m_iconDirs)) {
        const QString dir = root + QLatin1Char('/') + theme;
        if (!QFileInfo(dir).isDir())
            continue;
        QDirIterator it(dir, {QStringLiteral("*.svg"), QStringLiteral("*.png"), QStringLiteral("*.svgz")},
                        QDir::Files, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
        while (it.hasNext()) {
            const QString path = it.next();
            const QString name = it.fileInfo().completeBaseName();
            const int s = scoreFor(path);
            if (s > best.value(name, -1)) {
                best.insert(name, s);
                idx.insert(name, path);
            }
        }
    }
    m_index.insert(theme, idx);
}

QString IconResolver::find(const QString &name)
{
    if (name.isEmpty())
        return {};
    // Module assets: ":/qt/qml/Tessera/<M>/assets/x.svg" or "qrc:/...". QFileInfo calls these absolute,
    // but POSIX open() (SafeFile) cannot reach them; they are compiled in and read through QFile.
    if (SafeFile::isResourcePath(name)) {
        const QString res = SafeFile::resourceFilePath(name);
        const QFileInfo fi(res);
        return fi.exists() && fi.isFile() && fi.size() <= SafeFile::kMaxImageBytes ? res : QString();
    }
    if (QFileInfo(name).isAbsolute())
        return SafeFile::isRegular(name) ? name : QString();

    QMutexLocker lock(&m_mutex);
    for (const QString &theme : std::as_const(m_themes)) {
        if (!m_index.contains(theme))
            indexTheme(theme);
        const QString hit = m_index.value(theme).value(name);
        if (!hit.isEmpty())
            return hit;
    }
    for (const QString &dir : std::as_const(m_pixmapDirs)) {
        for (const char *ext : {".svg", ".png", ".xpm"}) {
            const QString p = dir + QLatin1Char('/') + name + QLatin1String(ext);
            if (QFileInfo::exists(p))
                return p;
        }
    }
    return {};
}
