// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QMutex>
#include <QString>
#include <QStringList>

// Resolves freedesktop icon names to files. Themes searched in order:
// $TESSERA_ICON_THEME, Adwaita, breeze, hicolor, then /usr/share/pixmaps.
// Prefers scalable SVG, else the largest PNG. Thread-safe (used by the image
// provider on loader threads).
class IconResolver
{
public:
    static IconResolver *instance();

    // Absolute path for an icon name (or the name itself if it is a path), "" if not found.
    // Qt resource paths (":/..." and "qrc:/...") are accepted and returned as ":/..."; read the
    // result with SafeFile::readAny()/loadImageAny(), which handle both kinds.
    QString find(const QString &name);
    // Testing hook: replace the search roots (".../icons" style directories).
    void setSearchRoots(const QStringList &iconDirs, const QStringList &pixmapDirs);
    QStringList themes() const { return m_themes; }

private:
    IconResolver();
    void indexTheme(const QString &theme);

    QMutex m_mutex;
    QStringList m_iconDirs;
    QStringList m_pixmapDirs;
    QStringList m_themes;
    // theme -> (icon name -> best file); built lazily per theme
    QHash<QString, QHash<QString, QString>> m_index;
};
