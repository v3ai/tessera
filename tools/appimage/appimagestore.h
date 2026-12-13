// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QJsonObject>
#include <QList>
#include <QString>
#include <QStringList>

// AppImages as ordinary apps (tools/appimage/README.md).
//
// install(file): the AppImage's squashfs (it starts right after the ELF runtime: e_shoff +
// e_shnum * e_shentsize) is unpacked with `unsquashfs -o <offset>` into
//   <root>/<id>/app/          the AppDir (AppRun, the .desktop file, usr/...)
//   <root>/<id>/icon.<ext>    its icon, copied out of the AppDir
//   <root>/<id>/meta.json     id, name, version, arch, desktopId, source, installedAt, bytes
// and a launcher entry is written to <applications>/<desktopId>.desktop: the AppImage's own
// entry with every Exec= pointing at `tessera-appimage run <id> ...`, Icon= at the copied icon,
// no TryExec, StartupWMClass defaulting to the id, and X-Tessera-AppImage=<id>. The shell's
// AppModel picks it up through its directory watch. Installing the same id again replaces it.
//
// The id is the AppImage's desktop file name without ".desktop" (usually its application id,
// which GTK and Qt also use as the Wayland app_id), limited to [A-Za-z0-9._-]. When another
// (not AppImage) entry already has that desktop id, ours is "appimage.<id>".
//
// run(id, args): AppRun with APPDIR set (APPIMAGE is not set: apps that see it integrate or
// update themselves, which is the shell's job here). AppImages are built against glibc and run
// on the system's own libraries: AppRun runs directly ("host" mode, what Vera uses). Where a
// glibc runtime directory is installed (for a musl system), they run inside it instead:
// `bwrap` with the runtime's /usr and /etc, and the host's /dev, /proc, /sys, $HOME, /tmp,
// $XDG_RUNTIME_DIR (Wayland, PipeWire/Pulse, session bus), the system bus, fonts and the
// network configuration. The PID namespace is shared, so the shell closes and ends these apps
// like any other.
//
// Preinstalled AppImages (install with `system`, done by a package at build time) live in a
// read-only system root, $TESSERA_APPIMAGE_SYSTEM_ROOT or /usr/lib/tessera/appimages, with the
// same per-app layout and their launcher entry in /usr/share/applications. That entry has no
// X-Tessera-AppImage key: to the shell and Settings they are built-in apps (no Delete App, not
// in Downloaded Apps), remove() refuses them, list() leaves them out; run() and meta() find
// them when the user has no AppImage of that id. In the sandbox the runtime's /usr hides the
// system root, so their AppDir is mounted at /run/tessera-appimage/<id> instead.
//
// Paths: root $TESSERA_APPIMAGE_ROOT or $XDG_DATA_HOME/tessera/appimages; applications
// $XDG_DATA_HOME/applications; runtime $TESSERA_APPIMAGE_RUNTIME or
// /usr/lib/tessera/appimage-runtime; $TESSERA_APPIMAGE_MODE=host|sandbox forces a mode.
// $TESSERA_APPIMAGE_HOST_ARCH overrides the machine's architecture (tests).
class AppImageStore
{
public:
    enum Error {
        Ok = 0,
        Failed = 1,
        Usage = 2,
        WrongArch = 3,
        NotAppImage = 4,
        NotInstalled = 5,
    };

    struct Inspection {
        Error error = NotAppImage;
        QString message;
        QString arch;        // "aarch64", "x86_64", ... ("" when unknown)
        int type = 0;        // AppImage type (2 = squashfs; 1 = ISO 9660, not supported)
        qint64 offset = 0;   // where the squashfs starts
    };

    struct Result {
        Error error = Failed;
        QString message;     // one line for people ("" when ok)
        QJsonObject meta;    // install: the meta.json written
    };

    struct InstallOptions {
        bool system = false;   // into the system root (a package build), see the class comment
        QString destDir;       // system: prefix the files are written under (the package's $pkgdir)
        QString name;          // replaces the entry's Name (and its translations) when set
    };

    AppImageStore();

    QString root() const { return m_root; }
    QString systemRoot() const { return m_systemRoot; }
    QString applicationsDir() const { return m_apps; }
    QString runtimeDir() const { return m_runtime; }
    // The program written into Exec= lines (default: this executable).
    void setToolPath(const QString &path) { m_tool = path; }
    QString toolPath() const { return m_tool; }

    static Inspection inspect(const QString &path);
    // The machine's architecture in ELF terms ("aarch64", "x86_64", ...).
    static QString hostArch();
    // "ARM64", "x86-64 PC", ... for messages.
    static QString archLabel(const QString &arch);
    // [A-Za-z0-9._-], at most 128 characters, no leading dot.
    static QString sanitizeId(const QString &id);

    Result install(const QString &file);
    Result install(const QString &file, const InstallOptions &options);
    Result remove(const QString &id);
    QList<QJsonObject> list() const;
    QJsonObject meta(const QString &id) const;
    // A preinstalled AppImage `id` that the user has not replaced with their own.
    bool isSystem(const QString &id) const;
    // APPDIR as the app sees it when `run` starts it.
    QString runAppDir(const QString &id) const;

    // The command line `run` executes for `id` (sandboxed or not), for tests and --dry-run.
    // Empty with `error` set when the app is not installed or nothing can run it.
    QStringList runCommand(const QString &id, const QStringList &args, QString *error) const;
    // Mode `run` uses: "sandbox" (glibc runtime through bwrap) or "host".
    QString runMode() const;

    // Rewrite an AppImage's desktop entry for the launcher (see the class comment).
    // `name` replaces Name and its translations when set; `marker` adds X-Tessera-AppImage
    // (not for preinstalled apps).
    static QByteArray rewriteDesktopEntry(const QByteArray &entry, const QString &id, const QString &tool,
                                          const QString &icon, const QString &name = QString(), bool marker = true);
    // One value of the [Desktop Entry] group ("" when absent; unlocalised key).
    static QString desktopValue(const QByteArray &entry, const QString &key);

private:
    QString appDir(const QString &id) const;
    Result fail(Error e, const QString &message) const;

    QString m_root;
    QString m_systemRoot;
    QString m_apps;
    QString m_runtime;
    QString m_tool;
};
