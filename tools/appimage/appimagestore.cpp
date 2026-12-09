// SPDX-License-Identifier: GPL-3.0-or-later
#include "appimagestore.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QLockFile>
#include <QProcess>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QScopeGuard>
#include <QSysInfo>

namespace {

quint64 readUnsigned(const QByteArray &b, int at, int size, bool littleEndian)
{
    quint64 v = 0;
    for (int i = 0; i < size; ++i) {
        const quint64 byte = quint8(b.at(at + i));
        v |= littleEndian ? byte << (8 * i) : byte << (8 * (size - 1 - i));
    }
    return v;
}

QString machineName(quint64 machine)
{
    switch (machine) {
    case 3: return QStringLiteral("i386");
    case 40: return QStringLiteral("arm");
    case 62: return QStringLiteral("x86_64");
    case 183: return QStringLiteral("aarch64");
    case 243: return QStringLiteral("riscv64");
    default: return QString();
    }
}

// Owner write permission on every directory below `dir`, so that it can be deleted
// (squashfs keeps the AppDir's own modes, often 0555 directories).
void makeWritable(const QString &dir)
{
    QFile::setPermissions(dir, QFile::permissions(dir) | QFile::WriteOwner | QFile::ExeOwner | QFile::ReadOwner);
    QDirIterator it(dir, QDir::Dirs | QDir::NoDotAndDotDot | QDir::Hidden | QDir::NoSymLinks,
                    QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString d = it.next();
        QFile::setPermissions(d, QFile::permissions(d) | QFile::WriteOwner | QFile::ExeOwner | QFile::ReadOwner);
    }
}

bool removeTree(const QString &dir)
{
    if (!QFileInfo::exists(dir))
        return true;
    makeWritable(dir);
    return QDir(dir).removeRecursively();
}

QString randomSuffix()
{
    return QString::number(QCoreApplication::applicationPid()) + QLatin1Char('-')
        + QString::number(QRandomGenerator::global()->generate(), 36);
}

// `path` (a file inside the AppDir, maybe a symlink) resolved, when it stays inside `appDir`.
QString insideAppDir(const QString &appDir, const QString &path)
{
    const QString base = QFileInfo(appDir).canonicalFilePath();
    const QString real = QFileInfo(path).canonicalFilePath();
    if (base.isEmpty() || real.isEmpty() || !real.startsWith(base + QLatin1Char('/')) || !QFileInfo(real).isFile())
        return QString();
    return real;
}

// The best icon for `name` in an AppDir: <name>.<ext> at the top, then the hicolor theme
// (scalable first, then the largest size), then .DirIcon.
QString findIcon(const QString &appDir, const QString &name)
{
    static const QStringList exts{QStringLiteral("svg"), QStringLiteral("png"), QStringLiteral("svgz"),
                                  QStringLiteral("xpm")};
    if (!name.isEmpty() && QFileInfo(name).isAbsolute()) {
        const QString in = insideAppDir(appDir, appDir + name);
        if (!in.isEmpty())
            return in;
    }
    QString base = QFileInfo(name).fileName();
    for (const QString &ext : exts) {
        if (base.endsWith(QLatin1Char('.') + ext)) {
            base.chop(ext.size() + 1);
            break;
        }
    }
    if (!base.isEmpty()) {
        for (const QString &ext : exts) {
            const QString in = insideAppDir(appDir, appDir + QLatin1Char('/') + base + QLatin1Char('.') + ext);
            if (!in.isEmpty())
                return in;
        }
        const QString theme = appDir + QStringLiteral("/usr/share/icons/hicolor");
        QString best;
        int bestSize = -1;
        QDirIterator it(theme, {base + QStringLiteral(".png"), base + QStringLiteral(".svg")}, QDir::Files,
                        QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString f = it.next();
            const QString size = QDir(theme).relativeFilePath(f).section(QLatin1Char('/'), 0, 0);
            const int px = size == QLatin1String("scalable") ? 100000 : size.section(QLatin1Char('x'), 0, 0).toInt();
            const QString in = insideAppDir(appDir, f);
            if (!in.isEmpty() && px > bestSize) {
                best = in;
                bestSize = px;
            }
        }
        if (!best.isEmpty())
            return best;
    }
    return insideAppDir(appDir, appDir + QStringLiteral("/.DirIcon"));
}

qint64 treeBytes(const QString &dir)
{
    qint64 n = 0;
    QDirIterator it(dir, QDir::Files | QDir::Hidden | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        n += it.fileInfo().size();
    }
    return n;
}

QString lastLine(const QByteArray &out)
{
    const QList<QByteArray> lines = out.trimmed().split('\n');
    return lines.isEmpty() ? QString() : QString::fromUtf8(lines.last()).trimmed();
}

QString quoteExecArg(const QString &arg)
{
    static const QRegularExpression plain(QStringLiteral("^[A-Za-z0-9_./+:=@,-]+$"));
    if (plain.match(arg).hasMatch())
        return arg;
    QString q = arg;
    q.replace(QLatin1Char('\\'), QStringLiteral("\\\\"));
    q.replace(QLatin1Char('"'), QStringLiteral("\\\""));
    q.replace(QLatin1Char('`'), QStringLiteral("\\`"));
    q.replace(QLatin1Char('$'), QStringLiteral("\\$"));
    return QLatin1Char('"') + q + QLatin1Char('"');
}

// The Exec value with its program replaced by `prefix` (arguments and field codes stay).
QString rewriteExec(const QString &exec, const QString &prefix)
{
    const QString v = exec.trimmed();
    qsizetype end = 0;
    if (v.startsWith(QLatin1Char('"'))) {
        end = 1;
        while (end < v.size() && v.at(end) != QLatin1Char('"'))
            end += v.at(end) == QLatin1Char('\\') ? 2 : 1;
        end = qMin(end + 1, v.size());
    } else {
        while (end < v.size() && !v.at(end).isSpace())
            ++end;
    }
    return prefix + v.mid(end);
}

} // namespace

AppImageStore::AppImageStore()
{
    const QString data = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    m_root = qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_ROOT") ? data + QStringLiteral("/tessera/appimages")
                                                                  : qEnvironmentVariable("TESSERA_APPIMAGE_ROOT");
    m_systemRoot = qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_SYSTEM_ROOT")
        ? QStringLiteral("/usr/lib/tessera/appimages")
        : qEnvironmentVariable("TESSERA_APPIMAGE_SYSTEM_ROOT");
    m_apps = data + QStringLiteral("/applications");
    m_runtime = qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_RUNTIME")
        ? QStringLiteral("/usr/lib/tessera/appimage-runtime")
        : qEnvironmentVariable("TESSERA_APPIMAGE_RUNTIME");
    m_tool = QCoreApplication::instance() ? QCoreApplication::applicationFilePath() : QStringLiteral("tessera-appimage");
}

AppImageStore::Inspection AppImageStore::inspect(const QString &path)
{
    Inspection r;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        r.error = Failed;
        r.message = QStringLiteral("Could not open %1.").arg(QFileInfo(path).fileName());
        return r;
    }
    const QByteArray h = f.read(64);
    if (h.size() < 52 || !h.startsWith("\x7f" "ELF") || h.at(8) != 'A' || h.at(9) != 'I') {
        r.message = QStringLiteral("This file is not an AppImage.");
        return r;
    }
    const bool is64 = h.at(4) == 2;
    const bool le = h.at(5) == 1;
    r.type = h.at(10);
    r.arch = machineName(readUnsigned(h, 18, 2, le));
    if (r.type != 2) {
        r.message = QStringLiteral("This is an older (type %1) AppImage, which is not supported.").arg(r.type);
        return r;
    }
    quint64 shoff, shentsize, shnum;
    if (is64) {
        if (h.size() < 64) {
            r.message = QStringLiteral("This file is not an AppImage.");
            return r;
        }
        shoff = readUnsigned(h, 0x28, 8, le);
        shentsize = readUnsigned(h, 0x3a, 2, le);
        shnum = readUnsigned(h, 0x3c, 2, le);
    } else {
        shoff = readUnsigned(h, 0x20, 4, le);
        shentsize = readUnsigned(h, 0x2e, 2, le);
        shnum = readUnsigned(h, 0x30, 2, le);
    }
    const quint64 offset = shoff + shentsize * shnum;
    if (offset == 0 || offset + 4 > quint64(f.size()) || !f.seek(qint64(offset)) || f.read(4) != "hsqs") {
        r.message = QStringLiteral("This AppImage is damaged (no file system after its runtime).");
        return r;
    }
    r.offset = qint64(offset);
    r.error = Ok;
    return r;
}

QString AppImageStore::hostArch()
{
    if (!qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_HOST_ARCH"))
        return qEnvironmentVariable("TESSERA_APPIMAGE_HOST_ARCH");
    const QString a = QSysInfo::currentCpuArchitecture();
    if (a == QLatin1String("arm64"))
        return QStringLiteral("aarch64");
    if (a == QLatin1String("riscv64") || a == QLatin1String("x86_64") || a == QLatin1String("i386"))
        return a;
    return QSysInfo::buildCpuArchitecture() == QLatin1String("arm64") ? QStringLiteral("aarch64") : a;
}

QString AppImageStore::archLabel(const QString &arch)
{
    if (arch == QLatin1String("aarch64"))
        return QStringLiteral("ARM64 (aarch64)");
    if (arch == QLatin1String("x86_64"))
        return QStringLiteral("x86-64 PCs");
    if (arch == QLatin1String("i386"))
        return QStringLiteral("32-bit PCs");
    if (arch == QLatin1String("arm"))
        return QStringLiteral("32-bit ARM");
    return arch.isEmpty() ? QStringLiteral("another kind of computer") : arch;
}

QString AppImageStore::sanitizeId(const QString &id)
{
    QString s;
    for (const QChar c : id) {
        if ((c >= QLatin1Char('a') && c <= QLatin1Char('z')) || (c >= QLatin1Char('A') && c <= QLatin1Char('Z'))
            || (c >= QLatin1Char('0') && c <= QLatin1Char('9')) || c == QLatin1Char('.') || c == QLatin1Char('_')
            || c == QLatin1Char('-'))
            s += c;
        else if (c.isSpace())
            s += QLatin1Char('-');
    }
    while (s.contains(QStringLiteral("..")))
        s.replace(QStringLiteral(".."), QStringLiteral("."));
    while (s.startsWith(QLatin1Char('.')) || s.startsWith(QLatin1Char('-')))
        s.remove(0, 1);
    return s.left(128);
}

QString AppImageStore::desktopValue(const QByteArray &entry, const QString &key)
{
    bool inEntry = false;
    for (const QByteArray &raw : entry.split('\n')) {
        const QByteArray line = raw.trimmed();
        if (line.startsWith('[')) {
            inEntry = line == "[Desktop Entry]";
            continue;
        }
        if (!inEntry)
            continue;
        const qsizetype eq = line.indexOf('=');
        if (eq > 0 && line.left(eq).trimmed() == key.toUtf8())
            return QString::fromUtf8(line.mid(eq + 1)).trimmed();
    }
    return QString();
}

QByteArray AppImageStore::rewriteDesktopEntry(const QByteArray &entry, const QString &id, const QString &tool,
                                              const QString &icon, const QString &name, bool marker)
{
    const QString prefix = quoteExecArg(tool) + QStringLiteral(" run ") + id;
    const bool hasWmClass = !desktopValue(entry, QStringLiteral("StartupWMClass")).isEmpty();
    QByteArray out;
    QString group;
    auto closeEntry = [&] {
        if (group != QLatin1String("Desktop Entry"))
            return;
        while (out.endsWith("\n\n"))
            out.chop(1);
        if (!hasWmClass)
            out += "StartupWMClass=" + id.toUtf8() + '\n';
        if (marker)
            out += "X-Tessera-AppImage=" + id.toUtf8() + '\n';
    };
    for (const QByteArray &raw : entry.split('\n')) {
        const QByteArray line = raw.trimmed();
        if (line.startsWith('[') && line.endsWith(']')) {
            closeEntry();
            group = QString::fromUtf8(line.mid(1, line.size() - 2));
            if (!out.isEmpty() && !out.endsWith("\n\n"))
                out += '\n';
            out += line + '\n';
            continue;
        }
        const qsizetype eq = line.indexOf('=');
        const QByteArray key = eq > 0 ? line.left(eq).trimmed() : QByteArray();
        const bool ours = group == QLatin1String("Desktop Entry") || group.startsWith(QLatin1String("Desktop Action "));
        if (ours && key == "Exec") {
            out += "Exec=" + rewriteExec(QString::fromUtf8(line.mid(eq + 1)), prefix).toUtf8() + '\n';
            continue;
        }
        if (ours && (key == "TryExec" || key == "X-Tessera-AppImage" || key == "DBusActivatable"))
            continue;
        if (group == QLatin1String("Desktop Entry") && !name.isEmpty() && (key == "Name" || key.startsWith("Name["))) {
            if (key == "Name")
                out += "Name=" + name.toUtf8() + '\n';
            continue;
        }
        if (group == QLatin1String("Desktop Entry") && key == "Icon" && !icon.isEmpty()) {
            out += "Icon=" + icon.toUtf8() + '\n';
            continue;
        }
        if (line.isEmpty() && raw.isEmpty() && out.endsWith("\n\n"))
            continue;
        out += line + '\n';
    }
    closeEntry();
    while (out.endsWith("\n\n"))
        out.chop(1);
    return out;
}

AppImageStore::Result AppImageStore::fail(Error e, const QString &message) const
{
    Result r;
    r.error = e;
    r.message = message;
    return r;
}

QString AppImageStore::appDir(const QString &id) const
{
    const QString user = m_root + QLatin1Char('/') + id + QStringLiteral("/app");
    if (isSystem(id))
        return m_systemRoot + QLatin1Char('/') + id + QStringLiteral("/app");
    return user;
}

bool AppImageStore::isSystem(const QString &id) const
{
    return !id.isEmpty() && sanitizeId(id) == id && !QFileInfo(m_root + QLatin1Char('/') + id + QStringLiteral("/app")).isDir()
        && QFileInfo(m_systemRoot + QLatin1Char('/') + id + QStringLiteral("/app")).isDir();
}

QString AppImageStore::runAppDir(const QString &id) const
{
    if (isSystem(id) && runMode() == QLatin1String("sandbox"))
        return QStringLiteral("/run/tessera-appimage/") + id;
    return appDir(id);
}

AppImageStore::Result AppImageStore::install(const QString &file)
{
    return install(file, InstallOptions());
}

AppImageStore::Result AppImageStore::install(const QString &file, const InstallOptions &options)
{
    const QFileInfo fi(file);
    if (!fi.isFile())
        return fail(Failed, QStringLiteral("%1 does not exist.").arg(fi.fileName()));
    const Inspection in = inspect(fi.absoluteFilePath());
    if (in.error != Ok)
        return fail(in.error, in.message);
    const QString host = hostArch();
    if (!in.arch.isEmpty() && in.arch != host)
        return fail(WrongArch, QStringLiteral("This AppImage is built for %1. This phone needs one built for %2.")
                                   .arg(archLabel(in.arch), archLabel(host)));

    const bool sys = options.system;
    // Where files are written, and where the installed app will find them.
    const QString root = sys ? options.destDir + m_systemRoot : m_root;
    const QString finalRoot = sys ? m_systemRoot : m_root;
    const QString apps = sys ? options.destDir + QStringLiteral("/usr/share/applications") : m_apps;
    if (!QDir().mkpath(root))
        return fail(Failed, QStringLiteral("Could not create %1.").arg(root));
    QLockFile lock(root + QStringLiteral("/.lock"));
    lock.setStaleLockTime(0);
    if (!lock.tryLock(120000))
        return fail(Failed, QStringLiteral("Another app is being installed."));

    const QString staging = root + QStringLiteral("/.staging-") + randomSuffix();
    QDir().mkpath(staging);
    auto cleanup = qScopeGuard([&] { removeTree(staging); });
    const QString unpacked = staging + QStringLiteral("/app");
    QProcess unsquash;
    unsquash.setProcessChannelMode(QProcess::MergedChannels);
    unsquash.start(QStringLiteral("unsquashfs"),
                   {QStringLiteral("-q"), QStringLiteral("-n"), QStringLiteral("-no-xattrs"), QStringLiteral("-d"),
                    unpacked, QStringLiteral("-o"), QString::number(in.offset), fi.absoluteFilePath()});
    if (!unsquash.waitForStarted())
        return fail(Failed, QStringLiteral("unsquashfs is not installed (squashfs-tools)."));
    unsquash.waitForFinished(-1);
    if (unsquash.exitStatus() != QProcess::NormalExit || unsquash.exitCode() != 0 || !QFileInfo(unpacked).isDir())
        return fail(Failed, QStringLiteral("Could not unpack the AppImage: %1").arg(lastLine(unsquash.readAll())));

    // Its launcher entry: a .desktop file at the top of the AppDir.
    QString desktopPath;
    const QStringList desktops = QDir(unpacked).entryList({QStringLiteral("*.desktop")}, QDir::Files, QDir::Name);
    for (const QString &d : desktops) {
        desktopPath = insideAppDir(unpacked, unpacked + QLatin1Char('/') + d);
        if (!desktopPath.isEmpty()) {
            desktopPath = unpacked + QLatin1Char('/') + d;
            break;
        }
    }
    if (desktopPath.isEmpty())
        return fail(Failed, QStringLiteral("This AppImage has no launcher entry (.desktop file)."));
    QFile df(insideAppDir(unpacked, desktopPath));
    if (!df.open(QIODevice::ReadOnly))
        return fail(Failed, QStringLiteral("Could not read the AppImage's launcher entry."));
    const QByteArray entry = df.read(1 << 20);
    const QString name = options.name.isEmpty() ? desktopValue(entry, QStringLiteral("Name")) : options.name;
    if (desktopValue(entry, QStringLiteral("Type")) != QLatin1String("Application") || name.isEmpty())
        return fail(Failed, QStringLiteral("The AppImage's launcher entry is not an application."));
    QString id = sanitizeId(QFileInfo(desktopPath).completeBaseName());
    if (id.isEmpty())
        id = sanitizeId(name);
    if (id.isEmpty())
        return fail(Failed, QStringLiteral("The AppImage's launcher entry has no usable name."));
    if (!QFileInfo::exists(unpacked + QStringLiteral("/AppRun")))
        return fail(Failed, QStringLiteral("This AppImage has no AppRun."));

    // Desktop id: the AppImage's own, unless some other entry already uses it.
    QString desktopId = id;
    const QStringList taken = sys ? QStringList() : QStandardPaths::locateAll(QStandardPaths::GenericDataLocation,
                                                        QStringLiteral("applications/") + id + QStringLiteral(".desktop"));
    for (const QString &t : taken) {
        QFile tf(t);
        if (tf.open(QIODevice::ReadOnly) && desktopValue(tf.read(1 << 20), QStringLiteral("X-Tessera-AppImage")) != id) {
            desktopId = QStringLiteral("appimage.") + id;
            break;
        }
    }

    // Icon, copied next to the AppDir.
    QString iconTarget;
    const QString icon = findIcon(unpacked, desktopValue(entry, QStringLiteral("Icon")));
    if (!icon.isEmpty()) {
        QString ext = QFileInfo(icon).suffix().toLower();
        if (ext != QLatin1String("svg") && ext != QLatin1String("svgz") && ext != QLatin1String("xpm"))
            ext = QStringLiteral("png");   // .DirIcon is a PNG in practice
        const QString staged = staging + QStringLiteral("/icon.") + ext;
        if (QFile::copy(icon, staged)) {
            QFile::setPermissions(staged, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther);
            iconTarget = finalRoot + QLatin1Char('/') + id + QStringLiteral("/icon.") + ext;
        }
    }

    const QJsonObject previous = sys ? QJsonObject() : meta(id);
    QJsonObject m{
        {QStringLiteral("id"), id},
        {QStringLiteral("name"), name},
        {QStringLiteral("version"), desktopValue(entry, QStringLiteral("X-AppImage-Version"))},
        {QStringLiteral("comment"), desktopValue(entry, QStringLiteral("Comment"))},
        {QStringLiteral("arch"), in.arch},
        {QStringLiteral("desktopId"), desktopId},
        {QStringLiteral("icon"), iconTarget},
        {QStringLiteral("source"), sys ? fi.fileName() : fi.absoluteFilePath()},
        {QStringLiteral("installedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate)},
        {QStringLiteral("bytes"), treeBytes(unpacked)},
    };
    if (sys)
        m.insert(QStringLiteral("system"), true);
    {
        QSaveFile mf(staging + QStringLiteral("/meta.json"));
        if (!mf.open(QIODevice::WriteOnly) || mf.write(QJsonDocument(m).toJson()) < 0 || !mf.commit())
            return fail(Failed, QStringLiteral("Could not write the app's details."));
    }

    // In place: the old version (if any) moves aside first and goes once the new one is there.
    const QString target = root + QLatin1Char('/') + id;
    const QString old = root + QStringLiteral("/.old-") + randomSuffix();
    if (QFileInfo::exists(target) && !QDir().rename(target, old))
        return fail(Failed, QStringLiteral("Could not replace the installed version."));
    if (!QDir().rename(staging, target)) {
        QDir().rename(old, target);
        return fail(Failed, QStringLiteral("Could not install the app."));
    }
    cleanup.dismiss();
    removeTree(old);

    if (!QDir().mkpath(apps)) {
        removeTree(target);
        return fail(Failed, QStringLiteral("Could not create %1.").arg(apps));
    }
    const QString oldDesktop = previous.value(QStringLiteral("desktopId")).toString();
    if (!oldDesktop.isEmpty() && oldDesktop != desktopId)
        QFile::remove(apps + QLatin1Char('/') + oldDesktop + QStringLiteral(".desktop"));
    QSaveFile out(apps + QLatin1Char('/') + desktopId + QStringLiteral(".desktop"));
    if (!out.open(QIODevice::WriteOnly)
        || out.write(rewriteDesktopEntry(entry, id, m_tool, iconTarget, options.name, !sys)) < 0
        || !out.commit()) {
        removeTree(target);
        return fail(Failed, QStringLiteral("Could not add the app to the Home Screen."));
    }
    Result r;
    r.error = Ok;
    r.meta = m;
    return r;
}

AppImageStore::Result AppImageStore::remove(const QString &id)
{
    if (id.isEmpty() || sanitizeId(id) != id)
        return fail(Usage, QStringLiteral("Not an app id: %1").arg(id));
    const QString dir = m_root + QLatin1Char('/') + id;
    if (!QFileInfo(dir).isDir() && isSystem(id))
        return fail(Failed, QStringLiteral("%1 came with the phone and cannot be deleted.")
                                .arg(meta(id).value(QStringLiteral("name")).toString(id)));
    if (!QFileInfo(dir).isDir())
        return fail(NotInstalled, QStringLiteral("%1 is not installed.").arg(id));
    QLockFile lock(m_root + QStringLiteral("/.lock"));
    lock.setStaleLockTime(0);
    if (!lock.tryLock(120000))
        return fail(Failed, QStringLiteral("Another app is being installed."));
    const QJsonObject m = meta(id);
    QStringList desktopIds{m.value(QStringLiteral("desktopId")).toString(), id, QStringLiteral("appimage.") + id};
    for (const QString &d : std::as_const(desktopIds)) {
        if (d.isEmpty())
            continue;
        const QString path = m_apps + QLatin1Char('/') + d + QStringLiteral(".desktop");
        QFile f(path);
        if (f.open(QIODevice::ReadOnly) && desktopValue(f.read(1 << 20), QStringLiteral("X-Tessera-AppImage")) == id) {
            f.close();
            QFile::remove(path);
        }
    }
    // Out of the way at once (no half-deleted app is ever listed), then deleted.
    const QString trash = m_root + QStringLiteral("/.removed-") + randomSuffix();
    const QString gone = QDir().rename(dir, trash) ? trash : dir;
    if (!removeTree(gone))
        return fail(Failed, QStringLiteral("Could not delete every file of %1.").arg(id));
    Result r;
    r.error = Ok;
    r.meta = m;
    return r;
}

QJsonObject AppImageStore::meta(const QString &id) const
{
    QFile f((isSystem(id) ? m_systemRoot : m_root) + QLatin1Char('/') + id + QStringLiteral("/meta.json"));
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

QList<QJsonObject> AppImageStore::list() const
{
    QList<QJsonObject> out;
    const QStringList ids = QDir(m_root).entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &id : ids) {
        QJsonObject m = meta(id);
        if (m.isEmpty())
            continue;
        out << m;
    }
    return out;
}

QString AppImageStore::runMode() const
{
    const QString forced = qEnvironmentVariable("TESSERA_APPIMAGE_MODE");
    if (forced == QLatin1String("host") || forced == QLatin1String("sandbox"))
        return forced;
    return QFileInfo(m_runtime + QStringLiteral("/usr/lib")).isDir() && QFileInfo(m_runtime + QStringLiteral("/etc")).isDir()
        ? QStringLiteral("sandbox")
        : QStringLiteral("host");
}

QStringList AppImageStore::runCommand(const QString &id, const QStringList &args, QString *error) const
{
    if (id.isEmpty() || sanitizeId(id) != id || !QFileInfo(appDir(id)).isDir()) {
        if (error)
            *error = QStringLiteral("%1 is not installed.").arg(id);
        return {};
    }
    const QString appRun = appDir(id) + QStringLiteral("/AppRun");
    if (runMode() == QLatin1String("host"))
        return QStringList{appRun} + args;

    const QString rt = m_runtime;
    if (!QFileInfo(rt + QStringLiteral("/usr/lib")).isDir()) {
        if (error)
            *error = QStringLiteral("The AppImage runtime is not installed (%1).").arg(rt);
        return {};
    }
    const QString home = QDir::homePath();
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR");
    QStringList c{QStringLiteral("bwrap"), QStringLiteral("--new-session"),
                  QStringLiteral("--ro-bind"), rt + QStringLiteral("/usr"), QStringLiteral("/usr"),
                  QStringLiteral("--symlink"), QStringLiteral("usr/bin"), QStringLiteral("/bin"),
                  QStringLiteral("--symlink"), QStringLiteral("usr/sbin"), QStringLiteral("/sbin"),
                  QStringLiteral("--symlink"), QStringLiteral("usr/lib"), QStringLiteral("/lib")};
    if (QFileInfo(rt + QStringLiteral("/usr/lib64")).isDir())
        c << QStringLiteral("--symlink") << QStringLiteral("usr/lib64") << QStringLiteral("/lib64");
    c << QStringLiteral("--ro-bind") << rt + QStringLiteral("/etc") << QStringLiteral("/etc");
    // The phone's own network, time zone and user (the runtime has empty files there to bind over).
    for (const char *f : {"resolv.conf", "hosts", "localtime", "machine-id", "passwd", "group"}) {
        const QString p = QStringLiteral("/etc/") + QLatin1String(f);
        if (QFileInfo::exists(rt + p))
            c << QStringLiteral("--ro-bind-try") << p << p;
    }
    c << QStringLiteral("--proc") << QStringLiteral("/proc")
      << QStringLiteral("--dev-bind") << QStringLiteral("/dev") << QStringLiteral("/dev")
      << QStringLiteral("--ro-bind") << QStringLiteral("/sys") << QStringLiteral("/sys")
      << QStringLiteral("--bind") << QStringLiteral("/tmp") << QStringLiteral("/tmp")
      << QStringLiteral("--bind") << home << home;
    if (!runtimeDir.isEmpty())
        c << QStringLiteral("--bind-try") << runtimeDir << runtimeDir;
    // System bus (network state, battery), udev (GPU discovery), resolv.conf's usual targets,
    // removable media.
    for (const char *d : {"/run/dbus", "/run/udev", "/run/NetworkManager", "/run/systemd/resolve"})
        c << QStringLiteral("--ro-bind-try") << QLatin1String(d) << QLatin1String(d);
    c << QStringLiteral("--bind-try") << QStringLiteral("/run/media") << QStringLiteral("/run/media");
    // A preinstalled app: its AppDir is under /usr, which is the runtime's in here.
    const QString inside = runAppDir(id);
    if (inside != appDir(id))
        c << QStringLiteral("--ro-bind") << appDir(id) << inside;
    // The phone's fonts next to the runtime's (fontconfig reads /usr/local/share/fonts too).
    if (QFileInfo(rt + QStringLiteral("/usr/local/share/fonts")).isDir())
        c << QStringLiteral("--ro-bind-try") << QStringLiteral("/usr/share/fonts") << QStringLiteral("/usr/local/share/fonts");
    c << QStringLiteral("--setenv") << QStringLiteral("PATH") << QStringLiteral("/usr/local/bin:/usr/bin:/bin")
      << QStringLiteral("--setenv") << QStringLiteral("XDG_DATA_DIRS") << QStringLiteral("/usr/local/share:/usr/share")
      << QStringLiteral("--chdir") << home
      << inside + QStringLiteral("/AppRun");
    return c + args;
}
