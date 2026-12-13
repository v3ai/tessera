// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-appimage: AppImages as ordinary apps (README.md next to this file).
//
//   tessera-appimage install FILE [--json]   unpack, add to the Home Screen; prints the app
//   tessera-appimage install --system [--destdir DIR] [--name NAME] FILE
//                                            preinstall into the system root (package builds)
//   tessera-appimage remove ID               delete the app and its launcher entry
//   tessera-appimage list [--json]           installed AppImages
//   tessera-appimage info FILE [--json]      architecture and whether this phone can run it
//   tessera-appimage run ID [ARGS...]        start it (what the launcher entry's Exec runs)
//   tessera-appimage run --dry-run ID ...    print the command line instead
//
// Exit codes: 0 ok, 1 failed, 2 usage, 3 built for another architecture, 4 not an AppImage,
// 5 not installed. Errors are one line on stderr, written for people (Files shows them).
#include "appimagestore.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QTextStream>

#include <cerrno>
#include <cstring>
#include <unistd.h>

namespace {

int usage()
{
    QTextStream(stderr) << "usage: tessera-appimage install [--system [--destdir DIR] [--name NAME]] FILE [--json] | remove ID | list [--json] | "
                           "info FILE [--json] | run [--dry-run] ID [ARGS...]\n";
    return AppImageStore::Usage;
}

int failWith(const AppImageStore::Result &r)
{
    QTextStream(stderr) << r.message << '\n';
    return r.error;
}

void printJson(const QJsonObject &o)
{
    QTextStream(stdout) << QJsonDocument(o).toJson(QJsonDocument::Compact) << '\n';
}

// Environment for the app: APPDIR as AppRun scripts expect; no APPIMAGE (apps that see it
// integrate or update themselves); none of the shell's library and plugin paths (the app brings
// its own Qt, GTK or GStreamer and must not load the shell's); Wayland first for Electron.
void prepareEnvironment(const QString &appDir, const QString &name)
{
    qputenv("APPDIR", appDir.toUtf8());
    qputenv("ARGV0", name.toUtf8());
    qputenv("OWD", QDir::currentPath().toUtf8());
    for (const char *v : {"APPIMAGE", "LD_LIBRARY_PATH", "LD_PRELOAD", "QT_PLUGIN_PATH", "QML2_IMPORT_PATH",
                          "QML_IMPORT_PATH", "QT_QPA_PLATFORMTHEME", "QT_QUICK_CONTROLS_STYLE", "GST_PLUGIN_PATH",
                          "GST_PLUGIN_SYSTEM_PATH", "GIO_EXTRA_MODULES", "GTK_PATH", "GTK_EXE_PREFIX",
                          "GDK_PIXBUF_MODULE_FILE", "PYTHONPATH", "PYTHONHOME"})
        qunsetenv(v);
    if (qEnvironmentVariableIsEmpty("ELECTRON_OZONE_PLATFORM_HINT"))
        qputenv("ELECTRON_OZONE_PLATFORM_HINT", "auto");
}

// A sandbox runtime has no generated locales (only glibc's built-in C.UTF-8): a locale it lacks
// would make the app fall back to plain ASCII "C". Keep the phone's locale when the runtime has it.
bool runtimeHasLocale(const QString &runtime, const QString &name)
{
    if (name.isEmpty() || name == QLatin1String("C") || name == QLatin1String("POSIX")
        || name.startsWith(QLatin1String("C.")))
        return true;
    const QString dir = runtime + QStringLiteral("/usr/lib/locale/");
    QString norm = name;   // en_US.UTF-8 is stored as en_US.utf8
    norm.replace(QLatin1String(".UTF-8"), QLatin1String(".utf8"), Qt::CaseInsensitive);
    return QFileInfo::exists(dir + name) || QFileInfo::exists(dir + norm);
}

void sandboxLocale(const QString &runtime)
{
    bool missing = false;
    for (const char *v : {"LC_ALL", "LC_CTYPE", "LC_MESSAGES", "LC_TIME", "LC_NUMERIC", "LC_COLLATE",
                          "LC_MONETARY", "LANG"})
        missing = missing || !runtimeHasLocale(runtime, qEnvironmentVariable(v));
    if (!missing)
        return;
    for (const char *v : {"LC_ALL", "LC_CTYPE", "LC_MESSAGES", "LC_TIME", "LC_NUMERIC", "LC_COLLATE",
                          "LC_MONETARY", "LC_PAPER", "LC_NAME", "LC_ADDRESS", "LC_TELEPHONE",
                          "LC_MEASUREMENT", "LC_IDENTIFICATION"})
        qunsetenv(v);
    qputenv("LANG", "C.UTF-8");
}

} // namespace

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QStringList args = app.arguments().mid(1);
    if (args.isEmpty())
        return usage();
    const QString cmd = args.takeFirst();
    const bool json = args.removeAll(QStringLiteral("--json")) > 0 && cmd != QLatin1String("run");
    AppImageStore store;
    if (!qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_TOOL_PATH"))
        store.setToolPath(qEnvironmentVariable("TESSERA_APPIMAGE_TOOL_PATH"));

    if (cmd == QLatin1String("install")) {
        AppImageStore::InstallOptions options;
        options.system = args.removeAll(QStringLiteral("--system")) > 0;
        for (const char *flag : {"--destdir", "--name"}) {
            const qsizetype at = args.indexOf(QLatin1String(flag));
            if (at < 0)
                continue;
            if (!options.system || at + 1 >= args.size())
                return usage();
            (qstrcmp(flag, "--name") == 0 ? options.name : options.destDir) = args.at(at + 1);
            args.remove(at, 2);
        }
        if (args.size() != 1)
            return usage();
        const AppImageStore::Result r = store.install(args.first(), options);
        if (r.error != AppImageStore::Ok)
            return failWith(r);
        if (json)
            printJson(r.meta);
        else
            QTextStream(stdout) << "Installed " << r.meta.value(QStringLiteral("name")).toString() << " ("
                                << r.meta.value(QStringLiteral("id")).toString() << ")\n";
        return 0;
    }
    if (cmd == QLatin1String("remove")) {
        if (args.size() != 1)
            return usage();
        const AppImageStore::Result r = store.remove(args.first());
        if (r.error != AppImageStore::Ok)
            return failWith(r);
        QTextStream(stdout) << "Removed " << args.first() << '\n';
        return 0;
    }
    if (cmd == QLatin1String("list")) {
        const QList<QJsonObject> all = store.list();
        if (json) {
            QJsonArray a;
            for (const QJsonObject &m : all)
                a << m;
            QTextStream(stdout) << QJsonDocument(a).toJson(QJsonDocument::Compact) << '\n';
        } else {
            QTextStream out(stdout);
            for (const QJsonObject &m : all)
                out << m.value(QStringLiteral("id")).toString() << '\t' << m.value(QStringLiteral("name")).toString()
                    << '\t' << m.value(QStringLiteral("version")).toString() << '\n';
        }
        return 0;
    }
    if (cmd == QLatin1String("info")) {
        if (args.size() != 1)
            return usage();
        const AppImageStore::Inspection in = AppImageStore::inspect(args.first());
        const QString host = AppImageStore::hostArch();
        const bool compatible = in.error == AppImageStore::Ok && (in.arch.isEmpty() || in.arch == host);
        QString message = in.message;
        if (in.error == AppImageStore::Ok && !compatible)
            message = QStringLiteral("This AppImage is built for %1. This phone needs one built for %2.")
                          .arg(AppImageStore::archLabel(in.arch), AppImageStore::archLabel(host));
        if (json) {
            printJson({{QStringLiteral("appImage"), in.error == AppImageStore::Ok},
                       {QStringLiteral("type"), in.type},
                       {QStringLiteral("arch"), in.arch},
                       {QStringLiteral("hostArch"), host},
                       {QStringLiteral("compatible"), compatible},
                       {QStringLiteral("message"), message}});
        } else {
            QTextStream(stdout) << (in.error == AppImageStore::Ok ? "AppImage" : "not an AppImage") << '\t'
                                << in.arch << '\t' << (compatible ? "runs here" : message) << '\n';
        }
        if (in.error != AppImageStore::Ok)
            return in.error;
        return compatible ? 0 : AppImageStore::WrongArch;
    }
    if (cmd == QLatin1String("run")) {
        const bool dry = !args.isEmpty() && args.first() == QLatin1String("--dry-run");
        if (dry)
            args.removeFirst();
        if (args.isEmpty())
            return usage();
        const QString id = args.takeFirst();
        QString error;
        const QStringList command = store.runCommand(id, args, &error);
        if (command.isEmpty()) {
            QTextStream(stderr) << error << '\n';
            return AppImageStore::NotInstalled;
        }
        const QJsonObject m = store.meta(id);
        prepareEnvironment(store.runAppDir(id), m.value(QStringLiteral("name")).toString(id));
        if (store.runMode() == QLatin1String("sandbox"))
            sandboxLocale(store.runtimeDir());
        if (dry) {
            QTextStream(stdout) << store.runMode() << '\n' << command.join(QLatin1Char('\n')) << '\n';
            return 0;
        }
        QList<QByteArray> storage;
        std::vector<char *> cargv;
        for (const QString &a : command)
            storage << QFile::encodeName(a);
        for (QByteArray &b : storage)
            cargv.push_back(b.data());
        cargv.push_back(nullptr);
        ::execvp(cargv[0], cargv.data());
        QTextStream(stderr) << "Could not start " << command.first() << ": " << std::strerror(errno) << '\n';
        return 127;
    }
    return usage();
}
