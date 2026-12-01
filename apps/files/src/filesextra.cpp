// FilesBackend: folder view helpers, recents grouping, inline rename checks, archives and the trash
// (put back, days left, purge). Kept apart from filesbackend.cpp, which holds the core operations.
#include "filesbackend.h"

#include "fileops.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTextStream>
#include <QUrl>

using namespace filesapp;

// ----------------------------------------------------------------------------- folder view

void FilesBackend::setShowExtensions(bool v)
{
    if (v == m_showExtensions)
        return;
    m_showExtensions = v;
    save();
    emit prefsChanged();
}

QString FilesBackend::displayName(const QString &name, bool isDir, const QString &kind) const
{
    if (m_showExtensions || isDir || kind == QLatin1String("other") || kind.isEmpty())
        return name;
    const int dot = name.lastIndexOf(QLatin1Char('.'));
    return dot > 0 ? name.left(dot) : name;
}

QString FilesBackend::footerText(const QString &dir, int count) const
{
    QStorageInfo st(dir);
    const QString items = count == 1 ? QStringLiteral("1 item") : QStringLiteral("%1 items").arg(count);
    if (!st.isValid() || st.bytesAvailable() < 0)
        return items;
    // Mock: a fixed number so screenshots and tests do not depend on the build machine's disk.
    const qint64 free = m_mock ? 41'800'000'000LL : st.bytesAvailable();
    return items + QStringLiteral(", ") + formatSize(free) + QStringLiteral(" available");
}

// ----------------------------------------------------------------------------- recents

QDateTime FilesBackend::now() const
{
    return m_now.isValid() ? m_now : QDateTime::currentDateTime();
}

QString FilesBackend::groupFor(const QDateTime &t) const
{
    const QDate today = now().toLocalTime().date();
    const QDate d = t.toLocalTime().date();
    const qint64 days = d.daysTo(today);
    if (days <= 0)
        return QStringLiteral("Today");
    if (days == 1)
        return QStringLiteral("Yesterday");
    if (days <= 7)
        return QStringLiteral("Previous 7 Days");
    if (days <= 30)
        return QStringLiteral("Previous 30 Days");
    const QString month = QLocale::c().standaloneMonthName(d.month());
    return d.year() == today.year() ? month : month + QLatin1Char(' ') + QString::number(d.year());
}

// ----------------------------------------------------------------------------- rename / new folder

QString FilesBackend::renameProblem(const QString &path, const QString &newName) const
{
    const QString n = newName.trimmed();
    if (n.contains(QLatin1Char('/')) || n.contains(QChar(0)))
        return QStringLiteral("Names can’t contain “/”.");
    if (n.isEmpty() || n == QLatin1String(".") || n == QLatin1String(".."))
        return QStringLiteral("Enter a name.");
    const QFileInfo fi(path);
    if (n == fi.fileName())
        return QString();
    if (QFileInfo::exists(fi.absolutePath() + QLatin1Char('/') + n))
        return QStringLiteral("A file with this name already exists.");
    return QString();
}

QString FilesBackend::makeUntitledFolder(const QString &parentDir)
{
    const QString base = QStringLiteral("untitled folder");
    QString name = base;
    for (int i = 2; QFileInfo::exists(parentDir + QLatin1Char('/') + name); ++i)
        name = base + QLatin1Char(' ') + QString::number(i);
    const OpResult r = filesapp::makeFolder(parentDir, name);
    if (!r.ok)
        return QString();
    bump();
    return r.path;
}

// ----------------------------------------------------------------------------- archives

static QString uniqueSpaced(const QString &dir, const QString &stem, const QString &ext)
{
    // "Photos.zip", "Photos 2.zip", ... (the space-number form, 4.11)
    QString name = stem + ext;
    for (int i = 2; QFileInfo::exists(dir + QLatin1Char('/') + name); ++i)
        name = stem + QLatin1Char(' ') + QString::number(i) + ext;
    return dir + QLatin1Char('/') + name;
}

void FilesBackend::setArchiver(const QString &path)
{
    if (path == m_archiver)
        return;
    m_archiver = path;
    emit prefsChanged();
}

static QString findArchiver()
{
    for (const char *tool : {"bsdtar", "7z", "zip"}) {
        const QString p = QStandardPaths::findExecutable(QLatin1String(tool));
        if (!p.isEmpty())
            return p;
    }
    return QString();
}

bool FilesBackend::runArchiver(const QString &busyPath, const QString &workDir, const QString &program, const QStringList &args,
                               const QString &result)
{
    auto *proc = new QProcess(this);
    proc->setWorkingDirectory(workDir);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    m_busy.append(busyPath);
    emit busyChanged();
    connect(proc, &QProcess::finished, this, [this, proc, busyPath, result](int code, QProcess::ExitStatus st) {
        proc->deleteLater();
        m_busy.removeAll(busyPath);
        emit busyChanged();
        const bool ok = st == QProcess::NormalExit && code == 0 && QFileInfo::exists(result);
        if (!ok && QFileInfo(result).isDir())
            QDir(result).removeRecursively();
        else if (!ok)
            QFile::remove(result);
        bump();
        emit archiveFinished(result, ok, ok ? QString() : QStringLiteral("The archive could not be %1.")
                                                             .arg(result.endsWith(QLatin1String(".zip")) ? QStringLiteral("created")
                                                                                                         : QStringLiteral("opened")));
    });
    connect(proc, &QProcess::errorOccurred, this, [proc](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            emit proc->finished(-1, QProcess::CrashExit);
    });
    proc->start(program, args);
    return true;
}

bool FilesBackend::compress(const QStringList &paths)
{
    if (paths.isEmpty())
        return false;
    const QString tool = m_archiver.isEmpty() ? findArchiver() : m_archiver;
    if (tool.isEmpty())
        return false;
    const QFileInfo first(paths.first());
    const QString dir = first.absolutePath();
    const QString stem = paths.size() == 1 ? (first.isDir() ? first.fileName() : first.completeBaseName()) : QStringLiteral("Archive");
    const QString out = uniqueSpaced(dir, stem, QStringLiteral(".zip"));
    QStringList names;
    for (const QString &p : paths)
        names << QFileInfo(p).fileName();
    const QString exe = QFileInfo(tool).fileName();
    QStringList args;
    if (exe.startsWith(QLatin1String("bsdtar")))
        args = QStringList{QStringLiteral("-a"), QStringLiteral("-cf"), out} + names;
    else if (exe.startsWith(QLatin1String("7z")))
        args = QStringList{QStringLiteral("a"), QStringLiteral("-tzip"), QStringLiteral("-bd"), out} + names;
    else
        args = QStringList{QStringLiteral("-r"), QStringLiteral("-q"), out} + names;
    return runArchiver(paths.first(), dir, tool, args, out);
}

bool FilesBackend::expand(const QString &archive)
{
    const QFileInfo fi(archive);
    if (!fi.isFile())
        return false;
    QString tool = m_archiver.isEmpty() ? findArchiver() : m_archiver;
    QString exe = QFileInfo(tool).fileName();
    if (tool.isEmpty() || exe == QLatin1String("zip")) {
        tool = QStandardPaths::findExecutable(QStringLiteral("unzip"));
        exe = QStringLiteral("unzip");
    }
    if (tool.isEmpty())
        return false;
    QString stem = fi.fileName();
    for (const char *ext : {".tar.gz", ".tar.xz", ".tar.bz2", ".tgz", ".zip", ".tar", ".7z"})
        if (stem.endsWith(QLatin1String(ext), Qt::CaseInsensitive)) {
            stem.chop(int(qstrlen(ext)));
            break;
        }
    const QString out = uniqueSpaced(fi.absolutePath(), stem, QString());
    QDir().mkpath(out);
    QStringList args;
    if (exe.startsWith(QLatin1String("bsdtar")))
        args = {QStringLiteral("-xf"), fi.absoluteFilePath(), QStringLiteral("-C"), out};
    else if (exe.startsWith(QLatin1String("7z")))
        args = {QStringLiteral("x"), QStringLiteral("-y"), QStringLiteral("-bd"), QStringLiteral("-o") + out, fi.absoluteFilePath()};
    else
        args = {QStringLiteral("-q"), fi.absoluteFilePath(), QStringLiteral("-d"), out};
    return runArchiver(archive, fi.absolutePath(), tool, args, out);
}

// ----------------------------------------------------------------------------- trash

QString FilesBackend::infoDir() const
{
    if (!m_trashDir.isEmpty())
        return m_trashDir + QStringLiteral("-info");
    return QFileInfo(trashPath()).absolutePath() + QStringLiteral("/info");
}

void FilesBackend::writeTrashInfo(const QString &original, const QString &trashed) const
{
    QDir().mkpath(infoDir());
    QFile f(infoDir() + QLatin1Char('/') + QFileInfo(trashed).fileName() + QStringLiteral(".trashinfo"));
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    QTextStream out(&f);
    out << "[Trash Info]\nPath=" << QUrl::toPercentEncoding(original, "/") << "\nDeletionDate="
        << now().toLocalTime().toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss")) << "\n";
}

QVariantMap FilesBackend::trashInfo(const QString &trashedPath) const
{
    const QString infoFile = infoDir() + QLatin1Char('/') + QFileInfo(trashedPath).fileName() + QStringLiteral(".trashinfo");
    QFile f(infoFile);
    QVariantMap m{{"originalPath", QString()}, {"deletionDate", QString()}, {"daysLeft", -1}};
    if (!f.open(QIODevice::ReadOnly))
        return m;
    const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'));
    for (const QString &l : lines) {
        if (l.startsWith(QLatin1String("Path=")))
            m["originalPath"] = QUrl::fromPercentEncoding(l.mid(5).toUtf8());
        else if (l.startsWith(QLatin1String("DeletionDate="))) {
            const QDateTime d = QDateTime::fromString(l.mid(13).trimmed(), Qt::ISODate);
            if (d.isValid()) {
                m["deletionDate"] = d.toString(Qt::ISODate);
                m["daysLeft"] = qMax<qint64>(0, 30 - d.daysTo(now()));
            }
        }
    }
    return m;
}

bool FilesBackend::trashHasDates() const
{
    const QDir d(trashPath());
    for (const QString &n : d.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden))
        if (trashInfo(d.filePath(n)).value("daysLeft").toInt() >= 0)
            return true;
    return false;
}

QString FilesBackend::recoverOne(const QString &trashed, QString *error)
{
    const QVariantMap info = trashInfo(trashed);
    QString original = info.value("originalPath").toString();
    if (original.isEmpty()) {
        *error = QStringLiteral("“%1” has no record of where it came from.").arg(QFileInfo(trashed).fileName());
        return QString();
    }
    const QFileInfo target(original);
    QDir().mkpath(target.absolutePath());                       // the folder may be gone: recreate it
    if (QFileInfo::exists(original)) {
        const QString stem = target.isDir() || !target.fileName().contains(QLatin1Char('.')) ? target.fileName() : target.completeBaseName();
        const QString ext = target.fileName().mid(stem.size());
        original = uniqueSpaced(target.absolutePath(), stem, ext);
    }
    if (!QFile::rename(trashed, original) && !QDir().rename(trashed, original)) {
        *error = QStringLiteral("Could not put back “%1”.").arg(QFileInfo(trashed).fileName());
        return QString();
    }
    QFile::remove(infoDir() + QLatin1Char('/') + QFileInfo(trashed).fileName() + QStringLiteral(".trashinfo"));
    return original;
}

QString FilesBackend::recover(const QStringList &trashedPaths)
{
    QStringList errs;
    for (const QString &p : trashedPaths) {
        QString err;
        if (recoverOne(p, &err).isEmpty())
            errs << err;
    }
    return finishOps(errs);
}

QString FilesBackend::recoverAll()
{
    const QDir d(trashPath());
    QStringList all;
    for (const QString &n : d.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden))
        all << d.filePath(n);
    return recover(all);
}

QString FilesBackend::emptyTrash()
{
    const QDir d(trashPath());
    QStringList all;
    for (const QString &n : d.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden))
        all << d.filePath(n);
    const QString err = deletePermanently(all);
    for (const QString &p : all)
        if (!QFileInfo::exists(p))
            QFile::remove(infoDir() + QLatin1Char('/') + QFileInfo(p).fileName() + QStringLiteral(".trashinfo"));
    return err;
}

static QDateTime deletionDate(const QString &infoFile)
{
    QFile f(infoFile);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    for (const QByteArray &l : f.readAll().split('\n'))
        if (l.startsWith("DeletionDate="))
            return QDateTime::fromString(QString::fromUtf8(l.mid(13)).trimmed(), Qt::ISODate);
    return {};
}

int FilesBackend::purgeTrashDir(const QString &filesDir, const QString &infoDir, const QDateTime &now, int days)
{
    const QDir d(filesDir);
    int n = 0;
    for (const QString &name : d.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden)) {
        const QString info = infoDir + QLatin1Char('/') + name + QStringLiteral(".trashinfo");
        const QDateTime when = deletionDate(info);
        if (!when.isValid() || when.daysTo(now) <= days)
            continue;                                            // only items whose date we can read
        if (filesapp::removePermanently(d.filePath(name)).ok) {
            QFile::remove(info);
            ++n;
        }
    }
    return n;
}

int FilesBackend::purgeTrash(int days)
{
    const int n = purgeTrashDir(trashPath(), infoDir(), now(), days);
    if (n > 0)
        bump();
    return n;
}

QString FilesBackend::undoTrash()
{
    QStringList errs;
    const auto items = m_lastTrashed;
    m_lastTrashed.clear();
    for (const auto &it : items) {
        QDir().mkpath(QFileInfo(it.first).absolutePath());
        if (QFileInfo::exists(it.first) || !QFile::rename(it.second, it.first)) {
            errs << QStringLiteral("Could not put back “%1”.").arg(QFileInfo(it.first).fileName());
            continue;
        }
        QFile::remove(infoDir() + QLatin1Char('/') + QFileInfo(it.second).fileName() + QStringLiteral(".trashinfo"));
    }
    return finishOps(errs);
}
