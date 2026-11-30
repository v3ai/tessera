// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>

// Minimal freedesktop .desktop parser ([Desktop Entry] group only).
struct DesktopEntry {
    QString id;           // desktop file id without ".desktop" (e.g. "org.gnome.Calculator")
    QString path;
    QString type;
    QString name;
    QString genericName;
    QString comment;
    QString icon;
    QString exec;
    QString tryExec;
    QString startupWmClass;
    QStringList categories;
    QStringList keywords;
    QStringList mimeTypes;
    QStringList onlyShowIn;
    QStringList notShowIn;
    bool noDisplay = false;
    bool hidden = false;
    bool terminal = false;
    bool valid = false;

    // Parse a file. locale e.g. "de_DE" (defaults to QLocale::system()).
    static DesktopEntry parse(const QString &path, const QString &id, const QString &locale = QString());
    // Should be shown in the launcher for desktop names `desktops` (e.g. {"Tessera"}).
    bool shouldShow(const QStringList &desktops) const;
    // Exec line split into program + args with field codes (%f %U ...) removed.
    // `uris` fill %u/%f (first) and %U/%F (all); without them those codes are dropped.
    QStringList commandLine(const QStringList &uris = QStringList()) const;
};
