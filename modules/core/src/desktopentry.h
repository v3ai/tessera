// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QString>
#include <QStringList>

// Minimal freedesktop .desktop parser: the [Desktop Entry] group and the
// [Desktop Action <id>] groups named in its Actions= key.
struct DesktopEntry {
    // An additional application action (quick action in the home screen menu).
    struct Action {
        QString id;    // "<id>" of [Desktop Action <id>]
        QString name;  // localized
        QString icon;
        QString exec;  // raw Exec value (unescaped in commandLine())
    };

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
    QString dynamicIcon;  // X-Tessera-DynamicIcon (e.g. "date"): the shell draws the icon live
    // X-Tessera-App=true: a first-party Tessera.Kit app. It draws edge to edge (full screen, under
    // the status bar) and keeps its content inside the safe-area insets the shell hands it.
    bool tesseraApp = false;
    // X-Tessera-Module=TesseraApp.<Name>: the QML module holding the app's Main, for apps that a
    // prewarmed app host can become (AppPrewarmer). Empty: always started from the Exec line.
    QString tesseraModule;
    // X-Tessera-Suspend=true: the app does nothing useful while it is out of sight, so the shell
    // may stop it there and continue it when it is shown again (shell/src/appsuspender.h).
    bool suspendable = false;
    // X-Tessera-Prewarm=true: the app keeps a background process of its own (the browser's web
    // engine). The shell starts `Exec --background` at idle after boot (AppModel
    // startBackgroundApps) and does not end the process when its last window closes.
    bool prewarm = false;
    // X-Tessera-AppImage=<id>: an AppImage installed by tessera-appimage (tools/appimage); the id
    // names its folder there. Such apps can be deleted from the phone (AppModel::uninstall).
    QString appImage;
    QStringList categories;
    QStringList keywords;
    QStringList mimeTypes;
    QStringList onlyShowIn;
    QStringList notShowIn;
    bool noDisplay = false;
    bool hidden = false;
    bool terminal = false;
    bool valid = false;
    // In Actions= order; actions without a group or without Name are skipped.
    QList<Action> actions;

    // Parse a file. locale e.g. "de_DE" (defaults to QLocale::system()).
    static DesktopEntry parse(const QString &path, const QString &id, const QString &locale = QString());
    // Should be shown in the launcher for desktop names `desktops` (e.g. {"Tessera"}).
    bool shouldShow(const QStringList &desktops) const;
    // Exec line split into program + args with field codes (%f %U ...) removed.
    // `uris` fill %u/%f (first) and %U/%F (all); without them those codes are dropped.
    QStringList commandLine(const QStringList &uris = QStringList()) const;
    // The same for the action `actionId` (empty if there is no such action or it has no Exec).
    QStringList actionCommandLine(const QString &actionId, const QStringList &uris = QStringList()) const;
};
