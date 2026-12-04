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
// update themselves, which is the shell's job here). AppImages are built against glibc; on a
// musl system (postmarketOS) they run inside the glibc runtime (packaging/appimage-runtime):
// `bwrap` with the runtime's /usr and /etc, and the host's /dev, /proc, /sys, $HOME, /tmp,
// $XDG_RUNTIME_DIR (Wayland, PipeWire/Pulse, session bus), the system bus, fonts and the
// network configuration. The PID namespace is shared, so the shell closes and ends these apps
// like any other. On a glibc system without the runtime, AppRun runs directly.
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

    AppImageStore();

    QString root() const { return m_root; }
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
    Result remove(const QString &id);
    QList<QJsonObject> list() const;
    QJsonObject meta(const QString &id) const;

    // The command line `run` executes for `id` (sandboxed or not), for tests and --dry-run.
    // Empty with `error` set when the app is not installed or nothing can run it.
    QStringList runCommand(const QString &id, const QStringList &args, QString *error) const;
    // Mode `run` uses: "sandbox" (glibc runtime through bwrap) or "host".
    QString runMode() const;

    // Rewrite an AppImage's desktop entry for the launcher (see the class comment).
    static QByteArray rewriteDesktopEntry(const QByteArray &entry, const QString &id, const QString &tool,
                                          const QString &icon);
    // One value of the [Desktop Entry] group ("" when absent; unlocalised key).
    static QString desktopValue(const QByteArray &entry, const QString &key);

private:
    QString appDir(const QString &id) const;
    Result fail(Error e, const QString &message) const;

    QString m_root;
    QString m_apps;
    QString m_runtime;
    QString m_tool;
};
