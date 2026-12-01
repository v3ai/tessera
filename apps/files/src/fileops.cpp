#include "fileops.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QLocale>
#include <QMimeDatabase>
#include <QSet>

namespace filesapp {

namespace {
const QSet<QString> kImageExt = {"png", "jpg", "jpeg", "gif", "bmp", "webp", "svg", "svgz", "ico", "heic", "avif", "tif", "tiff"};
const QSet<QString> kTextExt = {"txt", "md", "markdown", "log", "json", "xml", "csv", "tsv", "ini", "conf", "cfg", "yaml", "yml",
                                "toml", "sh", "py", "js", "ts", "qml", "c", "h", "cpp", "hpp", "rs", "go", "java", "html", "css",
                                "desktop", "service", "vcf", "ics", "tex", "rst"};
const QSet<QString> kAudioExt = {"mp3", "ogg", "oga", "opus", "flac", "wav", "m4a", "aac"};
const QSet<QString> kVideoExt = {"mp4", "mkv", "webm", "mov", "avi", "m4v", "3gp"};
const QSet<QString> kArchiveExt = {"zip", "tar", "gz", "xz", "bz2", "zst", "7z", "rar", "tgz", "apk"};

OpResult fail(const QString &msg) { return {false, msg, {}}; }
OpResult done(const QString &path) { return {true, {}, path}; }

bool copyTree(const QString &src, const QString &dst)
{
    const QFileInfo fi(src);
    if (fi.isSymLink() || !fi.isDir())
        return QFile::copy(src, dst);
    if (!QDir().mkpath(dst))
        return false;
    const auto entries = QDir(src).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
    for (const QFileInfo &e : entries) {
        if (!copyTree(e.filePath(), dst + QLatin1Char('/') + e.fileName()))
            return false;
    }
    return true;
}

bool exists(const QString &p)
{
    const QFileInfo fi(p);
    return fi.exists() || fi.isSymLink();
}

// The name itself when free in dir, otherwise "name copy", "name copy 2", ...
QString freeName(const QString &dir, const QString &name)
{
    return exists(QDir(dir).filePath(name)) ? uniqueName(dir, name, QStringLiteral(" copy")) : name;
}

bool insideItself(const QString &path, const QString &destDir)
{
    const QString a = QFileInfo(path).canonicalFilePath();
    const QString b = QFileInfo(destDir).canonicalFilePath();
    return !a.isEmpty() && QFileInfo(path).isDir() && (b == a || b.startsWith(a + QLatin1Char('/')));
}
} // namespace

QString kindOf(const QString &path, bool isDir)
{
    if (isDir)
        return QStringLiteral("folder");
    const QString ext = QFileInfo(path).suffix().toLower();
    if (kImageExt.contains(ext)) return QStringLiteral("image");
    if (ext == QLatin1String("pdf")) return QStringLiteral("pdf");
    if (kTextExt.contains(ext)) return QStringLiteral("text");
    if (kAudioExt.contains(ext)) return QStringLiteral("audio");
    if (kVideoExt.contains(ext)) return QStringLiteral("video");
    if (kArchiveExt.contains(ext)) return QStringLiteral("archive");
    return QStringLiteral("other");
}

QString iconForKind(const QString &kind)
{
    if (kind == QLatin1String("folder")) return QStringLiteral("folder");
    if (kind == QLatin1String("image")) return QStringLiteral("camera");
    if (kind == QLatin1String("audio")) return QStringLiteral("bell");
    if (kind == QLatin1String("archive")) return QStringLiteral("tray");
    return QStringLiteral("copy");   // text, pdf, video, other: a document glyph
}

QString colorForKind(const QString &kind)
{
    if (kind == QLatin1String("folder")) return QStringLiteral("blue");
    if (kind == QLatin1String("image")) return QStringLiteral("green");
    if (kind == QLatin1String("pdf")) return QStringLiteral("red");
    if (kind == QLatin1String("text")) return QStringLiteral("gray");
    if (kind == QLatin1String("audio")) return QStringLiteral("pink");
    if (kind == QLatin1String("video")) return QStringLiteral("purple");
    if (kind == QLatin1String("archive")) return QStringLiteral("orange");
    return QStringLiteral("teal");
}

QString kindLabel(const QString &kind)
{
    static const QHash<QString, QString> names = {
        {"folder", "Folder"}, {"image", "Image"}, {"text", "Text document"}, {"pdf", "PDF document"},
        {"audio", "Audio"}, {"video", "Video"}, {"archive", "Archive"}, {"other", "Document"}};
    return names.value(kind, QStringLiteral("Document"));
}

bool validName(const QString &name, QString *why)
{
    auto no = [&](const char *m) { if (why) *why = QString::fromLatin1(m); return false; };
    if (name.trimmed().isEmpty()) return no("The name cannot be empty.");
    if (name.contains(QLatin1Char('/')) || name.contains(QChar(0))) return no("The name cannot contain a slash.");
    if (name == QLatin1String(".") || name == QLatin1String("..")) return no("That name is reserved.");
    if (name.toUtf8().size() > 255) return no("The name is too long.");
    return true;
}

QString uniqueName(const QString &dir, const QString &name, const QString &suffix)
{
    const QDir d(dir);
    if (suffix.isEmpty() && !exists(d.filePath(name)))
        return name;
    const QFileInfo fi(name);
    QString base = fi.completeBaseName(), ext = fi.suffix();
    for (const char *dbl : {".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst"}) {
        if (name.endsWith(QLatin1String(dbl))) {
            const int i = name.indexOf(QLatin1String(".tar."));
            base = name.left(i);
            ext = name.mid(i + 1);
        }
    }
    if (base.isEmpty()) {            // dotfile ".bashrc"
        base = name;
        ext.clear();
    }
    const QString dot = ext.isEmpty() ? QString() : QLatin1Char('.') + ext;
    for (int n = 1; n < 10000; ++n) {
        const QString tail = n == 1 ? suffix : suffix + QLatin1Char(' ') + QString::number(n);
        const QString cand = base + tail + dot;
        if (!exists(d.filePath(cand)))
            return cand;
    }
    return name;
}

OpResult makeFolder(const QString &parentDir, const QString &name)
{
    QString why;
    const QString n = name.trimmed();
    if (!validName(n, &why)) return fail(why);
    const QString p = QDir(parentDir).filePath(n);
    if (exists(p)) return fail(QStringLiteral("\"%1\" already exists.").arg(n));
    if (!QDir(parentDir).mkdir(n)) return fail(QStringLiteral("Could not create the folder here."));
    return done(p);
}

OpResult rename(const QString &path, const QString &newName)
{
    QString why;
    const QString n = newName.trimmed();
    if (!validName(n, &why)) return fail(why);
    const QFileInfo fi(path);
    if (!exists(path)) return fail(QStringLiteral("The item no longer exists."));
    if (fi.fileName() == n) return done(path);
    const QString target = fi.dir().filePath(n);
    if (exists(target)) return fail(QStringLiteral("\"%1\" already exists.").arg(n));
    if (!QFile::rename(path, target)) return fail(QStringLiteral("Could not rename \"%1\".").arg(fi.fileName()));
    return done(target);
}

OpResult duplicate(const QString &path)
{
    const QFileInfo fi(path);
    if (!exists(path)) return fail(QStringLiteral("The item no longer exists."));
    const QString dir = fi.absolutePath();
    const QString target = QDir(dir).filePath(uniqueName(dir, fi.fileName(), QStringLiteral(" copy")));
    if (!copyTree(path, target)) return fail(QStringLiteral("Could not duplicate \"%1\".").arg(fi.fileName()));
    return done(target);
}

OpResult copyTo(const QString &path, const QString &destDir)
{
    const QFileInfo fi(path);
    if (!exists(path)) return fail(QStringLiteral("The item no longer exists."));
    if (!QFileInfo(destDir).isDir()) return fail(QStringLiteral("The destination is not a folder."));
    if (insideItself(path, destDir)) return fail(QStringLiteral("A folder cannot be copied into itself."));
    const QString target = QDir(destDir).filePath(freeName(destDir, fi.fileName()));
    if (!copyTree(path, target)) return fail(QStringLiteral("Could not copy \"%1\".").arg(fi.fileName()));
    return done(target);
}

OpResult moveTo(const QString &path, const QString &destDir)
{
    const QFileInfo fi(path);
    if (!exists(path)) return fail(QStringLiteral("The item no longer exists."));
    if (!QFileInfo(destDir).isDir()) return fail(QStringLiteral("The destination is not a folder."));
    if (insideItself(path, destDir)) return fail(QStringLiteral("A folder cannot be moved into itself."));
    if (QFileInfo(destDir).canonicalFilePath() == fi.dir().canonicalPath()) return done(path);   // already there
    const QString target = QDir(destDir).filePath(freeName(destDir, fi.fileName()));
    if (QFile::rename(path, target)) return done(target);
    // Across file systems: copy, then remove the original.
    if (!copyTree(path, target))
        return fail(QStringLiteral("Could not move \"%1\".").arg(fi.fileName()));
    const OpResult r = removePermanently(path);
    if (!r.ok) return fail(r.error);
    return done(target);
}

OpResult trash(const QString &path)
{
    const QFileInfo fi(path);
    if (!exists(path)) return fail(QStringLiteral("The item no longer exists."));
    QString out;
    if (!QFile::moveToTrash(path, &out))
        return fail(QStringLiteral("Could not move \"%1\" to the trash.").arg(fi.fileName()));
    return done(out);
}

OpResult removePermanently(const QString &path)
{
    const QFileInfo fi(path);
    if (!exists(path)) return fail(QStringLiteral("The item no longer exists."));
    const bool ok = (fi.isDir() && !fi.isSymLink()) ? QDir(path).removeRecursively() : QFile::remove(path);
    return ok ? done(path) : fail(QStringLiteral("Could not delete \"%1\".").arg(fi.fileName()));
}

QLocale sortLocale()
{
    const QLocale loc;
    if (loc.language() == QLocale::C || loc.name() == QLatin1String("C"))
        return QLocale(QLocale::English, QLocale::UnitedStates);
    return loc;
}

QCollator nameCollator()
{
    QCollator coll(sortLocale());
    coll.setNumericMode(true);
    coll.setCaseSensitivity(Qt::CaseInsensitive);
    return coll;
}

qint64 treeSize(const QString &path, int limit)
{
    const QFileInfo fi(path);
    if (!fi.isDir() || fi.isSymLink())
        return fi.size();
    qint64 total = 0;
    int seen = 0;
    QDirIterator it(path, QDir::Files | QDir::Hidden | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext() && seen++ < limit) {
        it.next();
        total += it.fileInfo().size();
    }
    return total;
}

QString formatSize(qint64 bytes)
{
    return QLocale::c().formattedDataSize(bytes, 1, QLocale::DataSizeSIFormat);
}

QString formatDate(const QDateTime &t, const QDateTime &now)
{
    if (!t.isValid()) return {};
    if (t.date() == now.date()) return t.time().toString(QStringLiteral("HH:mm"));
    if (t.date().addDays(1) == now.date()) return QStringLiteral("Yesterday");
    return QLocale::c().toString(t.date(), QStringLiteral("d MMM yyyy"));
}

QVariantMap info(const QString &path)
{
    const QFileInfo fi(path);
    QVariantMap m;
    if (!exists(path))
        return m;
    const bool dir = fi.isDir();
    const QString kind = kindOf(path, dir);
    m["name"] = fi.fileName();
    m["path"] = fi.absoluteFilePath();
    m["where"] = fi.absolutePath();
    m["isDir"] = dir;
    m["kind"] = kind;
    m["kindLabel"] = kindLabel(kind);
    m["mime"] = QMimeDatabase().mimeTypeForFile(fi, QMimeDatabase::MatchExtension).name();
    const qint64 sz = treeSize(path);
    m["size"] = sz;
    m["sizeText"] = formatSize(sz);
    const QDateTime c = fi.birthTime().isValid() ? fi.birthTime() : fi.lastModified();
    m["modifiedText"] = QLocale::c().toString(fi.lastModified(), QStringLiteral("d MMM yyyy, HH:mm"));
    m["createdText"] = QLocale::c().toString(c, QStringLiteral("d MMM yyyy, HH:mm"));
    m["readable"] = fi.isReadable();
    m["writable"] = fi.isWritable();
    m["hidden"] = fi.isHidden();
    if (dir)
        m["items"] = int(QDir(path).entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden).size());
    return m;
}

} // namespace filesapp
